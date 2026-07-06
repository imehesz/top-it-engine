"use strict";
// All database access lives in this file. Two drivers, same async API:
// - "sqlite" (dev): built-in node:sqlite, zero setup, file in db.dataDir.
// - "mysql" (prod): mysql2/promise pool, credentials from config.prod.js
//   (never source control). Same pattern as i-know-flags-godot/server.
// The exported functions are the whole contract — server.js and auth.js
// don't know which driver is underneath.

const path = require("node:path");
const fs = require("node:fs");
const config = require("./config");

const DRIVER = config.db.driver;
let sqlite; // DatabaseSync
let pool;   // mysql2 pool

// SQLite keeps TEXT timestamps + AUTOINCREMENT; MySQL uses AUTO_INCREMENT
// and needs explicit lengths/engine. Kept side by side so the dialects
// can't drift apart unnoticed.
// NB: the MySQL DDL must run on the prod box's MySQL 5.5.62 — TIMESTAMP
// (not DATETIME) for CURRENT_TIMESTAMP defaults, single-column ints, and
// every index kept under 5.5's 767-byte InnoDB prefix limit.
const SCHEMA = {
  sqlite: [
    `CREATE TABLE IF NOT EXISTS users (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      provider     TEXT NOT NULL,           -- 'google' | 'dev'
      provider_sub TEXT NOT NULL,
      email        TEXT,                    -- account identity only, never shown in game
      created_at   TEXT NOT NULL DEFAULT (datetime('now')),
      UNIQUE (provider, provider_sub)
    )`,
    `CREATE TABLE IF NOT EXISTS sessions (
      token      TEXT PRIMARY KEY,
      user_id    INTEGER NOT NULL,
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )`,
    `CREATE TABLE IF NOT EXISTS matches (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      room_code    TEXT NOT NULL,
      mode         TEXT NOT NULL,             -- 'arena' | 'private'
      player_count INTEGER NOT NULL,          -- 2 | 3 | 4 (leaderboard bracket)
      ranked       INTEGER NOT NULL DEFAULT 0,-- 1 only when every seat was human
      finished     INTEGER NOT NULL DEFAULT 1,-- 0 when all humans disconnected
      created_at   TEXT NOT NULL DEFAULT (datetime('now'))
    )`,
    `CREATE TABLE IF NOT EXISTS match_players (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      match_id   INTEGER NOT NULL,
      seat       INTEGER NOT NULL,
      user_id    INTEGER,                   -- users.id, NULL for guests/AI
      name       TEXT NOT NULL DEFAULT '',
      is_ai      INTEGER NOT NULL DEFAULT 0,
      rounds_won INTEGER NOT NULL DEFAULT 0,
      is_winner  INTEGER NOT NULL DEFAULT 0
    )`,
  ],
  mysql: [
    `CREATE TABLE IF NOT EXISTS users (
      id           INT NOT NULL AUTO_INCREMENT,
      provider     VARCHAR(16)  NOT NULL,
      provider_sub VARCHAR(160) NOT NULL,
      email        VARCHAR(255) NULL,
      created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY (id),
      UNIQUE KEY uq_provider_sub (provider, provider_sub)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`,
    `CREATE TABLE IF NOT EXISTS sessions (
      token      CHAR(64) NOT NULL,
      user_id    INT NOT NULL,
      created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY (token)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`,
    `CREATE TABLE IF NOT EXISTS matches (
      id           INT NOT NULL AUTO_INCREMENT,
      room_code    VARCHAR(8)  NOT NULL,
      mode         VARCHAR(10) NOT NULL,
      player_count TINYINT NOT NULL,
      ranked       TINYINT(1) NOT NULL DEFAULT 0,
      finished     TINYINT(1) NOT NULL DEFAULT 1,
      created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY (id)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`,
    `CREATE TABLE IF NOT EXISTS match_players (
      id         INT NOT NULL AUTO_INCREMENT,
      match_id   INT NOT NULL,
      seat       TINYINT NOT NULL,
      user_id    INT NULL,
      name       VARCHAR(32) NOT NULL DEFAULT '',
      is_ai      TINYINT(1) NOT NULL DEFAULT 0,
      rounds_won TINYINT NOT NULL DEFAULT 0,
      is_winner  TINYINT(1) NOT NULL DEFAULT 0,
      PRIMARY KEY (id),
      KEY ix_match (match_id),
      KEY ix_user (user_id)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`,
  ],
};

