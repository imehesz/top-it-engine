extends Control
## The table. Pure renderer of the game protocol (see server/README.md):
## online games stream messages from Net, bot games from a LocalGame node
## emitting the identical messages — one code path renders both.
##
## Card-choice rules: every round the picker leads ANY card from their
## hand face up + names the stat; everyone else sees it and answers with
## any card from their own hand (dump a loser, spend the cheapest winner,
## or force a tie). So the UI is built around a hand strip: tap a card
## below to inspect it in the big panel; as picker you commit by tapping
## a stat, as responder by tapping PLAY.
##
## Portrait 480x800 (same dimensions as i-know-flags).

const WIN_COLOR := Color(0.55, 1.0, 0.55)
const LOSE_COLOR := Color(1.0, 0.55, 0.55)
const TIE_COLOR := Color(1.0, 0.9, 0.5)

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
var lead_seat := -1
var lead_card: Dictionary = {}
var lead_stat := ""
var pick_deadline_ms := 0

# UI
var round_label: Label
var status_label: Label
var timer_bar: ProgressBar
var opp_panels := {} # seat -> {box, name_label, card_label, stats_label}
var my_name_label: Label
var my_card_label: Label
var play_btn: Button
var hand_strip: HBoxContainer
var hand_buttons: Array = []
var stat_buttons := {} # stat key -> Button
var overlay: Control
var overlay_title: Label
var overlay_body: Label
var gp_row: HBoxContainer
var gp_buttons: Array = []
var overlay_back_btn: Button


func _ready() -> void:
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
			_build_table()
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
			if seat != you and seat != lead_seat and opp_panels.has(seat):
				opp_panels[seat].stats_label.text = "card locked in"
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
	selected_idx = clampi(selected_idx, 0, maxi(0, my_hand.size() - 1))
	round_label.text = "ROUND %d/%d" % [round_no, total_rounds]
	for seat in opp_panels:
		_reset_opp_panel(seat)
	_refresh_scores()
	_refresh_hand()
	_show_selected_card()
	if i_am_picker:
		_set_status("Your lead! Tap a card below, then tap the stat to fight on.")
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
		if opp_panels.has(lead_seat):
			_opp_show_card(lead_seat, lead_card, lead_stat, true)
		var def := _stat_def(lead_stat)
		_set_status("Beat %s: %s! Tap a card below — win it, tie it, or dump a weak one."
				% [str(def.get("label", lead_stat)), str(lead_card.get("stats", {}).get(lead_stat))])
		_show_selected_card()
		_arm_timer(int(msg.get("ends_in", 0)))


func _commit_lead(stat_key: String) -> void:
	if phase != "pick" or not i_am_picker or have_committed or my_hand.is_empty():
		return
	have_committed = true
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
	timer_bar.visible = false
	var stat_key := str(msg.get("stat", ""))
	var winner := int(msg.get("winner", -1))
	scores = msg.get("scores", scores)
	_refresh_scores()
	var stat_def := _stat_def(stat_key)
	for entry in msg.get("cards", []):
		var seat := int(entry.get("seat", -1))
		var card: Dictionary = entry.get("card", {})
		if seat == you:
			# Drop the card that actually got played (mine or auto-played).
			my_hand = my_hand.filter(func(c): return str(c.get("id", "")) != str(card.get("id", "")))
			selected_idx = 0
			_flash_my_panel(winner)
		else:
			_opp_show_card(seat, card, stat_key, false)
			opp_panels[seat].box.modulate = WIN_COLOR if seat == winner else (TIE_COLOR if winner == -1 else Color.WHITE)
	_refresh_hand()
	_show_selected_card()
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
	var mine := contenders.has(you)
	_open_overlay("GOLDEN POINT!", "", false)
	gp_row.visible = mine
	if mine:
		overlay_body.text = "%s — tied!\nPick a face-down card. A random stat decides everything." % " vs ".join(names)
		for b in gp_buttons:
			b.disabled = false
			b.text = "?"
	else:
		overlay_body.text = "%s face off for the win..." % " vs ".join(names)


