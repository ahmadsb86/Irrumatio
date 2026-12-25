// Plays one whole game between two bots and measures what happened in it.
const { makeBot, lucky, seeded } = require('../core/search.js');

// job: { rules, a, b, visits:[a,b], seed, aIsRed, luck }  luck: log-odds added to a's duels, taken from b's.
// a and b are bot options. Bots are not told about the luck unless their own `luck` option says so.
function playMatch(G, job) {
  const rnd = seeded(job.seed * 7919 + 13), s = G.newGame(job.rules);
  const side = job.aIsRed ? [1, 0] : [0, 1]; // side[0]: the team a plays
  const bots = [], visits = [];
  [job.a, job.b].forEach((o, i) => {
    bots[side[i]] = makeBot(G, job.rules, Object.assign({ opening: 6, jitter: 0.25 }, o), rnd);
    visits[side[i]] = job.visits[i];
  });
  const team = () => ({ acts: {}, high: 0, thinks: 0, depth: 0 });
  const r = { seed: job.seed, aIsRed: !!job.aIsRed, turns: 0, points: [], duels: 0, falls: 0, choices: 0, thinks: 0,
    by: [team(), team()], moves: [], odds: [] };
  let mark = { duel: -1, duels: 0, falls: 0, turn: 0, starter: 0 };
  s.log = [];
  const cap = job.maxTurns || 400;
  let peak = [null, null]; // each side's biggest structure during this point
  while (s.winner < 0 && s.turnNo <= cap) {
    const t = s.turn, me = r.by[t], think = bots[t].think(s);
    think.upTo(visits[t]);
    const k = think.best(), a = k.a, name = G.ACTION_NAMES[a >> 2] || 'other';
    r.choices += think.top.kids.length; r.thinks++;
    me.thinks++; me.depth += think.depth();
    me.acts[name] = (me.acts[name] || 0) + 1;
    let p = G.chance(s, a), won = true;
    if (p >= 0) {
      p = lucky(p, (job.luck || 0) * (t === side[0] ? 1 : -1));
      won = rnd() < p;
      r.odds.push(+G.chance(s, a).toFixed(2));
    }
    if (a === G.END || s.left <= 2) for (const c of [0, 1]) { const x = shape(G, s, c); if (!peak[c] || x.pieces > peak[c].pieces) peak[c] = x; }
    r.moves.push(p >= 0 ? [a, won ? 1 : 0] : a);
    s.log.length = 0;
    G.apply(s, a, won);
    for (const c of [0, 1]) me.high = Math.max(me.high, G.standing(s, s.pos[t]));
    for (const e of s.log) {
      if (e.type === 'duel') { r.duels++; mark.duels++; mark.duel = e.won ? e.attacker : 1 - e.attacker; }
      else if (e.type === 'fall') { r.falls++; mark.falls++; }
      else if (e.type === 'point') {
        r.points.push({ team: e.team, how: e.how, turns: s.turnNo - mark.turn, duels: mark.duels, falls: mark.falls,
          lastDuel: mark.duel < 0 ? null : mark.duel === e.team, starter: mark.starter === e.team, shapes: peak });
        peak = [null, null];
        mark = { duel: -1, duels: 0, falls: 0, turn: s.turnNo, starter: s.turn };
      } else if (e.type) r[e.type] = (r[e.type] || 0) + 1; // any other event a variant logs is counted
    }
  }
  r.turns = s.turnNo;
  r.score = s.score.slice();
  r.winner = s.winner;
  r.aWon = s.winner < 0 ? null : s.winner === side[0];
  r.built = Array.from(s.kind).filter((k, c) => k && s.base[c] < 0).length;
  return r;
}
// The shape of what team t has standing: pieces, columns touched, share outside the three middle
// columns, closed loops (ways round a cut), and tips (dead ends and separate arms).
function shape(G, s, t) {
  const W = s.g.W, mid = W >> 1, cols = new Set(), up = s.g.N, root = new Int32Array(up).map((_, i) => i);
  const find = x => { while (root[x] !== x) x = root[x] = root[root[x]]; return x; };
  let pieces = 0, wide = 0, loops = 0, tips = 0;
  for (let c = 0; c < up; c++) {
    if (s.own[c] !== t || !s.kind[c]) continue;
    pieces++; cols.add(c % W);
    if (Math.abs(c % W - mid) > 1) wide++;
    let arms = 0;
    for (let d = 0; d < 4; d++) {
      const n = s.g.near[c * 4 + d];
      if (n < 0 || !s.kind[n] || (s.own[n] !== t && s.base[n] !== t)) continue;
      if (!G.canWalk(s, c, d) && !G.canWalk(s, n, d ^ 2)) continue;
      arms++;
      if (s.own[n] === t && n < c) continue; // count each join once
      const a = find(c), b = find(n);
      if (a === b) loops++; else root[a] = b;
    }
    if (arms === 1) tips++;
  }
  return { pieces, cols: cols.size, wide, loops, tips };
}
module.exports = { playMatch, shape };
