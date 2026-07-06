extends Node
## Autoload "Net": WebSocket client for the Top-It game server
## (server/server.js). Owns the socket across scene changes so the play
## menu can hand a live connection to the game scene. All traffic is small
## JSON dictionaries; incoming ones are re-emitted through `message`.
##
## Server addresses come from res://client_config.cfg (gitignored; see
## client_config.example.cfg) so dev/qa/prod builds only differ by that
## file. Fallbacks: web builds served from *.mehesz.net use the games hub
## paths below; everything else is local dev on :8766.

signal connected
signal disconnected
signal message(msg: Dictionary)

const CONFIG_PATH := "res://client_config.cfg"
const PROD_HOST := "games.mehesz.net"
const PROD_WS_PATH := "/top-it/ws"
const PROD_API_PATH := "/top-it/api"

var socket: WebSocketPeer
var _was_open := false
var _cfg_ws := ""
var _cfg_api := ""


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		_cfg_ws = str(cfg.get_value("server", "ws_url", ""))
		_cfg_api = str(cfg.get_value("server", "api_url", ""))


static func _page_host() -> String:
	return str(JavaScriptBridge.eval("window.location.hostname"))


static func _page_secure() -> bool:
	return bool(JavaScriptBridge.eval("window.location.protocol == 'https:'"))


func server_url() -> String:
	if _cfg_ws != "":
		return _cfg_ws
	if OS.has_feature("web"):
		var host := _page_host()
		if host.ends_with("mehesz.net"):
			return ("wss://" if _page_secure() else "ws://") + PROD_HOST + PROD_WS_PATH
		if host != "" and host != "localhost" and host != "127.0.0.1":
			return "ws://" + host + ":8766"
	return "ws://127.0.0.1:8766"


## Base for the HTTP endpoints (sign-in, leaderboard);
## api_url("/leaderboard") resolves per environment like server_url().
func api_url(path: String) -> String:
	if _cfg_api != "":
		return _cfg_api + path
	if OS.has_feature("web") and _page_host().ends_with("mehesz.net"):
		return ("https://" if _page_secure() else "http://") + PROD_HOST + PROD_API_PATH + path
	return server_url().replace("ws://", "http://").replace("wss://", "https://") + path


func connect_to_server() -> void:
	if is_open():
		connected.emit.call_deferred()
		return
	socket = WebSocketPeer.new()
	_was_open = false
	var err := socket.connect_to_url(server_url())
	if err != OK:
		socket = null
		disconnected.emit.call_deferred()


func close() -> void:
	if socket != null and socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		socket.close()
	socket = null
	_was_open = false


func is_open() -> bool:
	return socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN


func send(msg: Dictionary) -> void:
	if is_open():
		socket.send_text(JSON.stringify(msg))


func _process(_delta: float) -> void:
	if socket == null:
		return
	socket.poll()
	match socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _was_open:
				_was_open = true
				connected.emit()
			while socket.get_available_packet_count() > 0:
				var data = JSON.parse_string(socket.get_packet().get_string_from_utf8())
				if typeof(data) == TYPE_DICTIONARY:
					message.emit(data)
		WebSocketPeer.STATE_CLOSED:
			# Covers both a dropped connection and a failed connect attempt.
			socket = null
			_was_open = false
			disconnected.emit()
