// Does END rise with thinking?  node rootprobe.js ENGINE GAMES.json positions '{options}' visits,visits  (thinks about recorded positions, plays nothing)
const fs = require('node:fs'), path = require('node:path'); let G = require(path.resolve(process.argv[2])); const S = require('./search-mine.js');
const j = JSON.parse(fs.readFileSync(process.argv[3])), want = +process.argv[4], o = JSON.parse(process.argv[5] || '{}'), at = (process.argv[6] || '200,600,2500').split(',').map(Number);
if (process.argv[7]) { const X = G, w = X.listOf[process.argv[7]]; G = Object.assign({}, X.inner, { guess: s => X.guessWith(w, s) }); }
const all = [];
for (const g of j.games) { const R = Object.assign({}, g.rules || j.rules); delete R.bots; const s = G.newGame(R); for (const m of g.moves) { const [a, w] = Array.isArray(m) ? m : [m, 1]; if (s.left >= 2) all.push([G.clone(s), R]); G.apply(s, a, !!w); if (s.winner >= 0) break; } }
const step = all.length / want, tot = at.map(() => ({ end: 0, share: 0, gap: 0, over: 0, depth: 0 }));
for (let i = 0; i < want; i++) {
  const [s, R] = all[Math.floor((i + 0.5) * step)], bot = S.makeBot(G, R, o, S.seeded(i + 1)), th = bot.think(s), sg = s.turn ? -1 : 1;
  at.forEach((v, k) => { th.upTo(v); const e = th.top.kids.find(x => x.a === G.END), b = th.best(), sum = th.top.kids.reduce((t, x) => t + x.n, 0), alt = Math.max(...th.top.kids.filter(x => x !== e).map(x => sg * x.q)), T = tot[k];
    if (b === e) T.end++; T.share += e.n / sum; T.gap += sg * e.q - alt; T.depth += th.depth(); T.over += sg * (b.q - 0.5) - sg * (th.top.first - 0.5); });
}
console.log(path.basename(path.dirname(path.resolve(process.argv[2]))), JSON.stringify(o), want, 'positions of', all.length);
at.forEach((v, k) => { const T = tot[k]; console.log(`  ${String(v).padStart(5)} futures: END chosen ${T.end}, END's share of tries ${(100 * T.share / want).toFixed(1)}%, END minus best other ${(T.gap / want).toFixed(3)}, chosen value minus first guess ${(T.over / want).toFixed(3)}, depth ${(T.depth / want).toFixed(1)}`); });
