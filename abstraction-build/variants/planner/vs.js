// New brain against old through the shared farm:  node vs.js OUT games visits '{rules}' [newBrain=1] [oldBrain=0] ['{a options}'] [seed0]
const fs = require('node:fs'), path = require('node:path'), { runGames } = require('../../tools/client.js'), { describe, winRate } = require('../../tools/card.js');
const [out, games = 24, visits = 500, rules = '{}', x = 1, y = 0, opt = '{}', seed0 = 100] = process.argv.slice(2), R = JSON.parse(rules), v = +visits, t = Date.now();
const jobs = Array.from({ length: +games }, (_, i) => ({ rules: Object.assign({}, R, { brain: i & 1 ? [+y, +x] : [+x, +y] }), a: JSON.parse(opt), b: {}, visits: [v, v], seed: +seed0 + (i >> 1), aIsRed: !!(i & 1) }));
runGames(path.join(__dirname, 'engine.js'), jobs, 'planner').then(rs => {
  rs.forEach((r, i) => { r.rules = jobs[i].rules; });
  const ok = rs.filter(r => !r.error), w = winRate(ok), n = f => ok.reduce((k, r) => k + f(r), 0);
  const pts = ok.flatMap(r => r.points.map(p => (p.team === (r.aIsRed ? 1 : 0) ? 1 : 0)));
  const text = [`${out} brain ${x} vs ${y} ${rules} ${opt} ${ok.length} games ${v} visits, ${((Date.now() - t) / 60000).toFixed(1)} min: A wins ${(100 * w.p).toFixed(0)}% +-${(100 * w.margin).toFixed(0)}, points ${n(r => r.score[r.aIsRed ? 1 : 0])}-${n(r => r.score[r.aIsRed ? 0 : 1])}`, ...describe(ok)].join('\n');
  console.log(text);
  fs.appendFileSync(path.join(__dirname, 'results.txt'), text + '\n\n');
  fs.writeFileSync(path.join(__dirname, 'games-' + out + '.json'), JSON.stringify({ rules: R, games: ok }));
  process.exit(0);
});
