"use strict";
// Base configuration — safe for source control, so NO credentials in this
// file, ever. Environment-specific settings (DB passwords etc.) live in
// config.dev.js / config.qa.js / config.prod.js, which are gitignored;
// whichever matches NODE_ENV is merged over these defaults
// (NODE_ENV=production -> prod, NODE_ENV=qa -> qa, anything else -> dev).
// Missing override files are fine: the defaults below run SQLite out of
// the box. Same layout as i-know-flags-godot/server.

const base = {
  port: 8766, // 8765 is the i-know-flags server on the same box
  // Loopback-only by default: in production nothing on the internet can
  // reach node directly — Apache on the same box is the only way in.
  // config.dev.js opens this up so LAN devices can join local playtests.
  host: "127.0.0.1",
  auth: {
    // Google OAuth CLIENT ID (not a secret — it ships to browsers). While
    // null, dev sign-in tokens are the only way to authenticate.
    googleClientId: null,
    // Accept "dev:<name>" tokens as a login. NEVER enable in production;
    // config.prod.js must leave this false.
    allowDevTokens: false,
    googleCertsUrl: "https://www.googleapis.com/oauth2/v3/certs",
  },
  db: {
    driver: "sqlite", // "sqlite" | "mysql" (prod; MySQL 5.5-compatible SQL only)
    // sqlite:
    dataDir: `${__dirname}/data`,
    // mysql (set these in config.prod.js):
    host: null,
    port: 3306,
    user: null,
    password: null,
    database: null,
  },
  game: {
    // Decks are shared with the Godot client: the canonical JSON lives in
    // ../decks (inside the Godot project, bundled into exports). Deploy
    // scripts must ship that folder next to server/, or override deckDir.
    deckDir: `${__dirname}/../decks`,
    deckId: "modern-classics-1990-2010", // deck every match uses, for now
    handSize: 7,
    maxPlayers: 4,
    pickSeconds: 10,    // stat pick budget -> ~90s for a 7-round 1v1
    goldenPickSeconds: 10,
    revealMs: 3000,     // how long clients get to look at a round result
    aiDelayMs: 1200,    // AI "thinking" pause so rounds stay readable
  },
};

const env = { production: "prod", qa: "qa" }[process.env.NODE_ENV] || "dev";
let overrides = {};
try {
  overrides = require(`./config.${env}.js`);
} catch (e) {
  if (e.code !== "MODULE_NOT_FOUND") throw e;
}

module.exports = {
  ...base,
  ...overrides,
  auth: { ...base.auth, ...(overrides.auth || {}) },
  db: { ...base.db, ...(overrides.db || {}) },
  game: { ...base.game, ...(overrides.game || {}) },
};
