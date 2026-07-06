extends Node
## Autoload: routes the three settings sliders onto the AudioServer buses
## (Master / Music / SFX from default_bus_layout.tres). Any future
## AudioStreamPlayer just sets its `bus` property and inherits the mix.
## No audio assets are wired up yet — mechanics first.


func _ready() -> void:
	apply_volumes()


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
