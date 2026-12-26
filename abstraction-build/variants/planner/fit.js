// Replays recorded games and fits the guess to who really got each point (ridge logistic regression).
//   node fit.js file.json ...      (replays only, no self-play)
const fs = require('node:fs'), G = require('./engine.js'), { seeded } = require('../../core/search.js');
const F = G.FEATURES, rows = [];
let bad = 0, own = 0, breaks = 0, group = 0, times = [0, 0], evals = 0;
for (const file of process.argv.slice(2)) {
  const j = JSON.parse(fs.readFileSync(file));
  for (const g of j.games) {
    const s = G.newGame(g.rules || j.rules); s.log = [];
    let open = [];
    const keep = [];
    for (const m of g.moves) {
      const [a, won] = Array.isArray(m) ? [m[0], !!m[1]] : [m, true];
      if (!G.legalAll(s).includes(a)) { bad++; keep.length = 0; break; }
      if ((a >> 2) === 4) { breaks++; if (s.own[s.g.near[s.pos[s.turn] * 4 + (a & 3)]] === s.turn) own++; }
      let t0 = process.hrtime.bigint(); const f = Array.from(G.features(s)); let t1 = process.hrtime.bigint(); const old = G.guessOld(s); let t2 = process.hrtime.bigint();
      times[0] += Number(t1 - t0); times[1] += Number(t2 - t1); evals++;
      open.push({ f, old });
      s.log.length = 0; G.apply(s, a, won);
      const p = s.log.find(e => e.type === 'point');
      if (p) { group++; for (const o of open) keep.push(Object.assign(o, { y: p.team === 0 ? 1 : 0, w: 1 / Math.sqrt(open.length), group })); open = []; }
    }
    rows.push(...keep);
  }
}
const sig = z => 1 / (1 + Math.exp(-z)), n = F.length, prior = F.map(k => G.TUNE[k]);
const lossOf = (rs, p) => rs.reduce((t, r) => { const q = Math.min(0.999, Math.max(0.001, p(r))); return t - r.w * Math.log(r.y ? q : 1 - q); }, 0) / rs.reduce((t, r) => t + r.w, 0);
const dot = (w, r) => { let z = 0; for (let i = 0; i < n; i++) z += w[i] * r.f[i]; return z; };
function fit(rs, lam) { // toward the hand-set weights, never without them
  const w = prior.slice(), tot = rs.reduce((t, r) => t + r.w, 0), sd = F.map((_, i) => Math.sqrt(rs.reduce((t, r) => t + r.w * r.f[i] ** 2, 0) / tot) || 1);
  for (let it = 0; it < 500; it++) {
    const g = new Float64Array(n);
    for (const r of rs) { const e = r.w * (r.y - sig(dot(w, r))); for (let i = 0; i < n; i++) g[i] += e * r.f[i]; }
    for (let i = 0; i < n; i++) w[i] += (g[i] / tot - lam * (w[i] - prior[i]) * sd[i] ** 2) / sd[i] ** 2 * 0.6;
  }
  return w;
}
console.log({ points: group, positions: rows.length, unreplayable: bad, breaks, own, usNew: (times[0] / evals / 1000).toFixed(1), usOld: (times[1] / evals / 1000).toFixed(1) });
for (const lam of [0.02, 0.05, 0.15]) {
  let l = [0, 0, 0], K = 5;
  for (let k = 0; k < K; k++) { const te = rows.filter(r => r.group % K === k), w = fit(rows.filter(r => r.group % K !== k), lam); l[0] += lossOf(te, r => sig(dot(w, r))) / K; l[1] += lossOf(te, r => sig(dot(prior, r))) / K; l[2] += lossOf(te, r => r.old) / K; }
  console.log('lam', lam, 'held-out loss: fitted', l[0].toFixed(4), 'hand', l[1].toFixed(4), 'old guess', l[2].toFixed(4));
}
const w = fit(rows, 0.05); console.log(F.map((k, i) => k + ': ' + w[i].toFixed(2) + ' (' + prior[i] + ')').join(', '));
