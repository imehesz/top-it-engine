"use strict";
// One Match = one authoritative game of Top-It. Unlike the i-know-flags
// relay, this server owns the whole simulation: it deals the shared deck
// (so no two players ever hold the same card), runs the phase timers,
// resolves rounds and the golden-point face-off, and only then tells the
// clients what happened. Clients are pure renderers of these messages.
//
// Agreed rules (2026-07-05, card-choice variant 2026-07-05 pm):
// - 7 cards each from ONE shuffled deck; 7 rounds; hands are free choice.
// - Each round has two phases:
//   1. PICK: the picker plays any card from their hand face up and names
//      the stat (random seat round 1; afterwards the last winner; a tied
//      round keeps the same picker).
//   2. RESPOND: everyone else sees that card and simultaneously (blind to
//      each other) plays any card from their own hand — so a sure loss
//      can be paid with your weakest card.
// - Tied best value = tied round: nobody scores, all played cards discard.
// - Most rounds won takes the game. Shared lead → golden point: 3
//   face-down cards each from a fresh shuffle of the FULL deck, blind
//   pick, random stat; repeats until broken.
// - AI seats and timed-out humans: picker plays their statistically
//   strongest (card, stat); responders play the cheapest winner, else
//   force a tie, else dump their weakest card. Golden-point timeouts pick
//   blind at random, which is what the choice is anyway.

const rules = require("./rules");

const NO_PICK = -1; // sentinel for "not picked yet" in the golden point

class Match {
  // seats: [{ name, isAI, userId, connected }] — connected maintained here.
  // send(seat, msg) / broadcast(msg) are socket-safe no-ops for AI seats.
  // onFinish({ winner, roundsWon, finished }) fires exactly once.
  constructor({ deck, seats, game, ranked, send, broadcast, onFinish }) {
    this.deck = deck;
    this.seats = seats;
    this.cfg = game;
    this.ranked = ranked;
    this.send = send;
    this.broadcast = broadcast;
    this.onFinish = onFinish;

    this.hands = []; // remaining cards per seat; played cards are removed
    this.round = 1;
    this.picker = 0;
    this.roundsWon = seats.map(() => 0);
    this.phase = "waiting"; // waiting | pick | respond | reveal | gp_pick | gp_reveal | over
    this.ready = seats.map((s) => s.isAI); // humans flip via readySeat()
    this.started = false;
    this.aborted = false;
    this.instant = false; // fast-forward mode once every human is gone

    this.playedCard = null; // picker's card this round
    this.playedStat = null;
    this.responses = {}; // seat -> card this round

    this.contenders = [];
    this.gpCards = {}; // seat -> [3 cards]
    this.gpPicks = {}; // seat -> index | NO_PICK

    this._t = null;
    this._timerFn = null;
  }

  start() {
    this.hands = rules.dealHands(this.deck, this.seats.length, this.cfg.handSize);
    this.picker = Math.floor(Math.random() * this.seats.length);
    this.seats.forEach((s, i) => {
      this.send(i, {
        t: "game_start",
        you: i,
        players: this.seats.map((p) => ({ name: p.name, is_ai: p.isAI })),
        stats: this.deck.stats,
        hand: this.hands[i],
        rounds: this.cfg.handSize,
        pick_seconds: this.cfg.pickSeconds,
        ranked: this.ranked,
      });
    });
    // Round 1 waits for the clients to load their game scene ("ready"),
    // with a fallback so one stuck client can't hold the table hostage.
    this._setTimer(() => this._startRound(), 3000);
    this._maybeStartRound(); // no humans to wait for? go now
  }

  readySeat(seat) {
    if (this.started || this.phase !== "waiting") return;
    this.ready[seat] = true;
    this._maybeStartRound();
  }

  _maybeStartRound() {
    if (this.ready.every((r, i) => r || !this.seats[i].connected)) {
      this._setTimer(() => this._startRound(), 0);
    }
  }

  // --- phase 1: the picker leads a card + stat -----------------------------

  _startRound() {
    // Round 1 enters from "waiting", later rounds from their reveal pause.
    if (this.phase !== "waiting" && this.phase !== "reveal") return;
    this.started = true;
    this.phase = "pick";
    this.playedCard = null;
    this.playedStat = null;
    this.responses = {};
    this.broadcast({
      t: "round_start",
      round: this.round,
      picker: this.picker,
      scores: this.roundsWon,
      ends_in: this.cfg.pickSeconds,
    });
    const p = this.seats[this.picker];
    if (p.isAI || !p.connected) {
      this._setTimer(() => this._autoPlay(), this.cfg.aiDelayMs);
    } else {
      this._setTimer(() => this._autoPlay(), this.cfg.pickSeconds * 1000);
    }
  }

