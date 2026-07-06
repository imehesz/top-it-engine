extends Node
## Autoload "Skins" (plural — plain "Skin" is a Godot native class and the
## parser resolves that first): the look-and-feel layer. Loads themes/<id>/theme.json —
## the id comes from the deck's "theme" field — and serves textures, colors
## and sounds to the rest of the game. Game code stays mechanics-only; a
## theme folder (theme.json + the assets it names) restyles everything.
##
## Every accessor degrades gracefully: a missing file, key, or whole theme
## just means the caller keeps its code-built look. So a theme can start as
## an empty JSON and grow one asset at a time.
##
## Paths inside theme.json are relative to the theme folder; absolute
## res:// or user:// paths also work (user:// lets players drop in themes
## without rebuilding the game).

const THEME_DIR := "res://themes"
const DEFAULT_THEME := "circuit"

var theme_id := ""
var data: Dictionary = {}
var _dir := ""
var _textures := {} # path -> Texture2D or null (misses cached too)
var _streams := {} # path -> AudioStream or null


func _ready() -> void:
	load_theme(str(Decks.get_deck().get("theme", DEFAULT_THEME)))


func load_theme(id: String) -> void:
	theme_id = id
	_dir = "%s/%s" % [THEME_DIR, id]
	data = {}
	_textures = {}
	_streams = {}
	var file := FileAccess.open(_dir + "/theme.json", FileAccess.READ)
	if file == null:
		push_warning("Skin: no theme.json for '%s' — using the unthemed look" % id)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Skin: themes/%s/theme.json is not valid JSON" % id)
		return
	data = parsed


## images.<key> from theme.json; null when the theme doesn't provide it.
func tex(key: String) -> Texture2D:
	return _texture(str(data.get("images", {}).get(key, "")))


## buttons.<role>; null means the button keeps its plain text look.
func button_tex(role: String) -> Texture2D:
	return _texture(str(data.get("buttons", {}).get(role, "")))


## colors.<key> parsed from "#rrggbb" (any Color.from_string form works).
func color(key: String, fallback: Color) -> Color:
	var raw := str(data.get("colors", {}).get(key, ""))
	return fallback if raw == "" else Color.from_string(raw, fallback)


func music() -> AudioStream:
	return _stream(str(data.get("audio", {}).get("music", "")))


func sfx(key: String) -> AudioStream:
	return _stream(str(data.get("audio", {}).get("sfx", {}).get(key, "")))


func _path(rel: String) -> String:
	if rel.begins_with("res://") or rel.begins_with("user://"):
		return rel
	return _dir + "/" + rel


## Imported resources load normally; raw files (user:// themes, or assets
## added without an editor import pass) load from disk at runtime.
func _texture(rel: String) -> Texture2D:
	if rel == "":
		return null
	var path := _path(rel)
	if _textures.has(path):
		return _textures[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null:
			t = ImageTexture.create_from_image(img)
	if t == null:
		push_warning("Skin: missing image %s" % path)
	_textures[path] = t
	return t


func _stream(rel: String) -> AudioStream:
	if rel == "":
		return null
	var path := _path(rel)
	if _streams.has(path):
		return _streams[path]
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path) as AudioStream
	elif FileAccess.file_exists(path):
		match path.get_extension().to_lower():
			"ogg":
				s = AudioStreamOggVorbis.load_from_file(path)
			"mp3":
				s = AudioStreamMP3.load_from_file(path)
			"wav":
				s = AudioStreamWAV.load_from_file(path)
	if s == null:
		push_warning("Skin: missing audio %s" % path)
	_streams[path] = s
	return s
