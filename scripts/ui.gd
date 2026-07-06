class_name UI
## Bare-bones control builders so every scene lays itself out in code —
## mechanics first, real art/design later. Everything is containers and
## theme overrides, so swapping in a designed theme won't touch game code.
## Sizes lean big: the desktop build must stay finger-friendly.


## Full-rect margin + centered column; every menu scene starts here.
## Sized for the 480x800 portrait viewport (same as i-know-flags).
static func scene_column(root: Control, width := 420.0) -> VBoxContainer:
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


static func button(parent: Node, text: String, cb: Callable, size := 24) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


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
