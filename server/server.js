"use strict";
// Top-It multiplayer server. Three ways into a game:
// - ARENA: open 1v1 queue, no account needed (guests just don't appear on
//   the leaderboard — there's nothing stable to attribute wins to).
// - HOST/JOIN: signed-in players share a 5-char room code; the host can
//   fill empty seats (up to 4 total) with AI and starts the game.
// The actual game runs in game.js (authoritative Match). Only matches
// where EVERY seat is human are ranked; AI seats make it a casual game.
//
// HTTP on the same port: /auth/config, /auth/google (sign-in, same flow as
// i-know-flags) and /leaderboard?bracket=2|3|4&page=N.

const http = require("node:http");
const crypto = require("node:crypto");
const { WebSocketServer } = require("ws");
const config = require("./config");
const db = require("./db");
const auth = require("./auth");
const rules = require("./rules");
const { Match } = require("./game");

const PORT = process.env.PORT || config.port;
const LEADERBOARD_PER_PAGE = 20;
const AI_NAMES = ["BOT Axel", "BOT Bruno", "BOT Clio"];

const deck = rules.loadDeck(config.game.deckDir, config.game.deckId);

const rooms = new Map(); // code -> room
let arenaWaiting = null; // socket waiting for an arena opponent

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "GET, POST, OPTIONS",
  "access-control-allow-headers": "content-type",
};

function json(res, status, body) {
  res.writeHead(status, { "content-type": "application/json", ...CORS });
  res.end(JSON.stringify(body));
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, "http://x");
  const path = url.pathname;
  if (req.method === "OPTIONS") {
    res.writeHead(204, CORS);
    return res.end();
  }
  if (req.method === "GET" && path === "/auth/config") {
    return json(res, 200, { auth: auth.mode(), googleClientId: config.auth.googleClientId });
  }
  if (req.method === "POST" && path === "/auth/google") {
    let raw = "";
    req.on("data", (c) => (raw += c));
    req.on("end", async () => {
      try {
        const { credential } = JSON.parse(raw);
        const { token } = await auth.loginWithGoogle(credential);
        json(res, 200, { token });
      } catch (e) {
        json(res, 401, { error: e.message });
      }
    });
    return;
  }
  if (req.method === "GET" && path === "/leaderboard") {
    const bracket = parseInt(url.searchParams.get("bracket"), 10);
    const page = Math.max(1, parseInt(url.searchParams.get("page"), 10) || 1);
    if (![2, 3, 4].includes(bracket)) return json(res, 400, { error: "bracket must be 2, 3 or 4" });
    try {
      const rows = await db.leaderboard(bracket, LEADERBOARD_PER_PAGE, (page - 1) * LEADERBOARD_PER_PAGE);
      return json(res, 200, { bracket, page, per: LEADERBOARD_PER_PAGE, rows });
    } catch (e) {
      console.error("leaderboard failed:", e.message);
      return json(res, 500, { error: "leaderboard unavailable" });
    }
  }
  res.writeHead(200, { "content-type": "text/plain", ...CORS });
  res.end("top-it game server\n");
});
const wss = new WebSocketServer({ server });

function send(ws, msg) {
  if (ws && ws.readyState === ws.OPEN) ws.send(JSON.stringify(msg));
}

function cleanName(name) {
  return String(name || "").trim().slice(0, 16) || "Player";
}

function newRoom(code, mode) {
  return {
    code,
    mode, // 'private' | 'arena'
    seats: [], // [{ ws, name, isAI, userId, connected }] — seat 0 hosts
    match: null,
    started: false,
  };
}

function seatOf(room, ws) {
  return room.seats.findIndex((s) => s.ws === ws);
}

function isHost(room, ws) {
  return room.mode === "private" && room.seats[0] && room.seats[0].ws === ws;
}

// Everyone sees the same list; "you" and "can_start" are per-socket.
function broadcastLobby(room) {
  const players = room.seats.map((s, i) => ({ name: s.name, is_ai: s.isAI, host: i === 0 }));
  room.seats.forEach((s, i) => {
    if (s.isAI) return;
    send(s.ws, {
      t: "lobby",
      code: room.code,
      you: i,
      players,
      max_players: config.game.maxPlayers,
      can_start: i === 0 && room.seats.length >= 2,
    });
  });
}

