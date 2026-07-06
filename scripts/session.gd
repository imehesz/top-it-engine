class_name Session
## Carries transient state between scenes (change_scene_to_file can't pass
## arguments). The play menu writes `game` before switching to the game
## scene; the game scene reads it.

## For online games: the server's game_start message plus {"mode": "online"}.
## For bot games: {"mode": "local"} (the game scene spins up LocalGame).
static var game: Dictionary = {}
