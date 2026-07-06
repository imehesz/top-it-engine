extends Control
## Settings: audio sliders bound to the AudioServer buses (Master/Music/SFX)
## and the player name, all persisted locally by SaveManager.

var name_input: LineEdit


func _ready() -> void:
	var col := UI.scene_column(self)
	UI.h1(col, "SETTINGS")
	UI.spacer(col)

	# Music gives live feedback by itself (it keeps playing); the other two
	# sliders click at each step so the level is audible while dragging.
	_slider(col, "Global Volume", SaveManager.global_volume, func(v: int) -> void:
		SaveManager.global_volume = v)
	_slider(col, "Music Volume", SaveManager.music_volume, func(v: int) -> void:
		SaveManager.music_volume = v, false)
	_slider(col, "SFX Volume", SaveManager.sfx_volume, func(v: int) -> void:
		SaveManager.sfx_volume = v)

	UI.spacer(col)
	UI.label(col, "Player Name")
	name_input = UI.input(col, "Your name", 22)
	name_input.max_length = SaveManager.PLAYER_NAME_MAX
	name_input.text = SaveManager.player_name
	name_input.text_submitted.connect(func(_t: String) -> void: _save_name())

	UI.spacer(col, 24)
	UI.button(col, "BACK", _on_back, 24, "back")


func _slider(parent: Node, title: String, value: int, setter: Callable, tap_feedback := true) -> void:
	var r := UI.row(parent)
	var l := UI.label(r, title, 18)
	l.custom_minimum_size = Vector2(180, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var s := HSlider.new()
	s.min_value = 0
	s.max_value = 10
	s.step = 1
	s.value = value
	s.custom_minimum_size = Vector2(0, 44)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(v: float) -> void:
		setter.call(int(v))
		SaveManager.save_settings()
		AudioManager.apply_volumes()
		if tap_feedback:
			AudioManager.sfx("tap"))
	r.add_child(s)


func _save_name() -> void:
	SaveManager.set_player_name(name_input.text)
	name_input.text = SaveManager.player_name


func _on_back() -> void:
	_save_name()
	UI.change_scene(self, "res://scenes/landing.tscn")
