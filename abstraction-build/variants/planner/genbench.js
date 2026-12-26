// Any engine, unchanged, with per-side searches inside it (see build2.js):  node genbench.js SOURCE OUT
const fs = require('node:fs'), at = f => __dirname + '/' + f, [src, out] = process.argv.slice(2);
let e = fs.readFileSync(src, 'utf8').replace(/\r\n/g, '\n');
const b = fs.readFileSync(at('build2.js'), 'utf8').replace(/\r\n/g, '\n'), embed = f => `(() => { const module = { exports: {} }; (function () {\n${fs.readFileSync(at(f), 'utf8')}\n})(); return module.exports; })()`;
const swap = (a, c) => { if (e.split(a).length !== 2) throw Error('not exactly once: ' + a); e = e.replace(a, () => c); };
swap('  const api = {', '  const inner = {');
swap("  if (typeof module !== 'undefined'", `
  const SEARCH = { core: ${embed('search-core.js')}, mine: ${embed('search-mine.js')} };
  const games = new WeakMap();
  let real = null, move = -1, unique = 1;
  function decide(s) {
    let g = games.get(s.R);
    if (!g) { const rnd = SEARCH.core.seeded((s.R.seed || 1) * 104729 + 7); games.set(s.R, g = s.R.bots.map(b => ({ v: b.v, bot: SEARCH[b.s || 'core'].makeBot(inner, Object.assign({}, s.R, { bots: null }), Object.assign({ opening: 6, jitter: 0.25 }, b.o), rnd) }))); }
    const t = g[s.turn], c = inner.clone(s), th = t.bot.think(c);
    th.upTo(t.v); move = th.best().a; real = String(inner.key(s));
  }
  const api = Object.assign({}, inner, { inner,
    key: s => { if (!s.R.bots) return inner.key(s); if (s.log) decide(s); return unique++; },
    legal: (s, out) => (s.R.bots && real === String(inner.key(s)) ? [move] : inner.legal(s, out)),
    guess: s => (s.R.bots ? 0.5 : inner.guess(s)) });
  if (typeof module !== 'undefined'`);
fs.writeFileSync(out, e);