func _gp_pick(index: int) -> void:
	for b in gp_buttons:
		b.disabled = true
	gp_buttons[index].text = "PICKED"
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
	UI.button(top, "LEAVE", _on_leave, 14)

	timer_bar = ProgressBar.new()
	timer_bar.custom_minimum_size = Vector2(0, 10)
	timer_bar.show_percentage = false
	timer_bar.visible = false
	col.add_child(timer_bar)

	# Opponents strip; panels get filled once game_start arrives.
	var opp_strip := HBoxContainer.new()
	opp_strip.name = "OppStrip"
	opp_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	opp_strip.add_theme_constant_override("separation", 8)
	opp_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(opp_strip)

	# My selected card: art is the hero — name strip, big image, card name,
	# stats in a 2x2 grid, PLAY underneath for the respond phase.
	var mine_center := CenterContainer.new()
	col.add_child(mine_center)
	var mine := PanelContainer.new()
	mine.name = "MyPanel"
	mine.custom_minimum_size = Vector2(440, 0)
	mine_center.add_child(mine)
	var mine_col := VBoxContainer.new()
	mine_col.add_theme_constant_override("separation", 6)
	mine.add_child(mine_col)
	my_name_label = UI.label(mine_col, "", 15)
	my_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var art := TextureRect.new()
	art.texture = load("res://assets/placeholder.svg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(0, 200)
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mine_col.add_child(art)
	my_card_label = UI.label(mine_col, "", 20)
	my_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var stats_grid := GridContainer.new()
	stats_grid.name = "StatsGrid"
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", 8)
	stats_grid.add_theme_constant_override("v_separation", 8)
	mine_col.add_child(stats_grid)
	play_btn = UI.button(mine_col, "PLAY THIS CARD", _commit_response, 18)
	play_btn.visible = false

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
		var b := UI.button(gp_row, "?", _gp_pick.bind(i), 30)
		b.custom_minimum_size = Vector2(100, 140)
		gp_buttons.append(b)
	overlay_back_btn = UI.button(overlay_col, "BACK TO MENU", _on_leave, 20)


func _build_table() -> void:
	var opp_strip: HBoxContainer = _find(self, "OppStrip")
	for child in opp_strip.get_children():
		child.queue_free()
	opp_panels = {}
	for seat in players.size():
		if seat == you:
			continue
		# Three of these must fit the 480-wide portrait viewport in a 4p game.
		var box := PanelContainer.new()
		box.custom_minimum_size = Vector2(144, 0)
		opp_strip.add_child(box)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		box.add_child(v)
		var name_label := UI.label(v, "", 14)
		var card_label := UI.label(v, "", 15)
		card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var stats_label := UI.label(v, "", 12)
		opp_panels[seat] = {"box": box, "name_label": name_label, "card_label": card_label, "stats_label": stats_label}
		_reset_opp_panel(seat)
	_refresh_scores()
	_refresh_hand()
	_show_selected_card()


func _reset_opp_panel(seat: int) -> void:
	var p: Dictionary = opp_panels[seat]
	p.box.modulate = Color.WHITE
	p.card_label.text = "[ TOP-IT ]"
	p.stats_label.text = "face down"


## Renders a face-up card in an opponent panel; the fought stat gets a
## marker. Used for the picker's lead and again at the reveal.
func _opp_show_card(seat: int, card: Dictionary, stat_key: String, is_lead: bool) -> void:
	var p: Dictionary = opp_panels[seat]
	p.card_label.text = str(card.get("name", "?"))
	var lines := []
	if is_lead:
		lines.append("LEADS WITH:")
	for s in stats:
		var key := str(s["key"])
		var mark := "▶ " if key == stat_key else "   "
		lines.append("%s%s: %s" % [mark, str(s["label"]), str(card.get("stats", {}).get(key))])
	p.stats_label.text = "\n".join(lines)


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
	if have_committed:
		# Choice is locked for this round; keep the strip in sync.
		for j in hand_buttons.size():
			hand_buttons[j].button_pressed = (j == selected_idx)
		return
	selected_idx = i
	for j in hand_buttons.size():
		hand_buttons[j].button_pressed = (j == i)
	_show_selected_card()


## The big panel always shows the currently selected hand card. As picker
## in the pick phase the stat buttons are the commit action; as responder
## in the respond phase the PLAY button is.
func _show_selected_card() -> void:
	var stats_grid: GridContainer = _find(self, "StatsGrid")
	for child in stats_grid.get_children():
		child.queue_free()
	stat_buttons = {}
	if my_hand.is_empty():
		my_card_label.text = "—"
		play_btn.visible = false
		return
	selected_idx = clampi(selected_idx, 0, my_hand.size() - 1)
	var card: Dictionary = my_hand[selected_idx]
	my_card_label.text = str(card.get("name", "?"))
	var can_lead := phase == "pick" and i_am_picker and not have_committed
	for s in stats:
		var key := str(s["key"])
		var b := Button.new()
		b.text = "%s\n%s %s" % [str(s["label"]), str(card.get("stats", {}).get(key)),
				"▲" if bool(s["higher_wins"]) else "▼"]
		b.custom_minimum_size = Vector2(208, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 15)
		b.disabled = not can_lead
		b.pressed.connect(_commit_lead.bind(key))
		stats_grid.add_child(b)
		stat_buttons[key] = b
	play_btn.visible = phase == "respond" and not i_am_picker
	play_btn.disabled = have_committed


func _flash_my_panel(winner: int) -> void:
	var mine: PanelContainer = _find(self, "MyPanel")
	mine.modulate = WIN_COLOR if winner == you else (TIE_COLOR if winner == -1 else LOSE_COLOR)
	get_tree().create_timer(2.0).timeout.connect(func() -> void:
		if is_instance_valid(mine):
			mine.modulate = Color.WHITE)


func _refresh_scores() -> void:
	my_name_label.text = "%s (you) — %d" % [_name_of(you), int(scores[you]) if you < scores.size() else 0]
	for seat in opp_panels:
		opp_panels[seat].name_label.text = "%s — %d" % [_name_of(seat), int(scores[seat])]


func _arm_timer(ends_in: int) -> void:
	if ends_in > 0:
		timer_bar.max_value = ends_in
		timer_bar.value = ends_in
		timer_bar.visible = true
		pick_deadline_ms = Time.get_ticks_msec() + ends_in * 1000
	else:
		timer_bar.visible = false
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


func _find(node: Node, node_name: String) -> Node:
	return node.find_child(node_name, true, false)


func _on_leave() -> void:
	if local_game == null:
		Net.close()
	UI.change_scene(self, "res://scenes/landing.tscn")
