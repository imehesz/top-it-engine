"use strict";
// Pure Top-It rules: deck loading/validation, dealing, round resolution and
// the AI stat pick. No sockets, no timers, no database — game.js drives
// these, and the test harness exercises them directly. The Godot client
// mirrors resolve_round/ai_pick_stat in scripts/top_rules.gd for the
// offline bot mode; if a rule changes here, change it there too.

const fs = require("node:fs");
const path = require("node:path");

// Deck v2 schema: stat definitions live on the deck (key/label/higher_wins),
// cards carry only { statKey: number } values.
function loadDeck(deckDir, deckId) {
  const file = path.join(deckDir, `${deckId}.json`);
  const deck = JSON.parse(fs.readFileSync(file, "utf8"));
  if (!Array.isArray(deck.stats) || deck.stats.length === 0) throw new Error(`${deckId}: no stats`);
  if (!Array.isArray(deck.cards) || deck.cards.length < 8) throw new Error(`${deckId}: not enough cards`);
  const ids = new Set();
  for (const s of deck.stats) {
    if (!s.key || !s.label || typeof s.higher_wins !== "boolean")
      throw new Error(`${deckId}: bad stat definition ${JSON.stringify(s)}`);
  }
  for (const c of deck.cards) {
    if (!c.id || ids.has(c.id)) throw new Error(`${deckId}: missing/duplicate card id ${c.id}`);
    ids.add(c.id);
    for (const s of deck.stats) {
      if (typeof (c.stats || {})[s.key] !== "number")
        throw new Error(`${deckId}: card ${c.id} missing stat ${s.key}`);
    }
  }
  return deck;
}

function shuffled(arr) {
  const a = arr.slice();
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// Everyone draws from ONE shuffled copy of the deck, so two players can
// never hold the same card. Returns numPlayers hands of handSize cards.
function dealHands(deck, numPlayers, handSize) {
  const cards = shuffled(deck.cards);
  if (numPlayers * handSize > cards.length)
    throw new Error(`deck too small for ${numPlayers} x ${handSize}`);
  const hands = [];
  for (let p = 0; p < numPlayers; p++) hands.push(cards.slice(p * handSize, (p + 1) * handSize));
  return hands;
}

// cards: the cards in play this round, indexed by seat order given.
// Returns the winning index, or -1 when two or more players share the best
// value (a tied round scores nothing for anyone — house rule).
function resolveRound(cards, statKey, higherWins) {
  let best = -1;
  let bestValue = null;
  let tied = false;
  cards.forEach((card, i) => {
    const v = card.stats[statKey];
    if (best === -1 || (higherWins ? v > bestValue : v < bestValue)) {
      best = i;
      bestValue = v;
      tied = false;
    } else if (v === bestValue) {
      tied = true;
    }
  });
  return tied ? -1 : best;
}

// AI/timeout pick: raw values aren't comparable across stats (181 mph vs
// 4998 cc), so "highest value" means highest standing within the deck —
// the stat where this card beats the largest share of all deck cards.
function aiPickStat(card, deck) {
  let bestKey = deck.stats[0].key;
  let bestScore = -1;
  for (const s of deck.stats) {
    const mine = card.stats[s.key];
    let beats = 0;
    for (const other of deck.cards) {
      const theirs = other.stats[s.key];
      if (s.higher_wins ? mine > theirs : mine < theirs) beats++;
    }
    if (beats > bestScore) {
      bestScore = beats;
      bestKey = s.key;
    }
  }
  return bestKey;
}

// After 7 rounds: seats tied for the most round wins. One leader means an
// outright winner; two or more triggers the golden-point face-off.
function leaders(roundsWon) {
  const top = Math.max(...roundsWon);
  return roundsWon.reduce((acc, w, seat) => (w === top ? [...acc, seat] : acc), []);
}

module.exports = { loadDeck, shuffled, dealHands, resolveRound, aiPickStat, leaders };
