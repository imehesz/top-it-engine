extends Node
class_name LocalGame
## Offline 1v1 vs the bot. Emits the exact same protocol messages the
## server sends (game_start, round_start, round_result, gp_*, game_over),
## so the game scene renders online and offline games through one code
## path. Seat 0 is always the human, seat 1 the bot. Bot games are just
## for fun: never ranked, never recorded.

signal message(msg: Dictionary)

const REVEAL_SECS := 3.0
const AI_DELAY_SECS := 1.2

var deck: Dictionary
var hands: Array
var round_no := 1
var picker := 0
var scores := [0, 0]
var phase := "waiting" # pick | reveal | gp_pick | gp_reveal | over

var contenders: Array = []
var gp_cards := {} # seat -> [3 cards]
var gp_picks := {} # seat -> -1 until picked


func begin() -> void:
	deck = Decks.get_deck()
	hands = TopRules.deal_hands(deck, 2, 7)
	picker = randi() % 2
	message.emit({
		"t": "game_start",
		"you": 0,
		"players": [
			{"name": SaveManager.player_name, "is_ai": false},
			{"name": "BOT Axel", "is_ai": true},
		],
		"stats": deck["stats"],
		"hand": hands[0],
		"rounds": 7,
		"pick_seconds": 0, # no shot clock against the bot
		"ranked": false,
	})
	_delay(0.8, _start_round)


func _start_round() -> void:
	phase = "pick"
	message.emit({
		"t": "round_start",
		"round": round_no,
		"picker": picker,
		"scores": scores,
		"ends_in": 0,
	})
	if picker == 1:
		_delay(AI_DELAY_SECS, func() -> void:
			_resolve(TopRules.ai_pick_stat(hands[1][round_no - 1], deck)))


## Human stat pick from the game scene.
func pick(stat_key: String) -> void:
	if phase != "pick" or picker != 0:
		return
	for s in deck["stats"]:
		if str(s["key"]) == stat_key:
			_resolve(stat_key)
			return


func _resolve(stat_key: String) -> void:
	phase = "reveal"
	var higher := true
	for s in deck["stats"]:
		if str(s["key"]) == stat_key:
			higher = bool(s["higher_wins"])
	var cards := [hands[0][round_no - 1], hands[1][round_no - 1]]
	var winner := TopRules.resolve_round(cards, stat_key, higher)
	if winner >= 0:
		scores[winner] += 1
	var next_picker := winner if winner >= 0 else picker # tie: picker stays
	message.emit({
		"t": "round_result",
		"round": round_no,
		"stat": stat_key,
		"cards": [{"seat": 0, "card": cards[0]}, {"seat": 1, "card": cards[1]}],
		"winner": winner,
		"scores": scores,
		"next_picker": next_picker,
	})
	picker = next_picker
	_delay(REVEAL_SECS, func() -> void:
		if round_no < 7:
			round_no += 1
			_start_round()
		else:
			_evaluate())


func _evaluate() -> void:
	var lead := TopRules.leaders(scores)
	if lead.size() == 1:
		_finish(lead[0])
	else:
		contenders = lead
		_gp_round()


func _gp_round() -> void:
	phase = "gp_pick"
	# Golden point deals from a fresh shuffle of the FULL deck.
	var pool: Array = deck["cards"].duplicate()
	pool.shuffle()
	gp_cards = {}
	gp_picks = {}
	for i in contenders.size():
		gp_cards[contenders[i]] = pool.slice(i * 3, i * 3 + 3)
		gp_picks[contenders[i]] = -1
	message.emit({
		"t": "gp_start",
		"contenders": contenders,
		"scores": scores,
		"pick_seconds": 0,
	})
	if contenders.has(1):
		_delay(AI_DELAY_SECS, func() -> void: _gp_set(1, randi() % 3))


## Human blind pick (0..2) from the game scene.
func gp_pick(index: int) -> void:
	if phase == "gp_pick" and contenders.has(0):
		_gp_set(0, clampi(index, 0, 2))


func _gp_set(seat: int, index: int) -> void:
	if phase != "gp_pick" or gp_picks.get(seat, 0) != -1:
		return
	gp_picks[seat] = index
	message.emit({"t": "gp_picked", "seat": seat})
	for s in contenders:
		if gp_picks[s] == -1:
			return
	_gp_resolve()


func _gp_resolve() -> void:
	phase = "gp_reveal"
	var stat: Dictionary = deck["stats"][randi() % deck["stats"].size()]
	var cards := []
	for s in contenders:
		cards.append(gp_cards[s][gp_picks[s]])
	var idx := TopRules.resolve_round(cards, str(stat["key"]), bool(stat["higher_wins"]))
	var winner: int = contenders[idx] if idx >= 0 else -1
	var reveal := []
	for i in contenders.size():
		reveal.append({"seat": contenders[i], "card": cards[i]})
	message.emit({"t": "gp_result", "stat": stat["key"], "cards": reveal, "winner": winner})
	_delay(REVEAL_SECS, func() -> void:
		if winner >= 0:
			_finish(winner)
		else:
			_gp_round()) # keeps going until the tie is broken


func _finish(winner: int) -> void:
	phase = "over"
	message.emit({"t": "game_over", "winner": winner, "scores": scores, "ranked": false})


func _delay(secs: float, fn: Callable) -> void:
	get_tree().create_timer(secs).timeout.connect(fn)
