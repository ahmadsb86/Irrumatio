// Solves tiny boards completely, then asks the bot for a move in hundreds of those
// positions and checks it against the truth. One point wins; no repeat rule.
//   node tools/exact.js [positions]
const G = require('../engine.js');
const B = require('../ai/board.js');
const { makeBot } = require('../ai/search.js');
const SAMPLES = +(process.argv[2] || 300), LIMIT = 3e6;

const BOARDS = {
  '5x5, one line piece each': { size: 5, movesPerTurn: 2, pieces: [['blue', 'ortho', 4, 1], ['red', 'ortho', 0, 3]] },
  '4x4, portals, 2 pieces against 1': { size: 4, movesPerTurn: 1, pieces: [['blue', 'ortho', 3, 0], ['blue', 'zone', 2, 2], ['red', 'ortho', 0, 3]] },
  '4x4, portals, 2 moves a turn': { size: 4, movesPerTurn: 2, pieces: [['blue', 'ortho', 3, 1], ['blue', 'zone', 2, 3], ['red', 'zone', 1, 0]] },
};

function solve(rules, board) {
  const n2 = rules.size ** 2, ids = new Map(), states = [];
  const idOf = (l, pos, t) => {
    const key = ((l.id * n2 + pos[0]) * n2 + pos[1]) * 2 + t;
    let id = ids.get(key);
    if (id === undefined) { ids.set(key, id = states.length); states.push({ l, pos, t }); }
    return id;
  };
  // Result of a turn: win (-1), or a state id. Duels have two results.
  const results = (s, turn) => {
    const foe = s.t ^ 1, land = won => {
      if (turn.kind === B.SCORE || (turn.kind === B.DUEL && won && board.isGoal[s.t][turn.tile])) return -1;
      const pos = s.pos.slice();
      pos[s.t] = turn.tile;
      if (turn.kind === B.DUEL) pos[won ? foe : s.t] = board.home[won ? foe : s.t];
      return idOf(turn.l, pos, foe);
    };
    return turn.kind === B.DUEL ? [land(true), land(false)] : [land(true), land(true)];
  };
  const s0 = G.newGame(rules);
  idOf(board.layoutOf(s0.pieces), [board.tileOf(s0.players.blue), board.tileOf(s0.players.red)], 0);
  const next = [];
  for (let i = 0; i < states.length; i++) {
    if (states.length > LIMIT) throw new Error('too big');
    const s = states[i];
    next.push(Int32Array.from(board.turns(s.l, s.t, s.pos[s.t], s.pos[s.t ^ 1], rules.movesPerTurn).flatMap(x => results(s, x))));
  }
  // Value = chance that the player to move wins, improved until nothing changes.
  const run = start => {
    const v = new Float64Array(states.length).fill(0);
    states.forEach((s, i) => { v[i] = s.t === 0 ? start : 1 - start; });
    const of = id => (id < 0 ? 1 : 1 - v[id]);
    let change = 1, rounds = 0;
    for (; change > 1e-7 && rounds < 3000; rounds++) {
      change = 0;
      for (let i = states.length - 1; i >= 0; i--) {
        const list = next[i];
        let best = 0;
        for (let k = 0; k < list.length; k += 2) { const q = (of(list[k]) + of(list[k + 1])) / 2; if (q > best) best = q; }
        change = Math.max(change, Math.abs(best - v[i]));
        v[i] = best;
      }
    }
    return { v, of, rounds };
  };
  return { states, results, ids, run };
}

let seed = 5;
const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
for (const [name, small] of Object.entries(BOARDS)) {
  const rules = Object.assign({}, G.DEFAULT_RULES, small, { pointsToWin: 1, repeatLimit: 0 });
  const bot = makeBot(rules, {}, rnd), t = Date.now();
  const x = solve(rules, bot.board);
  const low = x.run(0), high = x.run(1), { v, of } = x.run(0.5);
  let agree = 0;
  for (let i = 0; i < v.length; i++) if (Math.abs(low.v[i] - high.v[i]) < 1e-4) agree++;
  console.log(`${name}: ${x.states.length} positions solved in ${((Date.now() - t) / 1000).toFixed(0)}s. First player wins ${(100 * v[0]).toFixed(1)}% with perfect play.`,
    `Positions where perfect play always finishes: ${(100 * agree / v.length).toFixed(0)}%`);
  // Only positions that end for sure and where the choice matters.
  const picks = [];
  while (picks.length < SAMPLES) {
    const i = Math.floor(rnd() * v.length), s = x.states[i];
    if (Math.abs(low.v[i] - high.v[i]) > 1e-4) continue;
    const qs = bot.board.turns(s.l, s.t, s.pos[s.t], s.pos[s.t ^ 1], rules.movesPerTurn).map(k => x.results(s, k).reduce((a, id) => a + of(id) / 2, 0));
    if (Math.max(...qs) - Math.min(...qs) > 0.05) picks.push({ i, s, mean: qs.reduce((a, b) => a + b) / qs.length });
  }
  const at = tile => ({ row: Math.floor(tile / rules.size), col: tile % rules.size });
  const rand = picks.reduce((a, p) => a + v[p.i] - p.mean, 0) / picks.length;
  console.log(`  random moves      give away ${(100 * rand).toFixed(2)} points of winning chance per move`);
  for (const visits of [100, 1000, 10000]) {
    let perfect = 0, lost = 0;
    for (const { i, s } of picks) {
      const state = Object.assign(G.newGame(rules), { pieces: s.l.s.pieces, moveCounter: s.l.s.moveCounter, turn: G.TEAMS[s.t], players: { blue: at(s.pos[0]), red: at(s.pos[1]) } });
      const gap = v[i] - x.results(s, bot.pick(state, visits).best().turn).reduce((a, id) => a + of(id) / 2, 0);
      if (gap < 0.005) perfect++;
      lost += Math.max(0, gap);
    }
    console.log(`  ${String(visits).padStart(6)} futures  perfect move ${(100 * perfect / picks.length).toFixed(1)}%, gives away ${(100 * lost / picks.length).toFixed(2)} per move`);
  }
}
