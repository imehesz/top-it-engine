extends Control
## Play setup. Four ways into a game:
## - VS COMPUTER: offline bot game, no server needed, just for fun.
## - ARENA: random 1v1 through the server (open to everyone, no account).
## - HOST: registers the 5-char code shown on screen, opens a lobby where
##   friends JOIN with the code; the host fills empty seats with AI (up to
##   4 total) and starts the game. Requires sign-in, like JOIN.
## The server's "welcome" message says which sign-in flow to offer:
## "google" (Google Identity Services via the browser) or "dev" (local
## dev tokens, no Google project needed).
## When the host starts (or ARENA pairs up), the server sends game_start;
## everyone jumps to game.tscn with it in Session.game.

const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789" # no 0/O, 1/I/L mixups

var my_code := ""
var connected := false
var authed := false
var auth_mode := "off"
var google_client_id := ""
var busy := false # queued / hosting / joining
var in_lobby := false
var lobby: Dictionary = {}

var menu_box: VBoxContainer
var lobby_box: VBoxContainer
var status_label: Label
var join_input: LineEdit
var arena_btn: Button
var host_btn: Button
var join_btn: Button
var signin_btn: Button
var lobby_title: Label
var lobby_players: VBoxContainer
var add_ai_btn: Button
var remove_ai_btn: Button
var start_btn: Button
var _google_cb: JavaScriptObject
var _auth_http: HTTPRequest


func _ready() -> void:
	var col := UI.scene_column(self)
	UI.h1(col, "PLAY")
	UI.spacer(col)

	# --- mode select ---------------------------------------------------
	menu_box = VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 14)
	col.add_child(menu_box)

	UI.button(menu_box, "VS COMPUTER", _on_vs_computer, 24, "vs_computer")
	var hint := UI.label(menu_box, "practice vs the bot — not ranked", 13)
	hint.modulate = Color(1, 1, 1, 0.5)
	UI.spacer(menu_box, 6)

	arena_btn = UI.button(menu_box, "ARENA  (random 1v1)", _on_arena, 24, "arena")

	my_code = _random_code()
	var host_row := UI.row(menu_box)
	var code_label := UI.label(host_row, my_code, 30)
	code_label.custom_minimum_size = Vector2(170, 56)
	code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	host_btn = UI.button(host_row, "HOST", _on_host, 24, "host")
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var join_row := UI.row(menu_box)
	join_input = UI.input(join_row, "CODE")
	join_input.max_length = 5
	join_input.custom_minimum_size = Vector2(170, 56)
	join_btn = UI.button(join_row, "JOIN", _on_join, 24, "join")
	join_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	signin_btn = UI.button(menu_box, "SIGN IN", _on_sign_in, 20, "sign_in")
	signin_btn.visible = false

	# --- lobby (hidden until hosting/joining) --------------------------
	lobby_box = VBoxContainer.new()
	lobby_box.add_theme_constant_override("separation", 14)
	lobby_box.visible = false
	col.add_child(lobby_box)

	lobby_title = UI.label(lobby_box, "", 30)
	lobby_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_players = VBoxContainer.new()
	lobby_players.add_theme_constant_override("separation", 6)
	lobby_box.add_child(lobby_players)
	var ai_row := UI.row(lobby_box)
	add_ai_btn = UI.button(ai_row, "+ ADD AI", _on_add_ai, 20, "add_ai")
	add_ai_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	remove_ai_btn = UI.button(ai_row, "- REMOVE AI", _on_remove_ai, 20, "remove_ai")
	remove_ai_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_btn = UI.button(lobby_box, "START GAME", _on_start, 24, "start_game")

	# --- shared footer --------------------------------------------------
	UI.spacer(col)
	status_label = UI.label(col, "Connecting...", 15)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.spacer(col, 6)
	UI.button(col, "BACK", _on_back, 20, "back")

	_refresh_controls()
	Net.connected.connect(_on_connected)
	Net.disconnected.connect(_on_disconnected)
	Net.message.connect(_on_message)
	Net.connect_to_server()


