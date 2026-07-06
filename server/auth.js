"use strict";
// Sign-in for multiplayer. Two paths, both ending in a session row:
// - Google: the browser gets an ID token (JWT) from Google Identity
//   Services and POSTs it here; we verify the RS256 signature against
//   Google's published keys plus the audience/issuer/expiry claims. No
//   Google SDK needed server-side.
// - Dev ("dev:<name>" tokens): only when auth.allowDevTokens is set (local
//   config.dev.js), so HOST/JOIN can be exercised without a Google client.
// Emails stay in the users table for account identity only — the game
// always displays the player-chosen name, never the email.

const crypto = require("node:crypto");
const config = require("./config");
const db = require("./db");

// Which sign-in flow the client should offer.
function mode() {
  if (config.auth.googleClientId) return "google";
  if (config.auth.allowDevTokens) return "dev";
  return "off";
}

let certsCache = { keys: null, fetchedAt: 0 };

async function googleCerts() {
  if (!certsCache.keys || Date.now() - certsCache.fetchedAt > 60 * 60 * 1000) {
    const res = await fetch(config.auth.googleCertsUrl);
    if (!res.ok) throw new Error("cannot fetch Google certs");
    certsCache = { keys: (await res.json()).keys, fetchedAt: Date.now() };
  }
  return certsCache.keys;
}

function b64json(part) {
  return JSON.parse(Buffer.from(part, "base64url").toString());
}

async function verifyGoogleToken(credential) {
  const parts = String(credential).split(".");
  if (parts.length !== 3) throw new Error("malformed token");
  const [h, p, sig] = parts;
  const header = b64json(h);
  const payload = b64json(p);

  const jwk = (await googleCerts()).find((k) => k.kid === header.kid);
  if (!jwk) throw new Error("unknown signing key");
  const key = crypto.createPublicKey({ key: jwk, format: "jwk" });
  const ok = crypto.verify("RSA-SHA256", Buffer.from(`${h}.${p}`), key, Buffer.from(sig, "base64url"));
  if (!ok) throw new Error("bad signature");

  if (payload.aud !== config.auth.googleClientId) throw new Error("wrong audience");
  if (!["https://accounts.google.com", "accounts.google.com"].includes(payload.iss))
    throw new Error("wrong issuer");
  if (payload.exp * 1000 < Date.now()) throw new Error("token expired");
  return payload; // { sub, email, ... }
}

async function issueSession(userId) {
  const token = crypto.randomBytes(32).toString("hex");
  await db.createSession(token, userId);
  return token;
}

// Google credential -> session token.
async function loginWithGoogle(credential) {
  const payload = await verifyGoogleToken(credential);
  const userId = await db.upsertUser({ provider: "google", sub: payload.sub, email: payload.email });
  return { token: await issueSession(userId), userId };
}

// Resolves any token a client presents over the WebSocket to a user id:
// session tokens always work; "dev:<name>" works when dev auth is enabled
// (and is exchanged for a real session so the client can store that).
async function resolveWsToken(token) {
  token = String(token || "");
  if (config.auth.allowDevTokens && token.startsWith("dev:")) {
    const name = token.slice(4).trim().slice(0, 32) || "dev";
    const userId = await db.upsertUser({ provider: "dev", sub: name, email: null });
    return { userId, token: await issueSession(userId) };
  }
  const userId = await db.getSessionUser(token);
  return userId === null ? null : { userId, token };
}

module.exports = { mode, loginWithGoogle, resolveWsToken };