  _autoPlay() {
    const { card, stat } = rules.aiPickerPlay(this.hands[this.picker], this.deck);
    this._play(card, stat);
  }

  // Human lead over the wire; validated, then same path as the AI.
  play(seat, cardId, statKey) {
    if (this.phase !== "pick" || seat !== this.picker) return;
    if (!this.deck.stats.some((s) => s.key === statKey)) return;
    const card = this.hands[seat].find((c) => c.id === cardId);
    if (!card) return;
    this._play(card, statKey);
  }

  // --- phase 2: everyone else responds, blind to each other ----------------

  _play(card, statKey) {
    this.phase = "respond";
    this.playedCard = card;
    this.playedStat = statKey;
    this.broadcast({
      t: "picker_played",
      seat: this.picker,
      card,
      stat: statKey,
      ends_in: this.cfg.pickSeconds,
    });
    this.seats.forEach((s, seat) => {
      if (seat === this.picker) return;
      // AI, gone, or holding a single card (no choice left): play for them.
      if (s.isAI || !s.connected || this.hands[seat].length === 1) {
        this._autoRespondSoon(seat);
      }
    });
    this._setTimer(() => this._fillResponses(), this.cfg.pickSeconds * 1000);
  }

  _autoRespondSoon(seat) {
    // Not the main phase timer: several seats may need their own delay.
    const delay = this.instant ? 0 : this.cfg.aiDelayMs;
    setTimeout(() => this._autoRespond(seat), delay);
  }

  _autoRespond(seat) {
    if (this.phase !== "respond" || this.responses[seat]) return;
    const stat = this.deck.stats.find((s) => s.key === this.playedStat);
    const card = rules.aiRespond(this.hands[seat], stat, this.playedCard.stats[stat.key], this.deck);
    this._setResponse(seat, card);
  }

  respond(seat, cardId) {
    if (this.phase !== "respond" || seat === this.picker || this.responses[seat]) return;
    const card = this.hands[seat].find((c) => c.id === cardId);
    if (!card) return;
    this._setResponse(seat, card);
  }

  _setResponse(seat, card) {
    this.responses[seat] = card;
    this.broadcast({ t: "responded", seat });
    const allIn = this.seats.every((_, i) => i === this.picker || this.responses[i]);
    if (allIn) this._resolveRound();
  }

  _fillResponses() {
    if (this.phase !== "respond") return;
    this.seats.forEach((_, seat) => {
      if (seat !== this.picker && !this.responses[seat]) this._autoRespond(seat);
    });
  }

  // --- resolution ------------------------------------------------------------

  _resolveRound() {
    this.phase = "reveal";
    clearTimeout(this._t);
    this._timerFn = null;
    const stat = this.deck.stats.find((s) => s.key === this.playedStat);
    const cards = this.seats.map((_, seat) =>
      seat === this.picker ? this.playedCard : this.responses[seat]);
    // Played cards leave the hands for good, win or lose.
    cards.forEach((card, seat) => {
      this.hands[seat] = this.hands[seat].filter((c) => c.id !== card.id);
    });
    const winner = rules.resolveRound(cards, stat.key, stat.higher_wins);
    if (winner >= 0) this.roundsWon[winner]++;
    const nextPicker = winner >= 0 ? winner : this.picker; // tie: picker stays
    this.broadcast({
      t: "round_result",
      round: this.round,
      stat: stat.key,
      cards: cards.map((card, seat) => ({ seat, card })),
      winner, // -1 = tied round, nobody scores
      scores: this.roundsWon,
      next_picker: nextPicker,
    });
    this.picker = nextPicker;
    this._setTimer(() => {
      if (this.round < this.cfg.handSize) {
        this.round++;
        this._startRound();
      } else {
        this._evaluate();
      }
    }, this.cfg.revealMs);
  }

  _evaluate() {
    const lead = rules.leaders(this.roundsWon);
    if (lead.length === 1) return this._finish(lead[0]);
    this.contenders = lead;
    this._gpRound();
  }

  // --- golden point ------------------------------------------------------------

