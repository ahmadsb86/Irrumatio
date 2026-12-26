// Makes fengine.js, the test bench for frontier: fbase.js (untouched rules), plan2.js (the new guess), weights2.json
// ({ name: { feature: weight } }) and the searches. With rules.bots = [{ v, w, s, o }, ...] each side is played by its own
// search (s: 'core' or 'mine'), guess (w: 'old' or a name in weights2.json), futures (v) and options (o), inside the engine:
// the farm's own search is then asked for one future and offered only the move already chosen. Nothing outside this folder changes.
const fs = require('node:fs'), at = f => __dirname + '/' + f, read = f => fs.readFileSync(at(f), 'utf8').replace(/\r\n/g, '\n');
let e = read('fbase.js');
const swap = (a, b) => { if (e.split(a).length !== 2) throw Error('not exactly once: ' + a); e = e.replace(a, () => b); };
const embed = f => `(() => { const module = { exports: {} }; (function () {\n${read(f)}\n})(); return module.exports; })()`;
swap("  // A number that is the same only for the same position", read('plan2.js') + `
  const WEIGHTS = ${fs.existsSync(at('weights2.json')) ? read('weights2.json') : '{}'};
  const listOf = {}; for (const k in WEIGHTS) listOf[k] = FEATURES.map(x => WEIGHTS[k][x] || 0);
  function guessWith(w, s) { const f = features(s); let z = 0; for (let i = 0; i < f.length; i++) z += w[i] * f[i]; return 1 / (1 + Math.exp(-z)); }

  // A number that is the same only for the same position`);
swap("  const api = {", "  const inner = {");
swap("  if (typeof module !== 'undefined'", `
  const SEARCH = { core: ${embed('search-core.js')}, mine: ${fs.existsSync(at('search-mine.js')) ? embed('search-mine.js') : 'null'} };
  const games = new WeakMap();
  let real = null, move = -1, unique = 1;
  function decide(s) {
    let g = games.get(s.R);
    if (!g) {
      const rnd = SEARCH.core.seeded((s.R.seed || 1) * 104729 + 7);
      games.set(s.R, g = s.R.bots.map(b => ({ v: b.v, bot: SEARCH[b.s || 'core'].makeBot(b.w === 'old' ? inner : Object.assign({}, inner, { guess: x => guessWith(listOf[b.w], x) }), Object.assign({}, s.R, { bots: null }), Object.assign({ opening: 6, jitter: 0.25 }, b.o), rnd) })));
    }
    const t = g[s.turn], c = clone(s), th = t.bot.think(c); // no log on the copy
    th.upTo(t.v);
    move = th.best().a;
    real = String(inner.key(s));
  }
  const PARTS = { arrival: s => { survey(s); arrival(s, 0); arrival(s, 1); }, shelter: s => { survey(s); sheltered(s); }, spread: s => { survey(s); spread(s); }, weakest: s => { survey(s); weakest(s, 0); weakest(s, 1); } };
  const api = Object.assign({}, inner, { PARTS, features, FEATURES, WEIGHTS, SEARCH, guessWith, listOf, inner,
    key: s => { if (!s.R.bots) return inner.key(s); if (s.log) decide(s); return unique++; },
    legal: (s, out) => (s.R.bots && real === String(inner.key(s)) ? [move] : legal(s, out)),
    guess: s => (s.R.bots ? 0.5 : guess(s)) });
  if (typeof module !== 'undefined'`);
fs.writeFileSync(at('fengine.js'), e);
