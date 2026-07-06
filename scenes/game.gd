extends Control
## The table. Pure renderer of the game protocol (see server/README.md):
## online games stream messages from Net, bot games from a LocalGame node
## emitting the identical messages — one code path renders both.
##
## Layout (portrait 480x800, landscape cards stacked): opponent/table card
## on top, your card right below it, both drawn with the real card
## artwork. The top slot shows the card back until something is face up —
## the picker's lead during the respond phase, then the round's telling
## card at the reveal (in 1v1 simply your opponent's card). Your slot
## always shows the hand card you have selected in the strip at the
## bottom; everyone commits with the PLAY button — the picker after also
## tapping the stat panel to fight on (so a stray tap can't play a card).

## Fallbacks for when the theme doesn't provide the equivalent entry —
## the working values come from Skin (see _ready).
const WIN_COLOR := Color(0.55, 1.0, 0.55)
const LOSE_COLOR := Color(1.0, 0.55, 0.55)
const TIE_COLOR := Color(1.0, 0.9, 0.5)

const CARD_FRONT := preload("res://assets/design/card_front_template.png")
const CARD_BACK := preload("res://assets/design/card_back.png")
const CARD_PLACEHOLDER := preload("res://assets/placeholder.svg")

var card_front: Texture2D = CARD_FRONT
var card_back: Texture2D = CARD_BACK
var win_color := WIN_COLOR
var lose_color := LOSE_COLOR
var tie_color := TIE_COLOR

## Geometry contract of the landscape card front template, as fractions of
## the card rect (x, y, w, h). FIXED across all games/themes from here on:
## future designs only change the artwork, the layout stays exactly here.
## Portrait photo window on the left, name plate top-right, then the stat
## panels top-left, top-right, bottom-left, bottom-right.
const PHOTO_RECT := Rect2(0.070, 0.102, 0.343, 0.766)
const NAME_RECT := Rect2(0.468, 0.106, 0.464, 0.078)
const STAT_RECTS: Array[Rect2] = [
	Rect2(0.4650, 0.2912, 0.2195, 0.2615),
	Rect2(0.7185, 0.2912, 0.2195, 0.2615),
	Rect2(0.4650, 0.6015, 0.2195, 0.2615),
	Rect2(0.7185, 0.6015, 0.2195, 0.2615),
]

var local_game: LocalGame # null when online

# game_start state
var you := -1
var players: Array = []
var stats: Array = []
var my_hand: Array = [] # remaining cards; played ones are removed
var total_rounds := 7
var pick_seconds := 0
var ranked := false

# live state
var round_no := 1
var picker := -1
var scores: Array = []
var phase := "waiting" # pick | respond | reveal | gp | over
var i_am_picker := false
var have_committed := false # played (as picker) or responded (as responder)
var selected_idx := 0
var selected_stat := "" # picker's chosen stat, armed but not yet played
var lead_seat := -1
var lead_card: Dictionary = {}
var lead_stat := ""
var pick_deadline_ms := 0

# UI
var round_label: Label
var status_label: Label
var timer_bar: ProgressBar
var scores_label: Label
var table := {} # opponent/table card frame parts (labels)
var mine := {}  # my card frame parts (buttons)
var play_btn: Button
var hand_strip: HBoxContainer
var hand_buttons: Array = []
var overlay: Control
var overlay_title: Label
var overlay_body: Label
var gp_row: HBoxContainer
var gp_buttons: Array = [] # TextureButtons showing the card back
var overlay_back_btn: Button


func _ready() -> void:
	if Skins.tex("card_front") != null:
		card_front = Skins.tex("card_front")
	if Skins.tex("card_back") != null:
		card_back = Skins.tex("card_back")
	win_color = Skins.color("win", WIN_COLOR)
	lose_color = Skins.color("lose", LOSE_COLOR)
	tie_color = Skins.color("tie", TIE_COLOR)
	_build_ui()
	if str(Session.game.get("mode", "local")) == "online":
		Net.message.connect(_on_message)
		Net.disconnected.connect(_on_net_lost)
		_on_message(Session.game) # the game_start that brought us here
		Net.send({"t": "ready"})
	else:
		local_game = LocalGame.new()
		add_child(local_game)
		local_game.message.connect(_on_message)
		local_game.begin()


