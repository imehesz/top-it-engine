# Themes

A theme is one portable folder: `themes/<id>/theme.json` plus the assets it
names. The deck JSON picks its theme with a top-level `"theme": "<id>"`;
decks can share a theme. Every entry is optional — anything missing falls
back to the plain code-built look, so a theme can start as an empty `{}`
and grow one asset at a time.

Paths are relative to the theme folder (absolute `res://` / `user://`
paths also work — `user://` themes load without rebuilding the game).

```jsonc
{
  "id": "circuit",
  "name": "Circuit",
  "images": {
    "splash": "splash.png",          // shown at launch (tap or 2.5s to skip)
    "background": "background.png",  // behind every scene, aspect-cover
    "header": "header.png",          // landing-page logo banner (replaces the
                                     // TOP-IT title text; transparent PNG
                                     // with soft edges blends best)
    "card_front": "card_front.png",  // landscape card template
    "card_back": "card_back.png"
  },
  // Per-button art with the label baked in. Roles map 1:1 to files, so
  // reskinning one button = replacing one file. A missing role keeps
  // that button as plain text.
  "buttons": {
    "play": "buttons/play.png",
    "leaderboard": "...", "settings": "...", "about": "...",
    "back": "...", "start_game": "...", "sign_in": "...",
    "vs_computer": "...", "arena": "...", "host": "...", "join": "...",
    "add_ai": "...", "remove_ai": "...", "leave": "...",
    "play_card": "...", "back_to_menu": "...",
    "bracket_2": "...", "bracket_3": "...", "bracket_4": "...",
    "prev": "...", "next": "..."
  },
  "colors": {                 // any Color.from_string form, e.g. "#rrggbb"
    "win": "#8cff8c",         // round-result tint on winning cards
    "lose": "#ff8c8c",
    "tie": "#ffe680",
    "pick_dot": "#73ffff",    // orbit dot on my armed stat
    "beat_dot": "#ffa633"     // orbit dot on the stat to beat
  },
  "audio": {                  // .ogg / .mp3 / .wav
    "music": "audio/music.ogg",          // looped from the splash onward
    "sfx": {
      "tap": "audio/tap.mp3",            // any button / card / stat tap
      "play_card": "audio/play_card.mp3",// committing a card (and GP pick)
      "win": "audio/win.mp3",            // round result, from my seat's view
      "lose": "audio/lose.mp3",
      "tie": "audio/tie.mp3",
      "game_over": "audio/game_over.mp3"
    }
  }
}
```

The card front's geometry (photo window, name plate, four stat panels) is a
FIXED contract defined in `scenes/game.gd` (`PHOTO_RECT` / `NAME_RECT` /
`STAT_RECTS`) — new themes draw new artwork into that same layout.
