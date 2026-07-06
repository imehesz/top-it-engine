extends Node
## Autoload: routes the three settings sliders onto the AudioServer buses
## (Master / Music / SFX from default_bus_layout.tres) and plays the
## current theme's music and sound effects. Streams come from Skin, so a
## theme without audio simply stays silent — no special-casing anywhere.

var _music: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_next := 0


func _ready() -> void:
	apply_volumes()
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	for i in 4: # overlapping effects (tap + reveal etc.) get their own voice
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_sfx_pool.append(p)


## Starts (or keeps) the theme's looping background music. Safe to call on
## every scene change; it only restarts when the stream actually changed.
func play_music() -> void:
	var stream := Skins.music()
	if stream == null:
		_music.stop()
		_music.stream = null
		return
	if _music.stream == stream and _music.playing:
		return
	if "loop" in stream: # ogg/mp3 loop flag
		stream.loop = true
	elif stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_music.stream = stream
	_music.play()


## Fire-and-forget theme sound effect ("tap", "play_card", "win", ...).
func sfx(key: String) -> void:
	var stream := Skins.sfx(key)
	if stream == null:
		return
	var p := _sfx_pool[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_pool.size()
	p.stream = stream
	p.play()


## Volumes are 0..10 steps (SaveManager persists them between sessions).
func apply_volumes() -> void:
	_set_bus("Master", SaveManager.global_volume)
	_set_bus("Music", SaveManager.music_volume)
	_set_bus("SFX", SaveManager.sfx_volume)


func _set_bus(bus_name: String, step: int) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, step <= 0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(step / 10.0, 0.0005, 1.0)))