func _exit_tree() -> void:
	if local_game == null:
		if Net.message.is_connected(_on_message):
			Net.message.disconnect(_on_message)
		if Net.disconnected.is_connected(_on_net_lost):
			Net.disconnected.disconnect(_on_net_lost)


func _process(_delta: float) -> void:
	if pick_deadline_ms > 0:
		var left := maxf(0.0, (pick_deadline_ms - Time.get_ticks_msec()) / 1000.0)
		timer_bar.value = left
		if left <= 0.0:
			pick_deadline_ms = 0


# --- message handling -------------------------------------------------------

func _on_message(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"game_start":
			you = int(msg.get("you", 0))
			players = msg.get("players", [])
			stats = msg.get("stats", [])
			my_hand = msg.get("hand", []).duplicate()
			total_rounds = int(msg.get("rounds", 7))
			pick_seconds = int(msg.get("pick_seconds", 0))
			ranked = bool(msg.get("ranked", false))
			scores = []
			for p in players:
				scores.append(0)
			_refresh_scores()
			_refresh_hand()
			_show_selected_card()
			_set_status("Dealing from the shared deck...")
		"round_start":
			round_no = int(msg.get("round", 1))
			picker = int(msg.get("picker", 0))
			scores = msg.get("scores", scores)
			_start_round(int(msg.get("ends_in", 0)))
		"picker_played":
			_on_picker_played(msg)
		"responded":
			var seat := int(msg.get("seat", -1))
			if seat != you and seat != lead_seat:
				_set_status("%s locked a card in..." % _name_of(seat))
		"round_result":
			_show_round_result(msg)
		"gp_start":
			_show_gp_start(msg)
		"gp_picked":
			var seat := int(msg.get("seat", -1))
			if seat != you:
				overlay_body.text = "%s locked in a card..." % _name_of(seat)
		"gp_result":
			_show_gp_result(msg)
		"game_over":
			_show_game_over(msg)
		"opp_left":
			var seat := int(msg.get("seat", -1))
			_set_status("%s left — their cards play on automatically." % _name_of(seat))


func _on_net_lost() -> void:
	_open_overlay("CONNECTION LOST", "The game server went away.", true)


# --- round flow --------------------------------------------------------------

func _start_round(ends_in: int) -> void:
	_close_overlay()
	phase = "pick"
	i_am_picker = (picker == you)
	have_committed = false
	lead_seat = -1
	lead_card = {}
	lead_stat = ""
	selected_stat = ""
	selected_idx = clampi(selected_idx, 0, maxi(0, my_hand.size() - 1))
	round_label.text = "ROUND %d/%d" % [round_no, total_rounds]
	_frame_show_back(table)
	mine.root.modulate = Color.WHITE
	_refresh_scores()
	_refresh_hand()
	_show_selected_card()
	if i_am_picker:
		_set_status("Your lead! Tap a card and the stat to fight on, then PLAY THIS CARD.")
	else:
		_set_status("%s is choosing a card..." % _name_of(picker))
	_arm_timer(ends_in)


func _on_picker_played(msg: Dictionary) -> void:
	phase = "respond"
	lead_seat = int(msg.get("seat", -1))
	lead_card = msg.get("card", {})
	lead_stat = str(msg.get("stat", ""))
	if lead_seat == you:
		_set_status("Waiting for the other player(s) to answer...")
	else:
		_frame_show_card(table, lead_card, lead_stat, Color.WHITE)
		_arm_dot(table, lead_stat) # amber orbit marks the stat to beat
		_set_status("Answer with any card — win it, tie it, or dump a weak one.")
		_show_selected_card()
		_arm_timer(int(msg.get("ends_in", 0)))


func _commit_lead(stat_key: String) -> void:
	if phase != "pick" or not i_am_picker or have_committed or my_hand.is_empty():
		return
	have_committed = true
	AudioManager.sfx("play_card")
	var card_id := str(my_hand[selected_idx].get("id", ""))
	if local_game != null:
		local_game.play(card_id, stat_key)
	else:
		Net.send({"t": "play", "card": card_id, "stat": stat_key})
	_show_selected_card()
	_set_status("Card played — waiting for the answer...")


func _commit_response() -> void:
	if phase != "respond" or i_am_picker or have_committed or my_hand.is_empty():
		return
	have_committed = true
	AudioManager.sfx("play_card")
	var card_id := str(my_hand[selected_idx].get("id", ""))
	if local_game != null:
		local_game.respond(card_id)
	else:
		Net.send({"t": "respond", "card": card_id})
	_show_selected_card()
	_set_status("Card played — waiting for the reveal...")


func _show_round_result(msg: Dictionary) -> void:
	phase = "reveal"
	pick_deadline_ms = 0
	timer_bar.modulate.a = 0.0
	var stat_key := str(msg.get("stat", ""))
	var winner := int(msg.get("winner", -1))
	AudioManager.sfx("win" if winner == you else ("tie" if winner == -1 else "lose"))
	scores = msg.get("scores", scores)
	_refresh_scores()
	var stat_def := _stat_def(stat_key)
	var cards: Array = msg.get("cards", [])
	var my_card: Dictionary = {}
	for entry in cards:
		if int(entry.get("seat", -1)) == you:
			my_card = entry.get("card", {})
	# Drop the card that actually got played (mine or auto-played for me).
	my_hand = my_hand.filter(func(c): return str(c.get("id", "")) != str(my_card.get("id", "")))
	selected_idx = 0
	# My slot: the card I fought with, tinted by how it went for me.
	_frame_show_card(mine, my_card, stat_key,
			win_color if winner == you else (tie_color if winner == -1 else lose_color))
	# Table slot: the round's telling opponent card — the winner's when an
	# opponent won, otherwise the lead (or the first opponent card in the
	# rare case I led a tied round).
	var show_seat := -1
	if winner >= 0 and winner != you:
		show_seat = winner
	elif lead_seat != you and lead_seat >= 0:
		show_seat = lead_seat
	else:
		for entry in cards:
			if int(entry.get("seat", -1)) != you:
				show_seat = int(entry.get("seat", -1))
				break
	for entry in cards:
		if int(entry.get("seat", -1)) == show_seat:
			_frame_show_card(table, entry.get("card", {}), stat_key,
					win_color if show_seat == winner else (tie_color if winner == -1 else lose_color))
	_refresh_hand()
	if winner == -1:
		_set_status("Tie on %s — nobody scores, cards discarded. %s leads again."
				% [str(stat_def.get("label", stat_key)), _name_of(int(msg.get("next_picker", picker)))])
	elif winner == you:
		_set_status("You take the round with %s!" % str(stat_def.get("label", stat_key)))
	else:
		_set_status("%s takes the round with %s." % [_name_of(winner), str(stat_def.get("label", stat_key))])


# --- golden point ------------------------------------------------------------

func _show_gp_start(msg: Dictionary) -> void:
	phase = "gp"
	var contenders: Array = msg.get("contenders", [])
	scores = msg.get("scores", scores)
	_refresh_scores()
	var names := []
	for seat in contenders:
		names.append(_name_of(seat))
	var involves_me := contenders.has(you)
	_open_overlay("GOLDEN POINT!", "", false)
	gp_row.visible = involves_me
	if involves_me:
		overlay_body.text = "%s — tied!\nPick a face-down card. A random stat decides everything." % " vs ".join(names)
		for b in gp_buttons:
			b.disabled = false
			b.modulate = Color.WHITE
	else:
		overlay_body.text = "%s face off for the win..." % " vs ".join(names)


func _gp_pick(index: int) -> void:
	AudioManager.sfx("play_card")
	for i in gp_buttons.size():
		gp_buttons[i].disabled = true
		gp_buttons[i].modulate = Color(0.6, 1.0, 1.0) if i == index else Color(1, 1, 1, 0.35)
	if local_game != null:
		local_game.gp_pick(index)
	else:
		Net.send({"t": "gp_pick", "index": index})


func _show_gp_result(msg: Dictionary) -> void:
	var stat_key := str(msg.get("stat", ""))
	var winner := int(msg.get("winner", -1))
	var stat_def := _stat_def(stat_key)
	var lines := ["Random stat: %s" % str(stat_def.get("label", stat_key)), ""]
	for entry in msg.get("cards", []):
		var seat := int(entry.get("seat", -1))
		var card: Dictionary = entry.get("card", {})
		lines.append("%s — %s (%s)" % [_name_of(seat), str(card.get("name", "?")),
				str(card.get("stats", {}).get(stat_key))])
	lines.append("")
	if winner == -1:
		lines.append("STILL TIED — drawing fresh cards...")
	elif winner == you:
		lines.append("YOU WIN THE GOLDEN POINT!")
	else:
		lines.append("%s wins the golden point." % _name_of(winner))
	gp_row.visible = false
	overlay_body.text = "\n".join(lines)


# --- game over ---------------------------------------------------------------

func _show_game_over(msg: Dictionary) -> void:
	phase = "over"
	AudioManager.sfx("game_over")
	var winner := int(msg.get("winner", -1))
	scores = msg.get("scores", scores)
	var lines := []
	for i in players.size():
		lines.append("%s — %d round%s" % [_name_of(i), int(scores[i]), "" if int(scores[i]) == 1 else "s"])
	lines.append("")
	lines.append("Ranked game — it counts!" if bool(msg.get("ranked", false)) else "Casual game — just for fun.")
	var title := "YOU WIN!" if winner == you else "%s WINS" % _name_of(winner)
	_open_overlay(title, "\n".join(lines), true)


# --- UI construction ---------------------------------------------------------

func _build_ui() -> void:
	UI.background(self)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var top := UI.row(col)
	round_label = UI.label(top, "", 18)
	round_label.custom_minimum_size = Vector2(110, 0)
	round_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label = UI.label(top, "Starting...", 14)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.button(top, "LEAVE", _on_leave, 14, "leave")

	timer_bar = ProgressBar.new()
	timer_bar.custom_minimum_size = Vector2(0, 10)
	timer_bar.show_percentage = false
	timer_bar.modulate.a = 0.0 # kept in the layout so phases don't reflow
	col.add_child(timer_bar)

	scores_label = UI.label(col, "", 14)
	scores_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# The two stacked landscape cards: opponent/table on top, mine below.
	table = _make_card_frame(col, false)
	mine = _make_card_frame(col, true)

	# Reserved-height action bar so PLAY appearing/vanishing between phases
	# doesn't reflow (and resize) the cards above it.
	var action := Control.new()
	action.custom_minimum_size = Vector2(0, 48)
	col.add_child(action)
	play_btn = Button.new()
	play_btn.text = "PLAY THIS CARD"
	play_btn.add_theme_font_size_override("font_size", 18)
	play_btn.pressed.connect(_on_play_pressed)
	UI.skin_button(play_btn, "play_card")
	play_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	play_btn.visible = false
	action.add_child(play_btn)

	# Hand strip: the remaining cards, tap to inspect/select.
	hand_strip = HBoxContainer.new()
	hand_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	hand_strip.add_theme_constant_override("separation", 4)
	col.add_child(hand_strip)

	# Shared overlay (golden point / game over).
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var overlay_center := CenterContainer.new()
	overlay_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(overlay_center)
	var overlay_panel := PanelContainer.new()
	overlay_panel.custom_minimum_size = Vector2(420, 0)
	overlay_center.add_child(overlay_panel)
	var overlay_col := VBoxContainer.new()
	overlay_col.add_theme_constant_override("separation", 14)
	overlay_panel.add_child(overlay_col)
	overlay_title = UI.h1(overlay_col, "")
	overlay_body = UI.label(overlay_col, "", 17)
	overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gp_row = UI.row(overlay_col, 14)
	gp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 3:
		var b := TextureButton.new()
		b.texture_normal = card_back
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.custom_minimum_size = Vector2(124, 84)
		b.pressed.connect(_gp_pick.bind(i))
		gp_row.add_child(b)
		gp_buttons.append(b)
	overlay_back_btn = UI.button(overlay_col, "BACK TO MENU", _on_leave, 20, "back_to_menu")


## Builds one landscape card widget: the front template with overlays
## anchored to the template's fixed geometry, plus a card-back cover for
## the face-down state. interactive=true makes the stat panels buttons
## (my card); false makes them labels (the opponent/table card).
func _make_card_frame(parent: Node, interactive: bool) -> Dictionary:
	var arc := AspectRatioContainer.new()
	arc.ratio = card_front.get_width() / float(card_front.get_height())
	arc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(arc)
	var root := Control.new()
	arc.add_child(root)
	var frame_tex := TextureRect.new()
	frame_tex.texture = card_front
	frame_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(frame_tex)
	var photo := TextureRect.new()
	photo.texture = CARD_PLACEHOLDER
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	root.add_child(photo)
	_anchor(photo, PHOTO_RECT)
	var name_label := Label.new()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	name_label.add_theme_constant_override("outline_size", 6)
	root.add_child(name_label)
	_anchor(name_label, NAME_RECT)
	var stat_controls: Array = []
	for i in 4:
		var c: Control
		if interactive:
			var b := Button.new()
			b.flat = true # the template's panels ARE the button visuals
			b.focus_mode = Control.FOCUS_NONE # armed stat shows as the orbit dot
			# Clip so long stat labels can't inflate the min size past the
			# anchored panel rect (Godot grows a clamped control rightward).
			b.clip_text = true
			b.add_theme_font_size_override("font_size", 10)
			b.add_theme_color_override("font_outline_color", Color.BLACK)
			b.add_theme_constant_override("outline_size", 5)
			b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.55))
			b.pressed.connect(_on_stat_pressed.bind(i))
			c = b
		else:
			var l := Label.new()
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.clip_text = true # same min-size clamp as the button variant
			l.add_theme_font_size_override("font_size", 10)
			l.add_theme_color_override("font_outline_color", Color.BLACK)
			l.add_theme_constant_override("outline_size", 5)
			c = l
		root.add_child(c)
		_anchor(c, STAT_RECTS[i])
		stat_controls.append(c)
	var dot := SelectionDot.new()
	dot.color = Skins.color("pick_dot", dot.color) if interactive \
			else Skins.color("beat_dot", Color(1.0, 0.65, 0.2))
	dot.set_anchors_preset(Control.PRESET_FULL_RECT)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.visible = false
	root.add_child(dot)
	var back := TextureRect.new()
	back.texture = card_back
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	return {"root": root, "photo": photo, "name_label": name_label, "stat_controls": stat_controls, "dot": dot, "back": back}


