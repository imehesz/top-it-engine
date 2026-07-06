extends Node
class_name LocalGame
## Offline 1v1 vs the bot. Emits the exact same protocol messages the
## server sends (game_start, round_start, picker_played, responded,
## round_result, gp_*, game_over), so the game scene renders online and
## offline games through one code path. Seat 0 is always the human, seat 1
## the bot. Bot games are just for fun: never ranked, never recorded.
##
## Round flow (card-choice rules): the picker plays any card from their
## hand face up + names the stat; the other side sees it and answers with
## any card from their own hand; best value takes the round, ties score
## nobody and keep the picker.

signal message(msg: Dictionary)

const REVEAL_SECS := 3.0
const AI_DELAY_SECS := 1.2

var deck: Dictionary
var hands: Array # remaining cards per seat; played cards are removed
var round_no := 1
var picker := 0
var scores := [0, 0]
var phase := "waiting" # pick | respond | reveal | gp_pick | gp_reveal | over

var played_card: Dictionary = {}
var played_stat := ""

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
	played_card = {}
	played_stat = ""
	message.emit({
		"t": "round_start",
		"round": round_no,
		"picker": picker,
		"scores": scores,
		"ends_in": 0,
	})
	if picker == 1:
		_delay(AI_DELAY_SECS, func() -> void:
			var lead := TopRules.ai_picker_play(hands[1], deck)
			_play(lead["card"], lead["stat"]))


## Human lead from the game scene: card id + stat key.
func play(card_id: String, stat_key: String) -> void:
	if phase != "pick" or picker != 0:
		return
	if not deck["stats"].any(func(s): return str(s["key"]) == stat_key):
		return
	for c in hands[0]:
		if str(c["id"]) == card_id:
			_play(c, stat_key)
			return


func _play(card: Dictionary, stat_key: String) -> void:
	phase = "respond"
	played_card = card
	played_stat = stat_key
	message.emit({
		"t": "picker_played",
		"seat": picker,
		"card": card,
		"stat": stat_key,
		"ends_in": 0,
	})
	var responder := 1 - picker
	if responder == 1:
		_delay(AI_DELAY_SECS, func() -> void:
			if phase != "respond":
				return
			var stat := _stat_def(played_stat)
			var target := float(played_card["stats"][played_stat])
			_respond_with(1, TopRules.ai_respond(hands[1], stat, target, deck)))
	elif hands[0].size() == 1:
		# One card left = no choice; play it for the human after a beat.
		_delay(0.8, func() -> void:
			if phase == "respond":
				_respond_with(0, hands[0][0]))


## Human response from the game scene.
func respond(card_id: String) -> void:
	if phase != "respond" or picker == 0:
		return
	for c in hands[0]:
		if str(c["id"]) == card_id:
			_respond_with(0, c)
			return


func _respond_with(seat: int, card: Dictionary) -> void:
	message.emit({"t": "responded", "seat": seat})
	_resolve_round(card)


func _resolve_round(response: Dictionary) -> void:
	phase = "reveal"
	var stat := _stat_def(played_stat)
	var cards := [{}, {}]
	cards[picker] = played_card
	cards[1 - picker] = response
	for seat in 2:
		hands[seat] = hands[seat].filter(func(c): return str(c["id"]) != str(cards[seat]["id"]))
	var winner := TopRules.resolve_round(cards, played_stat, bool(stat["higher_wins"]))
	if winner >= 0:
		scores[winner] += 1
	var next_picker := winner if winner >= 0 else picker # tie: picker stays
	message.emit({
		"t": "round_result",
		"round": round_no,
		"stat": played_stat,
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


func _stat_def(stat_key: String) -> Dictionary:
	for s in deck["stats"]:
		if str(s["key"]) == stat_key:
			return s
	return {}


func _delay(secs: float, fn: Callable) -> void:
	get_tree().create_timer(secs).timeout.connect(fn)
