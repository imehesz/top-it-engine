extends Control
## Splash: shows the theme's splash art, kicks off the theme music, and
## moves to the landing page after a beat (or on the first tap). A theme
## without splash art skips straight through.

const HOLD_SECONDS := 2.5

var _done := false


func _ready() -> void:
	AudioManager.play_music()
	var art := Skins.tex("splash")
	if art == null:
		_go.call_deferred()
		return
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var img := TextureRect.new()
	img.texture = art
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(img)
	get_tree().create_timer(HOLD_SECONDS).timeout.connect(_go)


func _input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventKey and event.pressed):
		_go()


func _go() -> void:
	if _done:
		return
	_done = true
	# Mobile browsers keep audio locked until a user gesture. When the
	# splash is dismissed by tap this call runs inside that gesture, so
	# the music (re)starts reliably on iOS/Android Safari/Chrome; it's a
	# no-op when the music is already audible (desktop, or timer skip
	# after the context was unlocked earlier).
	AudioManager.play_music()
	UI.change_scene(self, "res://scenes/landing.tscn")