## Starts a frame's dot orbiting the given stat's panel (no-op on an
## unknown key). Any later _frame_show_* call on the frame hides it again.
func _arm_dot(f: Dictionary, stat_key: String) -> void:
	for i in mini(stats.size(), STAT_RECTS.size()):
		if str(stats[i]["key"]) == stat_key:
			f.dot.orbit = STAT_RECTS[i]
			f.dot.visible = true


func _frame_show_back(f: Dictionary) -> void:
	f.back.visible = true
	f.dot.visible = false
	f.root.modulate = Color.WHITE


## Face-up card in a frame; the fought stat (if any) gets a ▶ marker.
func _frame_show_card(f: Dictionary, card: Dictionary, marker_stat: String, tint: Color) -> void:
	f.back.visible = false
	f.dot.visible = false # _show_selected_card re-arms it when a stat is chosen
	f.root.modulate = tint
	f.photo.texture = _card_texture(card)
	f.name_label.text = str(card.get("name", "?"))
	for i in f.stat_controls.size():
		var c = f.stat_controls[i] # Button or Label; duck-typed for .text
		if i >= stats.size():
			c.visible = false
			continue
		var s: Dictionary = stats[i]
		var key := str(s["key"])
		c.visible = true
		# Marker sits on the short value line — prefixing the label line can
		# push it past the clip width on the wordier stats.
		c.text = "%s\n%s%s %s" % [str(s["label"]), "▶ " if key == marker_stat else "",
				str(card.get("stats", {}).get(key)), "▲" if bool(s["higher_wins"]) else "▼"]
		if c is Button:
			c.disabled = true


