extends Node
## Autoload: persists local settings on this device (user://) via
## ConfigFile — player name, volumes and the multiplayer session token.
## Nothing here goes in source control or the database.

const SETTINGS_PATH := "user://settings.cfg"
const PLAYER_NAME_MAX := 16

var global_volume := 8 # 0..10, Master bus
var music_volume := 5  # 0..10, Music bus
var sfx_volume := 7    # 0..10, SFX bus
var player_name := ""  # shown to opponents instead of any account email
var mp_token := ""     # multiplayer session token from the game server


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		global_volume = int(cfg.get_value("audio", "global_volume", global_volume))
		music_volume = int(cfg.get_value("audio", "music_volume", music_volume))
		sfx_volume = int(cfg.get_value("audio", "sfx_volume", sfx_volume))
		player_name = str(cfg.get_value("player", "name", ""))
		mp_token = str(cfg.get_value("player", "mp_token", ""))
	if player_name.strip_edges() == "":
		player_name = "Player%03d" % (randi() % 1000)
		save_settings()


func set_player_name(new_name: String) -> void:
	new_name = new_name.strip_edges().substr(0, PLAYER_NAME_MAX)
	if new_name != "":
		player_name = new_name
	save_settings()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "global_volume", global_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("player", "name", player_name)
	cfg.set_value("player", "mp_token", mp_token)
	cfg.save(SETTINGS_PATH)
