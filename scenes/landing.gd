extends Control
## Landing page: title placeholder + main navigation.

const VERSION := "0.1.0"


func _ready() -> void:
	var col := UI.scene_column(self)
	UI.h1(col, "TOP-IT")
	var sub := UI.label(col, "the dynamic card battle engine", 16)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.modulate = Color(1, 1, 1, 0.6)
	UI.spacer(col, 24)
	UI.button(col, "PLAY", func() -> void: UI.change_scene(self, "res://scenes/play.tscn"), 24, "play")
	UI.button(col, "LEADERBOARD", func() -> void: UI.change_scene(self, "res://scenes/leaderboard.tscn"), 24, "leaderboard")
	UI.button(col, "SETTINGS", func() -> void: UI.change_scene(self, "res://scenes/settings.tscn"), 24, "settings")
	UI.button(col, "ABOUT", func() -> void: UI.change_scene(self, "res://scenes/about.tscn"), 24, "about")
	UI.spacer(col, 24)
	var ver := UI.label(col, "v" + VERSION, 13)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ver.modulate = Color(1, 1, 1, 0.4)