func _refresh_hand() -> void:
	for child in hand_strip.get_children():
		child.queue_free()
	hand_buttons = []
	for i in my_hand.size():
		var b := Button.new()
		b.text = _short_name(str(my_hand[i].get("name", "?")))
		b.clip_text = true
		b.toggle_mode = true
		b.button_pressed = (i == selected_idx)
		b.custom_minimum_size = Vector2(60, 52)
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(_on_hand_selected.bind(i))
		hand_strip.add_child(b)
		hand_buttons.append(b)


func _on_hand_selected(i: int) -> void:
	if have_committed or phase == "reveal":
		# Choice is locked for this round; keep the strip in sync.
		for j in hand_buttons.size():
			hand_buttons[j].button_pressed = (j == selected_idx)
		return
	selected_idx = i
	AudioManager.sfx("tap")
	for j in hand_buttons.size():
		hand_buttons[j].button_pressed = (j == i)
	_show_selected_card()


## My frame always shows the currently selected hand card (except during
## the reveal, when it shows the card I actually fought with). PLAY is the
## commit for both roles: as picker it stays disabled until a stat panel
## has been tapped to arm it, as responder the card alone is the answer.
func _show_selected_card() -> void:
	if my_hand.is_empty():
		if phase != "reveal":
			_frame_show_back(mine)
		play_btn.visible = false
		return
	selected_idx = clampi(selected_idx, 0, my_hand.size() - 1)
	var card: Dictionary = my_hand[selected_idx]
	_frame_show_card(mine, card, selected_stat if i_am_picker else "", Color.WHITE)
	var can_lead := phase == "pick" and i_am_picker and not have_committed
	for c in mine.stat_controls:
		if c is Button:
			c.disabled = not can_lead
	if i_am_picker and phase == "pick" and selected_stat != "":
		_arm_dot(mine, selected_stat)
	if phase == "pick" and i_am_picker:
		play_btn.visible = true
		play_btn.disabled = have_committed or selected_stat == ""
	else:
		play_btn.visible = phase == "respond" and not i_am_picker
		play_btn.disabled = have_committed


