class_name TopRules
## Pure Top-It rules, mirroring server/rules.js — the offline bot mode
## must behave exactly like the server. If a rule changes there, change
## it here too.


## cards: Array of card Dictionaries in seat order. Returns the winning
## index, or -1 when two or more share the best value (a tied round
## scores nothing for anyone — house rule).
static func resolve_round(cards: Array, stat_key: String, higher_wins: bool) -> int:
	var best := -1
	var best_value := 0.0
	var tied := false
	for i in cards.size():
		var v := float(cards[i]["stats"][stat_key])
		if best == -1 or (v > best_value if higher_wins else v < best_value):
			best = i
			best_value = v
			tied = false
		elif v == best_value:
			tied = true
	return -1 if tied else best


## Everyone draws from ONE shuffled copy of the deck, so hands never share
## a card. Returns num_players hands of hand_size cards.
static func deal_hands(deck: Dictionary, num_players: int, hand_size: int) -> Array:
	var cards: Array = deck["cards"].duplicate()
	cards.shuffle()
	var hands := []
	for p in num_players:
		hands.append(cards.slice(p * hand_size, (p + 1) * hand_size))
	return hands


## How many deck cards this value beats on one stat — the common currency
## for all AI decisions (raw values aren't comparable across stats).
static func beats_count(value: float, stat: Dictionary, deck: Dictionary) -> int:
	var key := str(stat["key"])
	var higher := bool(stat["higher_wins"])
	var beats := 0
	for other in deck["cards"]:
		var theirs := float(other["stats"][key])
		if (value > theirs) if higher else (value < theirs):
			beats += 1
	return beats


## AI/timeout stat pick for a fixed card: its statistically strongest stat.
static func ai_pick_stat(card: Dictionary, deck: Dictionary) -> String:
	var best_key := str(deck["stats"][0]["key"])
	var best_score := -1
	for s in deck["stats"]:
		var beats := beats_count(float(card["stats"][str(s["key"])]), s, deck)
		if beats > best_score:
			best_score = beats
			best_key = str(s["key"])
	return best_key


## Overall card quality: average standing across all stats. Used to decide
## which card to sacrifice when a round is already lost.
static func card_strength(card: Dictionary, deck: Dictionary) -> float:
	var total := 0.0
	for s in deck["stats"]:
		total += beats_count(float(card["stats"][str(s["key"])]), s, deck)
	return total / deck["stats"].size()


## AI play when leading a round: the (card, stat) pair with the best
## standing in the deck. Returns {"card": Dictionary, "stat": String}.
static func ai_picker_play(hand: Array, deck: Dictionary) -> Dictionary:
	var best := {"card": hand[0], "stat": str(deck["stats"][0]["key"])}
	var best_score := -1
	for card in hand:
		for s in deck["stats"]:
			var beats := beats_count(float(card["stats"][str(s["key"])]), s, deck)
			if beats > best_score:
				best_score = beats
				best = {"card": card, "stat": str(s["key"])}
	return best


## AI play when responding to a face-up lead: cheapest card that still
## wins; failing that, force the tie (a tied round scores nobody, which
## beats handing the picker a point); failing that, dump the weakest card.
static func ai_respond(hand: Array, stat: Dictionary, target_value: float, deck: Dictionary) -> Dictionary:
	var key := str(stat["key"])
	var higher := bool(stat["higher_wins"])
	var winners := []
	var tiers := []
	for c in hand:
		var v := float(c["stats"][key])
		if (v > target_value) if higher else (v < target_value):
			winners.append(c)
		elif v == target_value:
			tiers.append(c)
	if not winners.is_empty():
		var cheapest: Dictionary = winners[0]
		for c in winners:
			var v := float(c["stats"][key])
			var best := float(cheapest["stats"][key])
			if (v < best) if higher else (v > best):
				cheapest = c
		return cheapest
	var pool: Array = tiers if not tiers.is_empty() else hand
	var weakest: Dictionary = pool[0]
	for c in pool:
		if card_strength(c, deck) < card_strength(weakest, deck):
			weakest = c
	return weakest


## Seats tied for the most round wins after the last round.
static func leaders(rounds_won: Array) -> Array:
	var top: int = rounds_won.max()
	var out := []
	for seat in rounds_won.size():
		if rounds_won[seat] == top:
			out.append(seat)
	return out
