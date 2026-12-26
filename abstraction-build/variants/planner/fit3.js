// Fits weights to teach.js targets:  node fit3.js PRIOR lam FILE...
const fs = require('node:fs'), X = require('./fengine.js'), F = X.FEATURES, prior = X.listOf[process.argv[2]], lam = +process.argv[3], rows = process.argv.slice(4).flatMap(f => fs.readFileSync(f, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)));
const n = F.length, sig = z => 1 / (1 + Math.exp(-z)), dot = (w, r) => r.f.reduce((t, x, i) => t + x * w[i], 0), ent = (y, q) => -(y * Math.log(q) + (1 - y) * Math.log(1 - q)), cl = q => Math.min(0.999, Math.max(0.001, q));
const err = (rs, p) => rs.reduce((t, r) => t + ent(r.y, cl(p(r))) - ent(r.y, r.y), 0) / rs.length;
function fit(rs) { const w = prior.slice(), sd = F.map((_, i) => rs.reduce((t, r) => t + r.f[i] ** 2, 0) / rs.length || 1);
  for (let it = 0; it < 3000; it++) { const g = new Float64Array(n); for (const r of rs) { const e = r.y - sig(dot(w, r)); for (let i = 0; i < n; i++) g[i] += e * r.f[i]; } for (let i = 0; i < n; i++) w[i] += (g[i] / rs.length - lam * (w[i] - prior[i]) * sd[i]) / sd[i] * 0.3; } return w; }
let a = 0, b = 0; for (let k = 0; k < 5; k++) { const te = rows.filter((_, i) => i % 5 === k), w = fit(rows.filter((_, i) => i % 5 !== k)); a += err(te, r => sig(dot(w, r))) / 5; b += err(te, r => sig(dot(prior, r))) / 5; }
console.log(rows.length, 'positions; distance from deep thought, held out: fitted', a.toFixed(4), 'prior', b.toFixed(4), 'old guess', err(rows, r => r.old).toFixed(4));
const w = fit(rows), o = {}; F.forEach((k, i) => { o[k] = +w[i].toFixed(2); }); console.log(JSON.stringify(o));
