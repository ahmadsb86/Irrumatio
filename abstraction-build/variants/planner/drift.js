// Is a guess consistent across a turn?  node drift.js GAMES.json [weights]   The mover's own log-odds at the start of a turn
// should on average equal its log-odds after its turn: a gain every turn means whose turn it is gets misjudged.
const fs = require('node:fs'), X = require('./fengine.js'), G = X.inner, j = JSON.parse(fs.readFileSync(process.argv[2]));
const lo = p => Math.log(p / (1 - p));
for (const w of ['old', ...(process.argv[3] || 'one').split(',')]) {
  const z = s => lo(w === 'old' ? G.guess(s) : X.guessWith(X.listOf[w], s)), whole = [], quiet = [], loud = [], byLeft = {};
  for (const g of j.games) { const R = Object.assign({}, g.rules); delete R.bots; const s = G.newGame(R); let z0 = z(s), t = 0, noisy = false, mids = [];
    for (const m of g.moves) { const [a, won] = Array.isArray(m) ? m : [m, 1], sc = s.score.join(), type = a >> 2; if (type === 4 || type === 7 || Array.isArray(m)) noisy = true;
      const turn = s.turnNo; G.apply(s, a, !!won); if (s.winner >= 0) break;
      const sg = t ? -1 : 1, v = z(s);
      if (s.score.join() !== sc) { z0 = v; t = s.turn; noisy = false; mids = []; continue; }
      if (s.turnNo !== turn) { const d = sg * (v - z0); whole.push(d); (noisy ? loud : quiet).push(d); for (const [l, u] of mids) (byLeft[l] = byLeft[l] || []).push(sg * (v - u)); z0 = v; t = s.turn; noisy = false; mids = []; }
      else mids.push([s.left, v]); } }
  const say = v => { const m = v.reduce((a, b) => a + b, 0) / v.length; return `${m.toFixed(2)} (sd ${Math.sqrt(v.reduce((a, b) => a + (b - m) ** 2, 0) / v.length).toFixed(2)}, ${v.length})`; };
  console.log(w.padEnd(6), 'mover gains per own turn: all', say(whole), ' quiet', say(quiet), ' with a break or duel', say(loud), '\n       still to come from mid-turn:', Object.keys(byLeft).reverse().map(l => `left ${l}: ${say(byLeft[l])}`).join(', '));
}
