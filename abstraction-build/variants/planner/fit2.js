// Fits weights2.json's PRIOR to who won each recorded point:  node fit2.js PRIOR file.json ...   (replays only)
const fs = require('node:fs'), G = require('./fengine.js').inner, X = require('./fengine.js'), F = X.FEATURES, prior = F.map(k => X.WEIGHTS[process.argv[2]][k] || 0), rows = [];
let bad = 0, group = 0, tn = 0, to = 0, ev = 0;
for (const file of process.argv.slice(3)) { const j = JSON.parse(fs.readFileSync(file)); for (const g of j.games) {
  const R = Object.assign({}, g.rules || j.rules); delete R.bots; const s = G.newGame(R); s.log = []; let open = [];
  for (const m of g.moves) {
    const [a, won] = Array.isArray(m) ? [m[0], !!m[1]] : [m, true];
    if (!G.legal(s).includes(a)) { bad++; break; }
    const t0 = process.hrtime.bigint(), f = Array.from(X.features(s)), t1 = process.hrtime.bigint(), old = G.guess(s), t2 = process.hrtime.bigint(); tn += Number(t1 - t0); to += Number(t2 - t1); ev++;
    open.push({ f, old }); s.log.length = 0; G.apply(s, a, won);
    const p = s.log.find(e => e.type === 'point'); if (p) { group++; for (const o of open) rows.push(Object.assign(o, { y: p.team ? 0 : 1, w: 1 / Math.sqrt(open.length), group })); open = []; }
  } } }
const n = F.length, sig = z => 1 / (1 + Math.exp(-z)), dot = (w, r) => { let z = 0; for (let i = 0; i < n; i++) z += w[i] * r.f[i]; return z; };
const loss = (rs, p) => rs.reduce((t, r) => { const q = Math.min(0.999, Math.max(0.001, p(r))); return t - r.w * Math.log(r.y ? q : 1 - q); }, 0) / rs.reduce((t, r) => t + r.w, 0);
function fit(rs, lam) { const w = prior.slice(), tot = rs.reduce((t, r) => t + r.w, 0), sd = F.map((_, i) => rs.reduce((t, r) => t + r.w * r.f[i] ** 2, 0) / tot || 1);
  for (let it = 0; it < 600; it++) { const g = new Float64Array(n); for (const r of rs) { const e = r.w * (r.y - sig(dot(w, r))); for (let i = 0; i < n; i++) g[i] += e * r.f[i]; } for (let i = 0; i < n; i++) w[i] += (g[i] / tot - lam * (w[i] - prior[i]) * sd[i]) / sd[i] * 0.5; } return w; }
console.log({ points: group, positions: rows.length, bad, usNew: (tn / ev / 1000).toFixed(1), usOld: (to / ev / 1000).toFixed(1) });
for (const lam of [0.03, 0.1, 0.3]) { const l = [0, 0, 0], K = 5; for (let k = 0; k < K; k++) { const te = rows.filter(r => r.group % K === k), w = fit(rows.filter(r => r.group % K !== k), lam); l[0] += loss(te, r => sig(dot(w, r))) / K; l[1] += loss(te, r => sig(dot(prior, r))) / K; l[2] += loss(te, r => r.old) / K; }
  const w = fit(rows, lam); console.log(`lam ${lam} held-out loss fitted ${l[0].toFixed(3)} prior ${l[1].toFixed(3)} old ${l[2].toFixed(3)}\n   `, F.map((k, i) => k + ' ' + w[i].toFixed(2)).join(', ')); }
console.log('prior', F.map((k, i) => k + ' ' + prior[i]).join(', '));
