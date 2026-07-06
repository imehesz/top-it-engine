# Top-It Game Server

Authoritative multiplayer server for Top-It. Unlike the i-know-flags relay,
this server owns the whole simulation: it deals from ONE shared deck (no two
players ever hold the same card), runs the pick timers, resolves rounds and
the golden-point face-off, and records finished matches. Godot clients are
pure renderers of its messages.

## Layout

| file | role |
| --- | --- |
| `server.js` | HTTP + WebSocket entry: lobbies, arena queue, leaderboard API |
| `game.js` | `Match` — the authoritative game state machine |
| `rules.js` | pure rules (deal, resolve, AI pick) — mirrored in the client's `top_rules.gd` |
| `db.js` | SQLite (dev) / MySQL (prod, **5.5-compatible SQL only**) |
| `auth.js` | Google sign-in + dev tokens (same flow as i-know-flags) |
| `config.js` | committed defaults; `config.dev/qa/prod.js` are gitignored overrides |

Decks are NOT stored here: the canonical JSON lives in `../decks/` (inside
the Godot project so it ships with the client). The server reads the same
files via `config.game.deckDir`. **Deploy scripts must ship `decks/` next to
`server/`, or override `deckDir` in `config.prod.js`.**

## Running locally

```sh
npm install
node server.js        # SQLite in ./data, dev tokens on, port 8766
npm test              # rules + 150 simulated matches + disconnect handling
```

`config.dev.js` (gitignored) enables `dev:<name>` sign-in tokens and listens
on 0.0.0.0 for LAN playtests. NODE_ENV=qa / NODE_ENV=production select
`config.qa.js` / `config.prod.js` (MySQL credentials go there).

## Game rules encoded here (agreed 2026-07-05; card-choice variant same day)

- 2–4 players, 7 cards each from one shuffled 50-card deck; hands are
  free choice. 7 rounds total, every round has two phases:
  1. **PICK** — the picker leads ANY card from their hand face up and
     names the stat (round 1: random seat; afterwards the last winner).
  2. **RESPOND** — everyone else sees the lead card (all stats visible)
     and simultaneously, blind to each other, answers with any card from
     their own hand. Sure loss? Dump your weakest and save the good ones.
- Tied best value = tied round: nobody scores, all played cards discard,
  same picker leads again.
- Most rounds won takes the game. Shared lead → golden point: each tied
  seat gets 3 face-down cards from a fresh shuffle of the FULL deck,
  blind-picks one, a random stat decides; repeats until broken.
- Timeouts (10s per phase) and AI seats: the picker plays its
  statistically strongest (card, stat); responders play the cheapest
  winner, else force a tie (denies the picker a point), else dump the
  weakest card. Golden-point timeouts pick blind at random. A responder
  holding a single card is auto-played immediately (no choice left).
- A disconnected player's seat plays on automatically (a rage quit is
  still a recorded loss). When the last human leaves, the match
  fast-forwards and is recorded with `finished = 0`.
- Ranked (`ranked = 1`) only when EVERY seat is human. AI seats or the
  offline bot mode never touch the leaderboard.

## Protocol (JSON over WebSocket, `t` = type)

Client → server:

| msg | payload | notes |
| --- | --- | --- |
| `auth` | `token` | session token or `dev:<name>` (dev only) |
| `arena` | `name` | 1v1 random queue, guests welcome |
| `host` | `code, name` | 5-char code, requires auth |
| `join` | `code, name` | requires auth |
| `add_ai` / `remove_ai` | — | host only, lobby only, max 4 seats |
| `start` | — | host only, ≥2 seats |
| `cancel` | — | leave queue / lobby |
| `ready` | — | game scene loaded; round 1 gates on all humans ready (3s fallback) |
| `play` | `card, stat` | picker leads: card id from hand + stat key |
| `respond` | `card` | responder answers the face-up lead with a card id |
| `gp_pick` | `index` | 0–2, golden-point contenders only |

Server → client:

| msg | payload |
| --- | --- |
| `welcome` | `auth` mode, `google_client_id` |
| `authed` / `auth_failed` | `token` |
| `queued`, `hosted`, `cancelled`, `room_closed`, `error` | … |
| `lobby` | `code, you, players[{name,is_ai,host}], max_players, can_start` |
| `game_start` | `you, players, stats, hand[7], rounds, pick_seconds, ranked` |
| `round_start` | `round, picker, scores, ends_in` |
| `picker_played` | `seat, card, stat, ends_in` — the face-up lead; respond phase starts |
| `responded` | `seat` — that seat's answer is locked in (card stays hidden) |
| `round_result` | `round, stat, cards[{seat,card}], winner (-1=tie), scores, next_picker` |
| `gp_start` | `contenders, scores, pick_seconds` |
| `gp_picked` | `seat` |
| `gp_result` | `stat, cards[{seat,card}], winner (seat or -1)` |
| `game_over` | `winner, scores, ranked` |
| `opp_left` | `seat` |

HTTP (same port): `GET /auth/config`, `POST /auth/google`,
`GET /leaderboard?bracket=2|3|4&page=N` → `{rows:[{rank,name,wins}]}` —
ranked wins per bracket; guests never appear (no account to pin wins to).

## Production notes

- Suggested Apache proxy paths on the games hub: `/top-it/ws` → WebSocket,
  `/top-it/api/` → HTTP, node on 127.0.0.1:8766 (the client's fallback
  URLs in `net.gd` assume these).
- MySQL 5.5.62: schema already complies (TIMESTAMP defaults, utf8mb4 with
  short keys). Don't add JSON columns, CTEs or generated columns.
