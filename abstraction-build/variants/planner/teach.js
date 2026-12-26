// Deep thoughts about recorded positions, as targets for the guess:  node teach.js OUT weights futures positions mix GAMES.json ...   (one core, plays nothing)
const fs = require('node:fs'), X = require('./fengine.js'), G = X.inner, S = require('./search-mine.js');
const [out, w, v, want, mix, ...files] = process.argv.slice(2), bot = Object.assign({}, G, { guess: s => X.guessWith(X.listOf[w], s) }), all = [], rnd = S.seeded(9);
for (const f of files) for (const g of JSON.parse(fs.readFileSync(f)).games) { const R = Object.assign({}, g.rules); delete R.bots; const s = G.newGame(R), m0 = []; for (const m of g.moves) { const [a, won] = Array.isArray(m) ? m : [m, 1]; m0.push(m); if (rnd() < 0.3) all.push([G.clone(s), R]); G.apply(s, a, !!won); if (s.winner >= 0) break; } }
const n = Math.min(+want, all.length), rows = []; fs.writeFileSync(out, '');
for (let i = 0; i < n; i++) { const k = i + Math.floor(rnd() * (all.length - i)); [all[i], all[k]] = [all[k], all[i]]; const [s, R] = all[i];
  const b = S.makeBot(bot, R, { mix: +mix }, rnd), th = b.think(s); th.upTo(+v); const e = th.best(), q = e.q, sc = s.score, P = s.R.pointsToWin;
  const M = (x, y) => (x >= P ? 1 : y >= P ? 0 : (M(x + 1, y) + M(x, y + 1)) / 2), hi = M(sc[0] + 1, sc[1]), lo = M(sc[0], sc[1] + 1);
  fs.appendFileSync(out, JSON.stringify({ f: Array.from(X.features(s)).map(x => +x.toFixed(4)), old: +G.guess(s).toFixed(4), y: +Math.min(0.99, Math.max(0.01, (q - lo) / (hi - lo))).toFixed(4), left: s.left }) + '\n'); }