## Deck art lookup: use the real image if it's been added to the deck's
## folder (decks/<deck_id>/cards/<image>), otherwise the placeholder.
## Lets the user drop in car photos later without touching code.
func _card_texture(card: Dictionary) -> Texture2D:
	var image := str(card.get("image", ""))
	var path := Decks.card_art_path(image)
	if image != "" and image != "placeholder.svg" and ResourceLoader.exists(path):
		return load(path)
	return CARD_PLACEHOLDER


## Tapping a stat only arms it (▶ marker + PLAY lights up); the commit is
## the PLAY button, so a fat-fingered stat tap can't throw the round.
func _on_stat_pressed(i: int) -> void:
	if phase != "pick" or not i_am_picker or have_committed or i >= stats.size():
		return
	selected_stat = str(stats[i]["key"])
	AudioManager.sfx("tap")
	_show_selected_card()
	_set_status("Fighting on %s — tap PLAY THIS CARD to commit."
			% str(stats[i]["label"]))


func _on_play_pressed() -> void:
	if phase == "pick":
		if selected_stat != "":
			_commit_lead(selected_stat)
	else:
		_commit_response()


func _refresh_scores() -> void:
	var parts := []
	for i in players.size():
		var lead_mark := "▶ " if i == picker else ""
		var who := _name_of(i) + (" (you)" if i == you else "")
		parts.append("%s%s: %d" % [lead_mark, who, int(scores[i]) if i < scores.size() else 0])
	scores_label.text = "   ".join(parts)