function startMatch(room) {
  room.started = true;
  const ranked = room.seats.every((s) => !s.isAI); // PVP only on the leaderboard
  room.match = new Match({
    deck,
    seats: room.seats,
    game: config.game,
    ranked,
    send: (seat, msg) => send(room.seats[seat].ws, msg),
    broadcast: (msg) => room.seats.forEach((s) => send(s.ws, msg)),
    onFinish: ({ winner, roundsWon, finished }) => {
      // Fire-and-forget: settling the game must not wait on the database.
      Promise.resolve(db.recordMatch({
        roomCode: room.code,
        mode: room.mode,
        playerCount: room.seats.length,
        ranked,
        finished,
        players: room.seats.map((s, i) => ({
          seat: i,
          userId: s.userId,
          name: s.name,
          isAI: s.isAI,
          roundsWon: roundsWon[i],
          isWinner: i === winner,
        })),
      })).catch((e) => console.error("recordMatch failed:", e.message));
      room.seats.forEach((s) => {
        if (s.ws && s.ws.room === room) s.ws.room = null; // free for a rematch
      });
      rooms.delete(room.code);
    },
  });
  room.seats.forEach((s) => (s.connected = !s.isAI));
  room.match.start();
}

// A human leaving before the game starts. The host leaving disbands the
// room; anyone else just frees their seat.
function leaveLobby(room, ws) {
  const i = seatOf(room, ws);
  if (i === -1) return;
  ws.room = null;
  if (i === 0) {
    room.seats.forEach((s, j) => {
      if (j !== 0 && !s.isAI && s.ws) {
        s.ws.room = null;
        send(s.ws, { t: "room_closed" });
      }
    });
    rooms.delete(room.code);
  } else {
    room.seats.splice(i, 1);
    broadcastLobby(room);
  }
}