  _gpRound() {
    this.phase = "gp_pick";
    // Fresh shuffle of the full 50 every face-off round (per the design:
    // golden-point cards come from the whole deck, not the undealt rest).
    const pool = rules.shuffled(this.deck.cards);
    this.gpCards = {};
    this.gpPicks = {};
    this.contenders.forEach((seat, i) => {
      this.gpCards[seat] = pool.slice(i * 3, i * 3 + 3);
      this.gpPicks[seat] = NO_PICK;
    });
    this.broadcast({
      t: "gp_start",
      contenders: this.contenders,
      scores: this.roundsWon,
      pick_seconds: this.cfg.goldenPickSeconds,
    });
    // The pick is blind, so AI/disconnected/timed-out seats all just draw
    // random — exactly what a human choice amounts to.
    for (const seat of this.contenders) {
      const s = this.seats[seat];
      if (s.isAI || !s.connected) {
        this._gpAutoPickSoon(seat);
      }
    }
    this._setTimer(() => this._gpFillAndResolve(), this.cfg.goldenPickSeconds * 1000);
  }

  _gpAutoPickSoon(seat) {
    const delay = this.instant ? 0 : this.cfg.aiDelayMs;
    setTimeout(() => this.gpPick(seat, Math.floor(Math.random() * 3)), delay);
  }

  gpPick(seat, index) {
    if (this.phase !== "gp_pick") return;
    if (!(seat in this.gpPicks) || this.gpPicks[seat] !== NO_PICK) return;
    index = index | 0;
    if (index < 0 || index > 2) return;
    this.gpPicks[seat] = index;
    this.broadcast({ t: "gp_picked", seat });
    if (this.contenders.every((s) => this.gpPicks[s] !== NO_PICK)) {
      this._gpResolve();
    }
  }

  _gpFillAndResolve() {
    if (this.phase !== "gp_pick") return;
    for (const seat of this.contenders) {
      if (this.gpPicks[seat] === NO_PICK) this.gpPicks[seat] = Math.floor(Math.random() * 3);
    }
    this._gpResolve();
  }

  _gpResolve() {
    this.phase = "gp_reveal";
    const stat = this.deck.stats[Math.floor(Math.random() * this.deck.stats.length)];
    const cards = this.contenders.map((seat) => this.gpCards[seat][this.gpPicks[seat]]);
    const idx = rules.resolveRound(cards, stat.key, stat.higher_wins);
    const winner = idx >= 0 ? this.contenders[idx] : -1;
    this.broadcast({
      t: "gp_result",
      stat: stat.key,
      cards: this.contenders.map((seat, i) => ({ seat, card: cards[i] })),
      winner, // seat, or -1 -> another gp round follows
    });
    this._setTimer(() => {
      if (winner >= 0) this._finish(winner);
      else this._gpRound(); // "the tie breaker keeps going until it's broken"
    }, this.cfg.revealMs);
  }

  // --- end of game ---------------------------------------------------------------

  _finish(winnerSeat) {
    if (this.phase === "over") return;
    this.phase = "over";
    clearTimeout(this._t);
    this._timerFn = null;
    this.broadcast({
      t: "game_over",
      winner: winnerSeat,
      scores: this.roundsWon,
      ranked: this.ranked,
    });
    this.onFinish({ winner: winnerSeat, roundsWon: this.roundsWon, finished: !this.aborted });
  }

  // Human socket dropped. Their seat plays on automatically (so a rage
  // quit is still a recorded loss, not a free abort for everyone else).
  // When the LAST human is gone the match fast-forwards to a result with
  // no delays and gets recorded as unfinished.
  handleDisconnect(seat) {
    if (this.phase === "over") return;
    this.seats[seat].connected = false;
    const humansLeft = this.seats.some((s) => !s.isAI && s.connected);
    if (!humansLeft) {
      this.aborted = true;
      this.instant = true;
      if (this.phase === "waiting") return this._finish(this._bestSeat());
      const fn = this._timerFn;
      clearTimeout(this._t);
      this._timerFn = null;
      if (fn) fn(); // chains synchronously to game_over via instant timers
      return;
    }
    if (this.phase === "waiting") {
      this.readySeat(seat); // don't wait for a ready that will never come
    } else if (this.phase === "pick" && seat === this.picker) {
      this._setTimer(() => this._autoPlay(), this.cfg.aiDelayMs);
    } else if (this.phase === "respond" && seat !== this.picker && !this.responses[seat]) {
      this._autoRespondSoon(seat);
    } else if (this.phase === "gp_pick" && this.gpPicks[seat] === NO_PICK) {
      this._gpAutoPickSoon(seat);
    }
  }

  _bestSeat() {
    return this.roundsWon.indexOf(Math.max(...this.roundsWon));
  }

  destroy() {
    clearTimeout(this._t);
    this._timerFn = null;
    this.phase = "over";
  }

  _setTimer(fn, ms) {
    clearTimeout(this._t);
    if (this.instant) {
      this._timerFn = null;
      return fn();
    }
    this._timerFn = fn;
    this._t = setTimeout(() => {
      this._timerFn = null;
      fn();
    }, ms);
  }
}

module.exports = { Match };