func _arm_timer(ends_in: int) -> void:
	if ends_in > 0:
		timer_bar.max_value = ends_in
		timer_bar.value = ends_in
		timer_bar.modulate.a = 1.0
		pick_deadline_ms = Time.get_ticks_msec() + ends_in * 1000
	else:
		timer_bar.modulate.a = 0.0
		pick_deadline_ms = 0


func _open_overlay(title: String, body: String, terminal: bool) -> void:
	overlay.visible = true
	overlay_title.text = title
	overlay_body.text = body
	gp_row.visible = false
	overlay_back_btn.visible = terminal


func _close_overlay() -> void:
	overlay.visible = false


func _set_status(text: String) -> void:
	status_label.text = text


func _name_of(seat: int) -> String:
	if seat < 0 or seat >= players.size():
		return "?"
	return str(players[seat].get("name", "?"))


func _stat_def(stat_key: String) -> Dictionary:
	for s in stats:
		if str(s["key"]) == stat_key:
			return s
	return {}


## Hand-strip label: drop a leading year so "1992 McLaren F1" fits as
## "McLaren F1" in a 60px button.
static func _short_name(full: String) -> String:
	var parts := full.split(" ")
	if parts.size() > 1 and parts[0].length() == 4 and parts[0].is_valid_int():
		parts.remove_at(0)
	return " ".join(parts)