wss.on("connection", (ws) => {
  ws.isAlive = true;
  ws.room = null;
  ws.user = null; // users.id once authenticated; ARENA works without it
  ws.playerName = "Player";
  ws.on("pong", () => (ws.isAlive = true));
  send(ws, { t: "welcome", auth: auth.mode(), google_client_id: config.auth.googleClientId });

  ws.on("message", async (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw);
    } catch {
      return;
    }
    const room = ws.room;

    switch (msg.t) {
      case "auth": {
        const resolved = await auth.resolveWsToken(msg.token).catch(() => null);
        if (!resolved) return send(ws, { t: "auth_failed" });
        ws.user = resolved.userId;
        send(ws, { t: "authed", token: resolved.token });
        break;
      }

      case "host": {
        if (!ws.user) return send(ws, { t: "error", msg: "Sign in to host a game" });
        const code = String(msg.code || "").toUpperCase().trim();
        if (!/^[A-Z0-9]{5}$/.test(code)) return send(ws, { t: "error", msg: "Bad room code" });
        if (rooms.has(code)) return send(ws, { t: "error", msg: "Code already in use" });
        if (room) return send(ws, { t: "error", msg: "Already in a room" });
        ws.playerName = cleanName(msg.name);
        const r = newRoom(code, "private");
        r.seats.push({ ws, name: ws.playerName, isAI: false, userId: ws.user, connected: true });
        ws.room = r;
        rooms.set(code, r);
        send(ws, { t: "hosted", code });
        broadcastLobby(r);
        break;
      }

      case "join": {
        if (!ws.user) return send(ws, { t: "error", msg: "Sign in to join a game" });
        const code = String(msg.code || "").toUpperCase().trim();
        const r = rooms.get(code);
        if (!r || r.started) return send(ws, { t: "error", msg: "Room not found" });
        if (r.seats.length >= config.game.maxPlayers) return send(ws, { t: "error", msg: "Room is full" });
        if (room) return send(ws, { t: "error", msg: "Already in a room" });
        ws.playerName = cleanName(msg.name);
        r.seats.push({ ws, name: ws.playerName, isAI: false, userId: ws.user, connected: true });
        ws.room = r;
        broadcastLobby(r);
        break;
      }

      case "add_ai": {
        if (!room || room.started || !isHost(room, ws)) return;
        if (room.seats.length >= config.game.maxPlayers) return send(ws, { t: "error", msg: "Room is full" });
        const used = room.seats.filter((s) => s.isAI).length;
        const name = AI_NAMES[used % AI_NAMES.length];
        room.seats.push({ ws: null, name, isAI: true, userId: null, connected: false });
        broadcastLobby(room);
        break;
      }

      case "remove_ai": {
        if (!room || room.started || !isHost(room, ws)) return;
        for (let i = room.seats.length - 1; i >= 0; i--) {
          if (room.seats[i].isAI) {
            room.seats.splice(i, 1);
            break;
          }
        }
        broadcastLobby(room);
        break;
      }

      case "start": {
        if (!room || room.started || !isHost(room, ws)) return;
        if (room.seats.length < 2) return send(ws, { t: "error", msg: "Need at least 2 players" });
        startMatch(room);
        break;
      }

      case "arena": {
        // Open to guests by design: random 1v1 needs no account.
        if (room) return send(ws, { t: "error", msg: "Already in a room" });
        ws.playerName = cleanName(msg.name);
        if (arenaWaiting && arenaWaiting !== ws && arenaWaiting.readyState === ws.OPEN) {
          const opp = arenaWaiting;
          arenaWaiting = null;
          const code = "AR" + crypto.randomInt(0, 36 ** 3).toString(36).toUpperCase().padStart(3, "0");
          const r = newRoom(code, "arena");
          r.seats.push(
            { ws: opp, name: opp.playerName, isAI: false, userId: opp.user, connected: true },
            { ws, name: ws.playerName, isAI: false, userId: ws.user, connected: true }
          );
          opp.room = r;
          ws.room = r;
          rooms.set(code, r);
          startMatch(r);
        } else {
          arenaWaiting = ws;
          send(ws, { t: "queued" });
        }
        break;
      }

      case "cancel": {
        if (arenaWaiting === ws) arenaWaiting = null;
        if (room && !room.started) leaveLobby(room, ws);
        send(ws, { t: "cancelled" });
        break;
      }

      // Game scene loaded; round 1 starts when every human is ready
      // (or after the match's own fallback timer).
      case "ready": {
        if (!room || !room.match) return;
        const i = seatOf(room, ws);
        if (i >= 0) room.match.readySeat(i);
        break;
      }

      // Picker leads: a card from their hand plus the stat to fight on.
      case "play": {
        if (!room || !room.match) return;
        const i = seatOf(room, ws);
        if (i >= 0) room.match.play(i, String(msg.card || ""), String(msg.stat || ""));
        break;
      }

      // Responder answers the face-up lead with any card from their hand.
      case "respond": {
        if (!room || !room.match) return;
        const i = seatOf(room, ws);
        if (i >= 0) room.match.respond(i, String(msg.card || ""));
        break;
      }

      case "gp_pick": {
        if (!room || !room.match) return;
        const i = seatOf(room, ws);
        if (i >= 0) room.match.gpPick(i, msg.index | 0);
        break;
      }
    }
  });

  ws.on("close", () => {
    if (arenaWaiting === ws) arenaWaiting = null;
    const room = ws.room;
    if (!room) return;
    if (!room.started) return leaveLobby(room, ws);
    const i = seatOf(room, ws);
    if (i === -1) return;
    room.seats.forEach((s, j) => {
      if (j !== i && !s.isAI) send(s.ws, { t: "opp_left", seat: i });
    });
    // Their seat plays on via auto-picks; if they were the last human the
    // match fast-forwards, records, and tears the room down via onFinish.
    room.match.handleDisconnect(i);
  });
});

// Clients on flaky connections vanish without a close frame; ping every
// 30s and drop sockets that never pong back.
const heartbeat = setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.isAlive) {
      ws.terminate();
      continue;
    }
    ws.isAlive = false;
    ws.ping();
  }
}, 30_000);
wss.on("close", () => clearInterval(heartbeat));

const HOST = process.env.HOST || config.host;
db.init().then(() => {
  server.listen(PORT, HOST, () => {
    console.log(`top-it server (db: ${config.db.driver}, deck: ${deck.deck_id}, ${deck.cards.length} cards) listening on ${HOST}:${PORT}`);
  });
}).catch((e) => {
  console.error("db init failed:", e.message);
  process.exit(1);
});
