class_name UI
## Control builders so every scene lays itself out in code. The look comes
## from the Skin autoload (themes/<id>/theme.json): buttons that pass a
## `role` render as that role's theme image with the label baked into the
## art; everything degrades to the plain code-built look when the theme
## doesn't provide an asset. Sizes lean big: finger-friendly everywhere.


## Full-rect margin + centered column; every menu scene starts here.
## Sized for the 480x800 portrait viewport (same as i-know-flags).
## Also drops the theme's background art behind the content.
static func scene_column(root: Control, width := 420.0) -> VBoxContainer:
	background(root)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(width, 0)
	column.add_theme_constant_override("separation", 14)
	center.add_child(column)
	return column


static func h1(parent: Node, text: String) -> Label:
	var l := label(parent, text, 42)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


static func label(parent: Node, text: String, size := 18) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


## `role` names a button image in the theme ("play", "back", ...); when the
## theme provides it the label is baked into the art, otherwise the button
## stays plain text. Every button plays the theme's tap sound.
static func button(parent: Node, text: String, cb: Callable, size := 24, role := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(func() -> void: AudioManager.sfx("tap"))
	b.pressed.connect(cb)
	parent.add_child(b)
	if role != "":
		skin_button(b, role)
	return b


## Restyles an existing Button with the theme's image for `role` (no-op if
## the theme has none). The art becomes the button's styleboxes, so state
## feedback comes from tinting: darker while pressed / toggled on, faded
## when disabled. Labels live in the art, so the text is cleared.
static func skin_button(b: Button, role: String) -> void:
	var t := Skins.button_tex(role)
	if t == null:
		return
	b.text = ""
	b.focus_mode = Control.FOCUS_NONE
	for state in [["normal", Color.WHITE], ["hover", Color(1.08, 1.08, 1.08)],
			["pressed", Color(0.72, 0.72, 0.72)], ["disabled", Color(0.42, 0.42, 0.42)]]:
		var sb := StyleBoxTexture.new()
		sb.texture = t
		sb.modulate_color = state[1]
		b.add_theme_stylebox_override(state[0], sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## The theme's background art, pinned behind everything in the scene.
static func background(root: Control) -> void:
	var t := Skins.tex("background")
	if t == null:
		return
	var tr := TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tr)
	root.move_child(tr, 0)


static func row(parent: Node, separation := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	parent.add_child(h)
	return h


static func input(parent: Node, placeholder: String, size := 22) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, 56)
	e.add_theme_font_size_override("font_size", size)
	parent.add_child(e)
	return e


static func spacer(parent: Node, height := 12.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	parent.add_child(c)
	return c


static func change_scene(node: Node, path: String) -> void:
	node.get_tree().change_scene_to_file(path)
