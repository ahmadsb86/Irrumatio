// Quick sanity check of an engine by random play. Run it after every rule change, before any card:
//   node tools/check.js variants/NAME/engine.js ['{"rule":1}']
// It catches the mistakes that quietly ruin a search: state missing from copy() or key(), broken positions.
const path = require('node:path'), { seeded } = require('../core/search.js');
const G = require(path.resolve(process.argv[2])), rules = JSON.parse(process.argv[3] || '{}'), rnd = seeded(5);
const SKIP = new Set(['R', 'g', 'log']);
const full = s => JSON.stringify(Object.keys(s).filter(k => !SKIP.has(k)).sort().map(k => [k, ArrayBuffer.isView(s[k]) ? Array.from(s[k]) : s[k]]));
const spare = G.newGame(rules), byKey = new Map(), fail = m => { console.log('FAILED: ' + m); process.exit(1); };
let states = 0, games = 0;
for (; states < 60000; games++) {
  const s = G.newGame(rules);
  while (s.winner < 0 && s.turnNo < 300) {
    const list = G.legal(s);
    if (!list.length || !list.includes(G.END)) fail('no legal action, or END missing (the bot needs at least one legal action)');
    const a = list[Math.floor(rnd() * list.length)], p = G.chance(s, a);
    if (!(p === -1 || (p >= 0 && p <= 1))) fail('chance() gave ' + p);
    const won = p < 0 || p >= 1 || (p > 0 && rnd() < p);
    const before = full(s), c = G.clone(s);
    G.apply(G.copy(spare, s), a, won);
    if (full(s) !== before) fail('changing a copy() changed the original');
    G.apply(c, a, won);
    if (full(s) !== before) fail('changing a clone() changed the original');
    G.apply(s, a, won);
    states++;
    if (full(s) !== full(spare)) fail('copy() loses something:\n' + full(s) + '\n' + full(spare));
    if (full(s) !== full(c)) fail('clone() loses something');
    if (s.winner >= 0) break;
    const v = G.guess(s);
    if (!(v >= 0 && v <= 1)) fail('guess() gave ' + v);
    for (const t of [0, 1]) if (!s.kind[s.pos[t]]) fail('a player stands on nothing');
    if (s.pos[0] === s.pos[1]) fail('both players on one tile');
    const k = G.key(s), f = full(s);
    if (byKey.has(k) && byKey.get(k) !== f) fail('two positions share a key(), so something is missing from it:\n' + byKey.get(k) + '\n' + f);
    byKey.set(k, f);
  }
  if (byKey.size > 150000) byKey.clear();
}
console.log(`ok: ${states} random actions over ${games} games`);
