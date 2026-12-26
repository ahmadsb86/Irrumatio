// Time per guess over positions replayed from a recorded game set:  node bench.js FILE
const fs = require('node:fs'), G = require('./engine.js'), j = JSON.parse(fs.readFileSync(process.argv[2])), at = [];
for (const g of j.games) { const s = G.newGame(g.rules || j.rules); for (const m of g.moves) { const [a, w] = Array.isArray(m) ? m : [m, 1]; if (at.length < 1500) at.push(G.clone(s)); G.apply(s, a, !!w); } }
const time = (n, f) => { for (let k = 0; k < 3; k++) at.forEach(f); const t = process.hrtime.bigint(); for (let k = 0; k < 6; k++) at.forEach(f); console.log(n, (Number(process.hrtime.bigint() - t) / 6 / at.length / 1000).toFixed(1), 'us'); };
time('old guess', G.guessOld); time('features', G.features); time('distance x2', s => { G.distance(s, 0); G.distance(s, 1); }); time('reach2 x2', s => { G.reach2(s, 0); G.reach2(s, 1); });
time('key', G.key); time('legalAll', s => G.legalAll(s));
const sp = G.newGame(j.rules); time('copy', s => G.copy(sp, s));
let h = 0; for (const s of at) h += Math.round(1000 * Array.from(G.features(s)).reduce((a, b, i) => a + b * (i + 1), 0)); console.log('checksum', h);
