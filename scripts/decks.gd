extends Node
## Autoload "Decks": loads and validates the deck JSON bundled with the
## client. Each deck is one self-contained folder:
##   decks/<deck_id>/<deck_id>.json  +  decks/<deck_id>/cards/<image>
## Deck schema v2 — stat definitions (key, label, higher_wins) live once
## on the deck; cards carry only values. The UI renders whatever stats the
## deck declares; nothing is hardcoded.
## Online games use the deck data the SERVER sends in game_start; this
## local copy drives the offline bot mode and the card art lookups.

const DECK_DIR := "res://decks"
const DEFAULT_DECK := "modern-classics-1990-2010"

var decks: Dictionary = {} # deck_id -> deck Dictionary


func _ready() -> void:
	load_deck(DEFAULT_DECK)


func get_deck(deck_id: String = DEFAULT_DECK) -> Dictionary:
	return decks.get(deck_id, {})


## Where a card's art lives inside its deck folder.
func card_art_path(image: String, deck_id: String = DEFAULT_DECK) -> String:
	return "%s/%s/cards/%s" % [DECK_DIR, deck_id, image]


func load_deck(deck_id: String) -> Dictionary:
	var path := "%s/%s/%s.json" % [DECK_DIR, deck_id, deck_id]
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Decks: cannot open %s" % path)
		return {}
	var deck = JSON.parse_string(file.get_as_text())
	if typeof(deck) != TYPE_DICTIONARY or not _validate(deck, deck_id):
		return {}
	_check_art(deck, deck_id)
	decks[deck_id] = deck
	return deck


## Dev-time sanity check: a card image that names a missing file (typo,
## wrong extension...) silently falls back to the placeholder in game, so
## call it out in the output instead.
func _check_art(deck: Dictionary, deck_id: String) -> void:
	for c in deck.get("cards", []):
		var image := str(c.get("image", ""))
		if image == "" or image == "placeholder.svg":
			continue
		var path := card_art_path(image, deck_id)
		if not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
			push_warning("Decks: %s card '%s' art not found: %s"
					% [deck_id, str(c.get("id", "?")), path])


func _validate(deck: Dictionary, deck_id: String) -> bool:
	var stats = deck.get("stats", [])
	var cards = deck.get("cards", [])
	if not (stats is Array) or stats.is_empty() or not (cards is Array) or cards.size() < 8:
		push_error("Decks: %s has no stats or too few cards" % deck_id)
		return false
	for s in stats:
		if not (s is Dictionary) or not s.has("key") or not s.has("label") or not s.has("higher_wins"):
			push_error("Decks: %s has a bad stat definition" % deck_id)
			return false
	var seen := {}
	for c in cards:
		var id := str(c.get("id", ""))
		if id == "" or seen.has(id):
			push_error("Decks: %s missing/duplicate card id '%s'" % [deck_id, id])
			return false
		seen[id] = true
		for s in stats:
			if typeof(c.get("stats", {}).get(s.key)) not in [TYPE_INT, TYPE_FLOAT]:
				push_error("Decks: %s card %s missing stat %s" % [deck_id, id, s.key])
				return false
	return true
