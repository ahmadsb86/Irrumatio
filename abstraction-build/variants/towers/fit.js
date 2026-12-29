// Fits the weights of guess() to who really won each point in the recorded even games (replay only, no self-play).
const fs = require('node:fs'), path = require('node:path'), G = require('./engine.js');
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/towers-games.json')));
const rows = [], NAMES = ['close', 'dist', 'mover', 'stock', 'light', 'ground', 'plans', 'reach'];
const T = G.TUNE, sig = x => 1 / (1 + Math.exp(-x));
function feats(s) {
  const now0 = (G.guess(s), 0), g = G.parts(s);
  return g;
}
f.games.forEach((g, gi) => {
  const s = G.newGame(f.rules); s.log = [];
  let open = [], no = -1;
  for (const m of g.moves) {
    if (s.turnNo !== no) { no = s.turnNo; open.push({ gi, x: feats(s), p: G.guess(s) }); }
    const [a, w] = Array.isArray(m) ? m : [m, 1];
    G.apply(s, a, !!w);
    for (const e of s.log.splice(0)) if (e.type === 'point') { for (const r of open) { r.y = e.team ? 0 : 1; r.w = 1 / Math.sqrt(open.length); rows.push(r); } open = []; no = -1; }
  }
});
const loss = p => rows.reduce((t, r, i) => t - r.w * Math.log(Math.max(1e-6, r.y ? p(r, i) : 1 - p(r, i))), 0) / rows.reduce((t, r) => t + r.w, 0);
console.log(rows.length, 'positions, coin flip', Math.log(2).toFixed(3), 'guess now', loss(r => r.p).toFixed(3));
const K = NAMES.length, cur = [T.near, 0.02, T.tempo, T.stock, T.light, T.ground * T.turns * (1 - T.plans), T.ground * T.turns * T.plans, 0];
function fit(set, l2 = 0.02) { // pulled toward the present weights; features scaled to unit size
  const sd = NAMES.map((_, k) => Math.sqrt(set.reduce((t, r) => t + r.x[k] ** 2, 0) / set.length) || 1), W = set.reduce((t, r) => t + r.w, 0);
  const c0 = cur.map((c, k) => c * sd[k]), w = c0.slice();
  for (let it = 0; it < 1500; it++) {
    const g = new Array(K).fill(0);
    for (const r of set) { const e = r.w * (sig(r.x.reduce((t, v, k) => t + v / sd[k] * w[k], 0)) - r.y) / W; r.x.forEach((v, k) => { g[k] += e * v / sd[k]; }); }
    for (let k = 0; k < K; k++) w[k] -= 0.5 * (g[k] + l2 * (w[k] - c0[k]));
  }
  return w.map((v, k) => v / sd[k]);
}
for (const l2 of [0.005, 0.02, 0.1]) {
  const folds = [0, 1, 2, 3, 4, 5].map(k => fit(rows.filter(r => r.gi % 6 !== k), l2));
  console.log('pull', l2, 'held-out loss', loss(r => sig(r.x.reduce((t, v, k) => t + v * folds[r.gi % 6][k], 0))).toFixed(3));
  const w = fit(rows, l2);
  console.log(NAMES.map((n, k) => `${n} ${cur[k].toFixed(2)}->${w[k].toFixed(2)}`).join('  '));
}
