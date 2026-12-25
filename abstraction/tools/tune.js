// Compares bot settings: node tools/tune.js GAMES 'A options' 'B options' ['C options' ...]
// The first is the baseline that every other one plays.
const { runAll, pairing, score, pct } = require('./arena.js');
const [games, base, ...rest] = process.argv.slice(2);
(async () => {
  const jobs = rest.flatMap((o, i) => pairing({}, JSON.parse(o), JSON.parse(base), +games, 5000 * i + 1, o));
  const t = Date.now(), all = await runAll(jobs);
  for (const o of rest) {
    const s = score(all.filter(r => r.group === o));
    console.log(o.padEnd(60), 'wins', pct(s.p), '±' + pct(s.margin), 'draws', s.draws, 'points', pct(s.points));
  }
  console.log(((Date.now() - t) / 1000).toFixed(0) + 's');
})();
