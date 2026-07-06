extends Control
## Static rules + version page.

const RULES := """[b]HOW TO PLAY[/b]

Every player gets 7 cards dealt from one shared deck — no two players ever hold the same card.

Each round, one player leads: they play ANY card from their hand face up and name the stat to fight on (round 1: random player; after that: whoever won the last round). On some stats higher wins, on others lower wins; the card shows which.

Everyone else sees the lead card and answers with any card from their own hand. Beat it, force a tie, or — if the round is already lost — dump your weakest card and save the good ones.

Best value takes the round. If the best value is shared, the round is a wash: nobody scores, all played cards are discarded, and the same player leads again.

After 7 rounds, most rounds won takes the game.

[b]THE GOLDEN POINT[/b]

Tied for the lead after round 7? The tied players face off: each gets 3 face-down cards drawn from the full deck and blind-picks one. A random stat decides. Still tied? It repeats until someone wins.

[b]MODES[/b]

VS COMPUTER — casual practice against the bot, just for fun.
ARENA — random 1v1 opponents, no account needed.
HOST / JOIN — private games for 2-4 players with a share code. The host can fill empty seats with AI.

Only games where every seat is human count on the leaderboard."""

const VERSION := "0.1.0"


func _ready() -> void:
	var col := UI.scene_column(self, 440.0)
	UI.h1(col, "ABOUT")
	UI.spacer(col)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.text = RULES
	text.fit_content = true
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", 17)
	scroll.add_child(text)

	UI.spacer(col)
	var ver := UI.label(col, "Top-It v%s — a data-driven card battle engine" % VERSION, 13)
	ver.modulate = Color(1, 1, 1, 0.5)
	UI.spacer(col)
	UI.button(col, "BACK", func() -> void: UI.change_scene(self, "res://scenes/landing.tscn"), 24, "back")
