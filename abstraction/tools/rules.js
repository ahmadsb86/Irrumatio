// Same bots, different rules: node (through gentle.ps1) tools/rules.js GAMES VISITS '{"groundEdge":0.25}' ...
// The stronger bot has twice the thinking, so its win rate shows how much skill still counts.
const { runAll, pairing, score, pct } = require('./arena.js');
const { describe } = require('./depth.js');
const [games, visits, ...variants] = process.argv.slice(2);
(async () => {
  const all = await runAll(variants.flatMap((v, i) => pairing(JSON.parse(v), { visits: +visits }, { visits: visits / 2 }, +games, 101 + i, v)));
  for (const v of variants) {
    const g = all.filter(r => r.group === v), s = score(g), decided = g.filter(r => r.winner);
    console.log(v, 'double thinking wins', pct(s.p), '+-' + pct(s.margin), 'of finished', pct(s.wins / (decided.length || 1)), describe(g));
  }
})();