## Pins a control to a fractional rect of its parent (the card frame),
## so the overlays scale with whatever size the card renders at.
static func _anchor(c: Control, r: Rect2) -> void:
	c.anchor_left = r.position.x
	c.anchor_top = r.position.y
	c.anchor_right = r.position.x + r.size.x
	c.anchor_bottom = r.position.y + r.size.y
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0


func _on_leave() -> void:
	if local_game == null:
		Net.close()
	UI.change_scene(self, "res://scenes/landing.tscn")


## The armed-stat indicator: a comet dot slowly circling a stat panel.
## Movement reads "this stat is live" at a glance without covering the
## artwork the way a focus square would — cyan on my card (my pick), amber
## on the table card (the stat to beat). Full-card overlay, mouse-ignored;
## `orbit` is the panel rect as fractions of the card (a STAT_RECTS entry).
class SelectionDot extends Control:
	const LAPS_PER_SEC := 0.35
	const TRAIL := 10 # ghost dots behind the head, fading out
	const TRAIL_SPACING := 0.014 # laps between ghosts
	var color := Color(0.45, 1.0, 1.0) # circuit cyan
	var orbit := Rect2()
	var t := 0.0

	func _process(delta: float) -> void:
		if not visible:
			return
		t = fposmod(t + delta * LAPS_PER_SEC, 1.0)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(orbit.position * size, orbit.size * size)
		for k in TRAIL:
			var fade := 1.0 - k / float(TRAIL)
			var p := _perimeter_point(r, fposmod(t - k * TRAIL_SPACING, 1.0))
			draw_circle(p, 4.0 * (0.4 + 0.6 * fade), Color(color, fade))

	## Maps progress [0..1) to a point on the rect's border, clockwise
	## from the top-left corner.
	static func _perimeter_point(r: Rect2, along: float) -> Vector2:
		var d := along * 2.0 * (r.size.x + r.size.y)
		if d < r.size.x:
			return r.position + Vector2(d, 0)
		d -= r.size.x
		if d < r.size.y:
			return r.position + Vector2(r.size.x, d)
		d -= r.size.y
		if d < r.size.x:
			return r.position + Vector2(r.size.x - d, r.size.y)
		d -= r.size.x
		return r.position + Vector2(0, r.size.y - d)