func _exit_tree() -> void:
	Net.connected.disconnect(_on_connected)
	Net.disconnected.disconnect(_on_disconnected)
	Net.message.disconnect(_on_message)


## ARENA needs only a connection; HOST/JOIN also need a signed-in account.
func _refresh_controls() -> void:
	arena_btn.disabled = not connected or busy
	host_btn.disabled = not (connected and authed) or busy
	join_btn.disabled = not (connected and authed) or busy
	signin_btn.visible = connected and not authed and auth_mode != "off" and not busy
	menu_box.visible = not in_lobby
	lobby_box.visible = in_lobby
	if in_lobby:
		_refresh_lobby()


func _refresh_lobby() -> void:
	var am_host := int(lobby.get("you", -1)) == 0
	var players: Array = lobby.get("players", [])
	lobby_title.text = "GAME  %s" % str(lobby.get("code", ""))
	for child in lobby_players.get_children():
		child.queue_free()
	for i in players.size():
		var p: Dictionary = players[i]
		var tag := " (host)" if bool(p.get("host", false)) else ""
		if bool(p.get("is_ai", false)):
			tag = " (AI)"
		var l := UI.label(lobby_players, "%d. %s%s" % [i + 1, str(p.get("name", "")), tag], 20)
		if i == int(lobby.get("you", -1)):
			l.modulate = Color(0.6, 1.0, 0.6)
	var maxp := int(lobby.get("max_players", 4))
	add_ai_btn.visible = am_host
	remove_ai_btn.visible = am_host
	start_btn.visible = am_host
	add_ai_btn.disabled = players.size() >= maxp
	remove_ai_btn.disabled = players.filter(func(p): return bool(p.get("is_ai", false))).is_empty()
	start_btn.disabled = not bool(lobby.get("can_start", false))
	var has_ai := not players.filter(func(p): return bool(p.get("is_ai", false))).is_empty()
	if am_host:
		_status(("Casual game (AI seats aren't ranked).\n" if has_ai else "All-human games count on the leaderboard.\n")
				+ "Share code %s — start when everyone's in." % str(lobby.get("code", "")))
	else:
		_status("Waiting for the host to start...")


func _status(text: String) -> void:
	status_label.text = text


func _on_connected() -> void:
	connected = true
	_refresh_controls()


func _on_disconnected() -> void:
	connected = false
	authed = false
	busy = false
	in_lobby = false
	_status("Can't reach the game server.\nVS COMPUTER still works offline.")
	_refresh_controls()


