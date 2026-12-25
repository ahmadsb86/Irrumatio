// Computer players on the page: who sits where, thinking without freezing the
// screen, and pausing or stepping through a match between two bots.
// Loaded before game.js; uses its live(), play(), draw() and friends when called.
'use strict';
const LEVELS = { // futures looked at per turn
  easy: { name: 'Easy bot', visits: 50 },
  medium: { name: 'Medium bot', visits: 400 },
  hard: { name: 'Hard bot', visits: 4000 },
  max: { name: 'Strongest bot', visits: 40000 },
};
const SEATS_KEY = 'grid-seats-v1';
const opponent = {
  seats: { blue: 'human', red: 'human' },
  paused: false, running: false, chance: null, game: 0, bots: null,

  isBot(team) { return this.seats[team] !== 'human'; },
  watching() { return this.isBot('blue') && this.isBot('red'); },
  myTurn() { return !this.isBot(live().turn); },
  seatName(team) { return this.isBot(team) ? LEVELS[this.seats[team]].name : 'Human'; },

  load() {
    try {
      const saved = JSON.parse(load(SEATS_KEY));
      for (const team of G.TEAMS) if (saved && (saved[team] === 'human' || LEVELS[saved[team]])) this.seats[team] = saved[team];
    } catch { /* unreadable: two humans */ }
  },
  newGame(seats) {
    if (seats) { this.seats = seats; store(SEATS_KEY, JSON.stringify(seats)); }
    this.game++;
    this.paused = false;
    this.chance = null;
    this.bots = null;
  },

  // Called whenever something may have made it a bot's turn.
  async wake(oneTurn) {
    if (this.running || busy || reviewing() || live().winner || this.myTurn() || (this.paused && !oneTurn)) return;
    this.running = true;
    const game = this.game;
    try { await this.takeTurn(game); } finally { this.running = false; }
    drawBots();
    if (!oneTurn || game !== this.game) setTimeout(() => this.wake(), 0);
  },

  async takeTurn(game) {
    const s = live(), visits = LEVELS[this.seats[s.turn]].visits;
    this.bots = this.bots || window.GridBot.makeBot(s.rules);
    const search = this.bots.think(s), started = performance.now();
    drawBots();
    // Think in slices of a few milliseconds so the page keeps drawing.
    for (let done = 0; done < visits;) {
      const until = performance.now() + 12;
      while (done < visits && performance.now() < until) { search.visits(10); done += 10; }
      await wait(0);
      if (game !== this.game) return;
    }
    this.chance = search.blueChance();
    const pace = Number($('bot-speed').value);
    await wait(Math.max(0, pace - (performance.now() - started)));
    if (game !== this.game || reviewing()) return;
    for (const action of search.path()) {
      if (!await play(action, true) || game !== this.game) return;
      await wait(pace / 2);
      if (game !== this.game) return;
    }
  },
};

function drawBots() {
  const anyBot = G.TEAMS.some(t => opponent.isBot(t)), s = live();
  $('bot-box').hidden = !anyBot;
  if (!anyBot) return;
  const pct = opponent.chance === null ? null : Math.round(opponent.chance * 100);
  $('bot-chance').hidden = pct === null;
  $('bot-bar').style.width = pct + '%';
  $('bot-text').textContent = `Bot's estimate: Blue ${pct}%, Red ${100 - pct}%`;
  $('bot-controls').hidden = !opponent.watching();
  $('pause-btn').textContent = opponent.paused ? 'Resume' : 'Pause';
  $('pause-btn').disabled = !!s.winner;
  $('step-btn').disabled = !opponent.paused || opponent.running || !!s.winner;
}
