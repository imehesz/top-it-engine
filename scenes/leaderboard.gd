extends Control
## Leaderboard: ranked wins per bracket (2/3/4-player games), paginated,
## from GET /leaderboard on the game server. Only all-human games count;
## arena guests play ranked but can't be listed (no account to pin the
## wins to).

const BRACKETS := [[2, "1 vs 1"], [3, "3 PLAYERS"], [4, "4 PLAYERS"]]

var bracket := 2
var page := 1
var rows_box: VBoxContainer
var status_label: Label
var page_label: Label
var prev_btn: Button
var next_btn: Button
var bracket_btns := {}
var http: HTTPRequest
var last_row_count := 0


func _ready() -> void:
	var col := UI.scene_column(self, 440.0)
	UI.h1(col, "LEADERBOARD")
	UI.spacer(col)

	var tabs := UI.row(col)
	for b in BRACKETS:
		var btn := UI.button(tabs, b[1], _on_bracket.bind(int(b[0])), 18, "bracket_%d" % int(b[0]))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.toggle_mode = true
		bracket_btns[int(b[0])] = btn

	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 4)
	rows_box.custom_minimum_size = Vector2(0, 340)
	rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(rows_box)

	status_label = UI.label(col, "", 15)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var nav := UI.row(col)
	prev_btn = UI.button(nav, "< PREV", _on_prev, 18, "prev")
	prev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_label = UI.label(nav, "page 1", 18)
	page_label.custom_minimum_size = Vector2(120, 0)
	page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	next_btn = UI.button(nav, "NEXT >", _on_next, 18, "next")
	next_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	UI.spacer(col, 6)
	UI.button(col, "BACK", func() -> void: UI.change_scene(self, "res://scenes/landing.tscn"), 20, "back")

	http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(_on_response)
	_fetch()


func _on_bracket(b: int) -> void:
	bracket = b
	page = 1
	_fetch()


func _on_prev() -> void:
	if page > 1:
		page -= 1
		_fetch()


func _on_next() -> void:
	page += 1
	_fetch()


func _fetch() -> void:
	for k in bracket_btns:
		bracket_btns[k].button_pressed = (k == bracket)
	page_label.text = "page %d" % page
	status_label.text = "Loading..."
	http.cancel_request()
	http.request(Net.api_url("/leaderboard?bracket=%d&page=%d" % [bracket, page]))


func _on_response(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	for child in rows_box.get_children():
		child.queue_free()
	var data = JSON.parse_string(body.get_string_from_utf8())
	if code != 200 or typeof(data) != TYPE_DICTIONARY:
		status_label.text = "Leaderboard unavailable — is the server up?"
		last_row_count = 0
		_refresh_nav()
		return
	var rows: Array = data.get("rows", [])
	last_row_count = rows.size()
	if rows.is_empty():
		status_label.text = "No ranked games in this bracket yet." if page == 1 else "No more entries."
	else:
		status_label.text = ""
		var header := UI.row(rows_box)
		_cell(header, "RANK", 70, 14).modulate = Color(1, 1, 1, 0.5)
		_cell(header, "PLAYER", 0, 14, true).modulate = Color(1, 1, 1, 0.5)
		_cell(header, "WINS", 70, 14).modulate = Color(1, 1, 1, 0.5)
		for r in rows:
			var row := UI.row(rows_box)
			_cell(row, "#%d" % int(r.get("rank", 0)), 70)
			_cell(row, str(r.get("name", "")), 0, 18, true)
			_cell(row, str(int(r.get("wins", 0))), 70)
	_refresh_nav()


func _cell(parent: Node, text: String, width: int, size := 19, expand := false) -> Label:
	var l := UI.label(parent, text, size)
	if width > 0:
		l.custom_minimum_size = Vector2(width, 0)
	if expand:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _refresh_nav() -> void:
	prev_btn.disabled = page <= 1
	next_btn.disabled = last_row_count < 20 # short page = nothing further