async function init() {
  if (DRIVER === "sqlite") {
    const { DatabaseSync } = require("node:sqlite");
    fs.mkdirSync(config.db.dataDir, { recursive: true });
    sqlite = new DatabaseSync(path.join(config.db.dataDir, "topit.db"));
    for (const ddl of SCHEMA.sqlite) sqlite.exec(ddl);
  } else if (DRIVER === "mysql") {
    const mysql = require("mysql2/promise");
    pool = mysql.createPool({
      host: config.db.host,
      port: config.db.port,
      user: config.db.user,
      password: config.db.password,
      database: config.db.database,
      waitForConnections: true,
      connectionLimit: 10,
    });
    for (const ddl of SCHEMA.mysql) await pool.query(ddl);
  } else {
    throw new Error(`unknown db driver "${DRIVER}"`);
  }
}

// Tiny helpers so every query reads the same regardless of driver.
async function run(sql, params = []) {
  if (DRIVER === "sqlite") return sqlite.prepare(sql).run(...params);
  await pool.query(sql, params);
}

async function insert(sql, params = []) {
  if (DRIVER === "sqlite") return Number(sqlite.prepare(sql).run(...params).lastInsertRowid);
  const [res] = await pool.query(sql, params);
  return res.insertId;
}

async function get(sql, params = []) {
  if (DRIVER === "sqlite") return sqlite.prepare(sql).get(...params);
  const [rows] = await pool.query(sql, params);
  return rows[0];
}

async function all(sql, params = []) {
  if (DRIVER === "sqlite") return sqlite.prepare(sql).all(...params);
  const [rows] = await pool.query(sql, params);
  return rows;
}

// players: [{ seat, userId, name, isAI, roundsWon, isWinner }]
async function recordMatch({ roomCode, mode, playerCount, ranked, finished, players }) {
  const matchId = await insert(
    `INSERT INTO matches (room_code, mode, player_count, ranked, finished)
     VALUES (?, ?, ?, ?, ?)`,
    [roomCode, mode, playerCount, ranked ? 1 : 0, finished ? 1 : 0]
  );
  for (const p of players) {
    await run(
      `INSERT INTO match_players (match_id, seat, user_id, name, is_ai, rounds_won, is_winner)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [matchId, p.seat, p.userId ?? null, p.name || "", p.isAI ? 1 : 0, p.roundsWon | 0, p.isWinner ? 1 : 0]
    );
  }
  return matchId;
}

// Ranked wins per signed-in user in one bracket (2/3/4-player games).
// Guests (user_id NULL) play ranked arena games but can't appear here —
// there's no stable identity to attribute the wins to.
async function leaderboard(bracket, limit, offset) {
  const rows = await all(
    `SELECT p.user_id AS user_id, COUNT(*) AS wins
     FROM match_players p
     JOIN matches m ON m.id = p.match_id
     WHERE m.ranked = 1 AND m.finished = 1 AND m.player_count = ?
       AND p.is_winner = 1 AND p.user_id IS NOT NULL
     GROUP BY p.user_id
     ORDER BY wins DESC, user_id ASC
     LIMIT ? OFFSET ?`,
    [bracket, limit, offset]
  );
  // Display name = whatever they called themselves in their latest match.
  // One extra query per row is fine at leaderboard-page scale.
  for (const r of rows) {
    const n = await get(
      "SELECT name FROM match_players WHERE user_id = ? ORDER BY id DESC LIMIT 1",
      [r.user_id]
    );
    r.name = n ? n.name : "Player";
  }
  return rows.map((r, i) => ({ rank: offset + i + 1, name: r.name, wins: Number(r.wins) }));
}

// Returns the user's id, creating the row on first sign-in. The upsert
// syntax is the one true dialect difference in this file.
async function upsertUser({ provider, sub, email }) {
  if (DRIVER === "sqlite") {
    await run(
      `INSERT INTO users (provider, provider_sub, email) VALUES (?, ?, ?)
       ON CONFLICT (provider, provider_sub) DO UPDATE SET email = excluded.email`,
      [provider, sub, email ?? null]
    );
  } else {
    await run(
      `INSERT INTO users (provider, provider_sub, email) VALUES (?, ?, ?)
       ON DUPLICATE KEY UPDATE email = VALUES(email)`,
      [provider, sub, email ?? null]
    );
  }
  const row = await get("SELECT id FROM users WHERE provider = ? AND provider_sub = ?", [provider, sub]);
  return row.id;
}

async function createSession(token, userId) {
  await run("INSERT INTO sessions (token, user_id) VALUES (?, ?)", [token, userId]);
}

async function getSessionUser(token) {
  const row = await get("SELECT user_id FROM sessions WHERE token = ?", [token]);
  return row ? row.user_id : null;
}

module.exports = { init, recordMatch, leaderboard, upsertUser, createSession, getSessionUser };