func _on_message(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"welcome":
			auth_mode = str(msg.get("auth", "off"))
			google_client_id = str(msg.get("google_client_id", ""))
			if SaveManager.mp_token != "":
				Net.send({"t": "auth", "token": SaveManager.mp_token})
			else:
				_status(_idle_status())
			_refresh_controls()
		"authed":
			authed = true
			SaveManager.mp_token = str(msg.get("token", SaveManager.mp_token))
			SaveManager.save_settings()
			_status(_idle_status())
			_refresh_controls()
		"auth_failed":
			# Stored session no longer valid; sign in again.
			authed = false
			SaveManager.mp_token = ""
			SaveManager.save_settings()
			_status(_idle_status())
			_refresh_controls()
		"queued":
			_status("Waiting for a random opponent...")
		"hosted":
			busy = false
			_status("Waiting for players...")
		"lobby":
			busy = false
			in_lobby = true
			lobby = msg
			_refresh_controls()
		"room_closed":
			in_lobby = false
			busy = false
			_status("The host left; room closed.")
			_refresh_controls()
		"cancelled":
			busy = false
			in_lobby = false
			_status(_idle_status())
			_refresh_controls()
		"game_start":
			var game := msg.duplicate()
			game["mode"] = "online"
			Session.game = game
			UI.change_scene(self, "res://scenes/game.tscn")
		"error":
			busy = false
			_status(str(msg.get("msg", "Something went wrong")))
			_refresh_controls()


func _idle_status() -> String:
	if authed:
		return "Signed in. Pick a mode!"
	if auth_mode == "off":
		return "Connected. ARENA is open;\nhosting/joining is disabled on this server."
	return "ARENA is open to everyone.\nSign in to HOST or JOIN a private game."


func _on_vs_computer() -> void:
	Session.game = {"mode": "local"}
	UI.change_scene(self, "res://scenes/game.tscn")


func _on_arena() -> void:
	busy = true
	_refresh_controls()
	Net.send({"t": "arena", "name": SaveManager.player_name})


func _on_host() -> void:
	busy = true
	_refresh_controls()
	Net.send({"t": "host", "code": my_code, "name": SaveManager.player_name})


func _on_join() -> void:
	var code := join_input.text.strip_edges().to_upper()
	if code.length() != 5:
		_status("Enter the 5-character game code.")
		return
	busy = true
	_refresh_controls()
	Net.send({"t": "join", "code": code, "name": SaveManager.player_name})


func _on_add_ai() -> void:
	Net.send({"t": "add_ai"})


func _on_remove_ai() -> void:
	Net.send({"t": "remove_ai"})


func _on_start() -> void:
	Net.send({"t": "start"})


func _on_sign_in() -> void:
	if auth_mode == "google" and OS.has_feature("web"):
		_status("Opening Google sign-in...")
		_start_google_signin()
	elif auth_mode == "google":
		_status("Google sign-in needs the web version;\nrun the game in a browser.")
	elif auth_mode == "dev":
		# Local development only: the server (config.dev.js) exchanges this
		# for a real session tied to a "dev" account with this name.
		Net.send({"t": "auth", "token": "dev:" + SaveManager.player_name})


func _on_back() -> void:
	if busy or in_lobby:
		Net.send({"t": "cancel"})
	Net.close()
	UI.change_scene(self, "res://scenes/landing.tscn")


func _random_code() -> String:
	var code := ""
	for i in 5:
		code += CODE_CHARS[randi() % CODE_CHARS.length()]
	return code


# --- Google Identity Services (web builds only) ----------------------------
# Loads Google's GSI script in the hosting page, shows the sign-in prompt,
# and receives the credential JWT through a JS->Godot callback. The JWT is
# then exchanged at the game server for our own session token, so Google
# tokens never travel over the game WebSocket.

func _start_google_signin() -> void:
	if _google_cb == null:
		_google_cb = JavaScriptBridge.create_callback(_on_google_credential)
		JavaScriptBridge.get_interface("window").__godotGoogleCred = _google_cb
	JavaScriptBridge.eval("""
		(function () {
			function start() {
				google.accounts.id.initialize({
					client_id: "%s",
					callback: function (resp) { window.__godotGoogleCred(resp.credential); },
				});
				google.accounts.id.prompt();
			}
			if (window.google && window.google.accounts) { start(); return; }
			var s = document.createElement("script");
			s.src = "https://accounts.google.com/gsi/client";
			s.onload = start;
			document.head.appendChild(s);
		})();
	""" % google_client_id, true)


func _on_google_credential(args: Array) -> void:
	var credential := str(args[0])
	if _auth_http == null:
		_auth_http = HTTPRequest.new()
		add_child(_auth_http)
		_auth_http.request_completed.connect(_on_auth_response)
	_status("Signing in...")
	_auth_http.request(Net.api_url("/auth/google"),
			["Content-Type: application/json"], HTTPClient.METHOD_POST,
			JSON.stringify({"credential": credential}))


func _on_auth_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data = JSON.parse_string(body.get_string_from_utf8())
	if code == 200 and typeof(data) == TYPE_DICTIONARY and data.has("token"):
		Net.send({"t": "auth", "token": str(data.token)})
	else:
		_status("Google sign-in failed. Try again.")
