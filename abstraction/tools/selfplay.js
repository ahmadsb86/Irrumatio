// A rough balance check: two copies of a simple searching player play each other.
// It looks at every full turn it can make and the opponent's best reply. It is NOT
// the real AI; it only shows whether a rule set is obviously broken.
// node abstraction/tools/selfplay.js [games] ['{"spawn":"center"}']
const G = require('../engine.js');
const games = Number(process.argv[2] || 20);
const overrides = JSON.parse(process.argv[3] || '{}');
const NOISE = 0.6, TURN_CAP = 300, REPLIES = 10;

let seed = 12345;
const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;

// Moves needed to reach the goal row, walking and teleporting.
function distance(s, team, live) {
  const n = s.rules.size, goal = G.goalRow(s.rules, team), at = s.players[team];
  const done = new Set(), layers = [[[at.row, at.col]]];
  for (let d = 0; d < layers.length; d++) {
    for (const [r, c] of layers[d] || []) {
      if (r === goal) return d;
      if (done.has(r * n + c)) continue;
      done.add(r * n + c);
      const go = (a, b, price) => {
        if (a < 0 || b < 0 || a >= n || b >= n || done.has(a * n + b)) return;
        if (price === undefined) price = G.stepCost(s, team, a, b);
        if (price < 99) (layers[d + price] = layers[d + price] || []).push([a, b]);
      };
      go(r - 1, c); go(r + 1, c); go(r, c - 1); go(r, c + 1);
      for (const l of live) {
        if (l.team !== team) continue;
        if (l.a.row === r && l.a.col === c) go(l.b.row, l.b.col, 1);
        else if (l.b.row === r && l.b.col === c) go(l.a.row, l.a.col, 1);
      }
    }
  }
  return 40;
}
function homeDistance(s, team, live) {
  const t = G.clone(s);
  t.players[team] = G.spawnTile(s.rules, team);
  return distance(t, team, live);
}
function evaluate(s, me) {
  const foe = G.other(me);
  if (s.winner) return s.winner === me ? 1000 : -1000;
  const live = G.resolveLinks(s).live;
  const tempo = s.turn === me ? 1.5 : -1.5;
  return (s.score[me] - s.score[foe]) * 14 + tempo +
    distance(s, foe, live) - distance(s, me, live) +
    0.8 * (homeDistance(s, foe, live) - homeDistance(s, me, live)); // the network is worth keeping
}
// All ends of this turn. A duel is a pair of outcomes.
function turns(s) {
  const out = [], seen = new Set(), me = s.turn;
  const walk = (st, path) => {
    const key = JSON.stringify([st.players[me], st.moves, st.pieces.map(p => [p.row, p.col, p.heldBy])]);
    if (seen.has(key)) return;
    seen.add(key);
    for (const a of G.legalActions(st)) {
      const x = G.apply(st, a, () => 0);
      if (x.events.some(e => e.type === 'duel')) {
        out.push({ path: path.concat(a), ends: [x.state, G.apply(st, a, () => 0.999).state] });
      } else if (x.state.turn !== me || x.state.winner) out.push({ path: path.concat(a), ends: [x.state] });
      else walk(x.state, path.concat(a));
    }
  };
  walk(s, []);
  return out;
}
const mean = (xs, f) => xs.reduce((t, x) => t + f(x), 0) / xs.length;
function choose(s) {
  const me = s.turn;
  const list = turns(s).map(t => ({ t, v: mean(t.ends, e => evaluate(e, me)) + rnd() * NOISE }));
  list.sort((a, b) => b.v - a.v);
  let best = null;
  for (const { t } of list.slice(0, REPLIES)) {
    const v = mean(t.ends, e => e.winner ? evaluate(e, me)
      : Math.min(...turns(e).map(r => mean(r.ends, x => evaluate(x, me))))) + rnd() * NOISE;
    if (!best || v > best.v) best = { t, v };
  }
  return best.t.path;
}

const stat = { first: 0, second: 0, unfinished: 0, turns: 0, points: 0, startPoints: 0, duels: 0, hops: 0, places: 0 };
for (let g = 0; g < games; g++) {
  let s = G.newGame(overrides), starter = 'blue';
  while (!s.winner && s.turnNumber < TURN_CAP) {
    for (const a of choose(s)) {
      if (a.type === 'hop') stat.hops++;
      if (a.type === 'place') stat.places++;
      const x = G.apply(s, a, rnd);
      s = x.state;
      for (const e of x.events) {
        if (e.type === 'duel') stat.duels++;
        if (e.type === 'score') { stat.points++; if (e.team === starter) stat.startPoints++; starter = G.other(e.team); }
      }
    }
  }
  stat.turns += s.turnNumber;
  stat[s.winner === 'blue' ? 'first' : s.winner ? 'second' : 'unfinished']++;
}
const per = k => +(stat[k] / games).toFixed(1);
console.log(JSON.stringify(overrides), {
  games, firstPlayerWins: stat.first, secondPlayerWins: stat.second, unfinished: stat.unfinished,
  turnsPerGame: per('turns'), pointsPerGame: per('points'),
  pointsWonByWhoeverStarted: Math.round(100 * stat.startPoints / (stat.points || 1)) + '%',
  duelsPerGame: per('duels'), hopsPerGame: per('hops'), placesPerGame: per('places'),
});
