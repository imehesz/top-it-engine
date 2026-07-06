"use strict";
// Mechanics test harness: exercises rules.js directly and runs full
// Match simulations (game.js) with no sockets and near-zero timers.
// `npm test` — exits non-zero on the first failure.

const assert = require("node:assert");
const rules = require("../rules");
const { Match } = require("../game");
const config = require("../config");

const deck = rules.loadDeck(config.game.deckDir, config.game.deckId);

// ---- rules.js ---------------------------------------------------------------

function card(values) {
  return { id: "x", name: "x", stats: values };
}

// higher_wins
assert.equal(rules.resolveRound(
  [card({ hp: 100 }), card({ hp: 200 }), card({ hp: 150 })], "hp", true), 1);
// lower_wins
assert.equal(rules.resolveRound(
  [card({ sec: 4.5 }), card({ sec: 3.2 }), card({ sec: 9 })], "sec", false), 1);
// tie on the best value -> -1 (nobody scores), even with a clear loser
assert.equal(rules.resolveRound(
  [card({ hp: 200 }), card({ hp: 200 }), card({ hp: 50 })], "hp", true), -1);
// a tie NOT on the best value is still a win
assert.equal(rules.resolveRound(
  [card({ hp: 100 }), card({ hp: 100 }), card({ hp: 300 })], "hp", true), 2);

assert.deepEqual(rules.leaders([3, 1, 3, 0]), [0, 2]);
assert.deepEqual(rules.leaders([4, 1, 2]), [0]);

// dealing: exclusive cards, right sizes, for every player count
for (const n of [2, 3, 4]) {
  const hands = rules.dealHands(deck, n, 7);
  assert.equal(hands.length, n);
  const ids = hands.flat().map((c) => c.id);
  assert.equal(new Set(ids).size, n * 7, `duplicate cards dealt in ${n}p game`);
}

// AI pick returns a real stat key and prefers the obviously strongest stat
const statKeys = deck.stats.map((s) => s.key);
for (const c of deck.cards) assert.ok(statKeys.includes(rules.aiPickStat(c, deck)));
{
  // Fastest 0-60 in the deck (lower wins): its percentile there is 100%,
  // so the AI must choose it.
  const fastest = deck.cards.reduce((a, b) => (a.stats.zero_to_sixty < b.stats.zero_to_sixty ? a : b));
  assert.equal(rules.aiPickStat(fastest, deck), "zero_to_sixty");
}
console.log("rules.js: ok");

// ---- game.js full-match simulations -----------------------------------------

const FAST = { ...config.game, pickSeconds: 0.001, goldenPickSeconds: 0.001, revealMs: 1, aiDelayMs: 1 };

function playMatch(numPlayers) {
  return new Promise((resolve, reject) => {
    const seats = [];
    for (let i = 0; i < numPlayers; i++) {
      seats.push({ name: `AI ${i}`, isAI: true, userId: null, connected: false });
    }
    const log = [];
    const m = new Match({
      deck,
      seats,
      game: FAST,
      ranked: false,
      send: (_seat, msg) => log.push(msg),
      broadcast: (msg) => log.push(msg),
      onFinish: (result) => resolve({ result, log, match: m }),
    });
    setTimeout(() => reject(new Error(`${numPlayers}p match never finished`)), 10_000);
    m.start();
  });
}

function checkMatch(numPlayers, { result, log }) {
  const over = log.filter((m) => m.t === "game_over");
  assert.equal(over.length, 1, "exactly one game_over");
  assert.ok(result.winner >= 0 && result.winner < numPlayers, "valid winner seat");
  assert.ok(result.finished, "AI-only match counts as finished");

  const results = log.filter((m) => m.t === "round_result");
  assert.equal(results.length, 7, "exactly 7 rounds");
  for (const r of results) {
    assert.equal(r.cards.length, numPlayers, "every seat plays a card each round");
    assert.ok(statKeys.includes(r.stat), "picked stat exists");
    // Re-resolve independently: the announced winner must match the rules.
    const def = deck.stats.find((s) => s.key === r.stat);
    const expect = rules.resolveRound(r.cards.map((c) => c.card), r.stat, def.higher_wins);
    assert.equal(r.winner, expect, "round winner matches rules.resolveRound");
  }

  // Scores must equal the non-tied rounds.
  const wonRounds = results.filter((r) => r.winner >= 0).length;
  assert.equal(result.roundsWon.reduce((a, b) => a + b, 0), wonRounds, "scores add up");

  // No duplicate cards anywhere in the 7 main rounds.
  const played = results.flatMap((r) => r.cards.map((c) => c.card.id));
  assert.equal(new Set(played).size, numPlayers * 7, "shared deck: no duplicate cards");

  // If the lead was shared, a golden-point face-off must have decided it.
  const lead = rules.leaders(result.roundsWon);
  const gpResults = log.filter((m) => m.t === "gp_result");
  if (lead.length > 1) {
    assert.ok(gpResults.length >= 1, "tied game went to golden point");
    assert.ok(lead.includes(result.winner), "gp winner was one of the leaders");
    const last = gpResults[gpResults.length - 1];
    assert.equal(last.winner, result.winner, "last gp round crowned the winner");
    for (const g of gpResults.slice(0, -1)) assert.equal(g.winner, -1, "only the last gp round has a winner");
  } else {
    assert.equal(gpResults.length, 0, "outright winner skips golden point");
    assert.equal(result.winner, lead[0], "winner is the round leader");
  }
  return { golden: gpResults.length > 0, tiedRounds: results.length - wonRounds };
}

async function main() {
  let golden = 0;
  let tiedRounds = 0;
  const runs = 150;
  for (let i = 0; i < runs; i++) {
    const n = [2, 3, 4][i % 3];
    const outcome = checkMatch(n, await playMatch(n));
    if (outcome.golden) golden++;
    tiedRounds += outcome.tiedRounds;
  }
  console.log(`game.js: ${runs} simulated matches ok (${golden} needed the golden point, ${tiedRounds} tied rounds total)`);

  // Disconnect fast-forward: a human vanishing mid-game must still yield
  // exactly one game_over, recorded as unfinished.
  const seats = [
    { name: "Human", isAI: false, userId: 1, connected: true },
    { name: "AI", isAI: true, userId: null, connected: false },
  ];
  const log = [];
  const finish = new Promise((resolve) => {
    const m = new Match({
      deck,
      seats,
      game: { ...FAST, pickSeconds: 60, revealMs: 60_000 }, // human timers that would stall forever
      ranked: false,
      send: (_s, msg) => log.push(msg),
      broadcast: (msg) => log.push(msg),
      onFinish: resolve,
    });
    m.start();
    m.readySeat(0);
    setTimeout(() => m.handleDisconnect(0), 30); // walk away in round 1
  });
  const result = await finish;
  assert.equal(log.filter((m) => m.t === "game_over").length, 1, "fast-forward reaches game_over");
  assert.ok(!result.finished, "abandoned match recorded as unfinished");
  assert.equal(log.filter((m) => m.t === "round_result").length, 7, "fast-forward still plays all 7 rounds");
  console.log("game.js: disconnect fast-forward ok");
}

main().then(() => {
  console.log("ALL TESTS PASSED");
  process.exit(0);
}).catch((e) => {
  console.error("FAILED:", e.message);
  process.exit(1);
});
