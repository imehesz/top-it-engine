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


## AI/timeout pick: raw values aren't comparable across stats, so "highest
## value" means the stat where this card beats the largest share of the
## whole deck.
static func ai_pick_stat(card: Dictionary, deck: Dictionary) -> String:
	var best_key := str(deck["stats"][0]["key"])
	var best_score := -1
	for s in deck["stats"]:
		var key := str(s["key"])
		var higher := bool(s["higher_wins"])
		var mine := float(card["stats"][key])
		var beats := 0
		for other in deck["cards"]:
			var theirs := float(other["stats"][key])
			if (mine > theirs) if higher else (mine < theirs):
				beats += 1
		if beats > best_score:
			best_score = beats
			best_key = key
	return best_key


## Seats tied for the most round wins after the last round.
static func leaders(rounds_won: Array) -> Array:
	var top: int = rounds_won.max()
	var out := []
	for seat in rounds_won.size():
		if rounds_won[seat] == top:
			out.append(seat)
	return out
