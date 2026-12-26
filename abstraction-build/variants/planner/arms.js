// Several comparisons in one farm request:  node arms.js arms.json OUT visits
// arms.json: { name: { games, brains:[a,b], rules, a, b, times:[1,1] } }
const fs = require('node:fs'), path = require('node:path'), { runGames } = require('../../tools/client.js'), { describe, winRate } = require('../../tools/card.js');
const [file, out, visits = 400] = process.argv.slice(2), arms = JSON.parse(fs.readFileSync(file)), jobs = [], cut = [], t = Date.now();
for (const name in arms) {
  const m = arms[name], [x, y] = m.brains || [1, 1], v = (m.times || [1, 1]).map(k => k * visits);
  cut.push([name, jobs.length, m.games]);
  for (let i = 0; i < m.games; i++) jobs.push({ rules: Object.assign({}, m.rules, { brain: i & 1 ? [y, x] : [x, y] }), a: m.a || {}, b: m.b || {}, visits: v, seed: 300 + (i >> 1), aIsRed: !!(i & 1) });
}
runGames(path.join(__dirname, 'engine.js'), jobs, 'planner').then(rs => {
  let text = `== ${out}, ${visits} visits, ${((Date.now() - t) / 60000).toFixed(1)} min\n`;
  rs.forEach((r, i) => { r.rules = jobs[i].rules; });
  for (const [name, from, n] of cut) {
    const g = rs.slice(from, from + n).filter(r => !r.error), w = winRate(g), red = r => (r.aIsRed ? 1 : 0), sum = f => g.reduce((k, r) => k + f(r), 0);
    text += `${name}: A wins ${(100 * w.p).toFixed(0)}% +-${(100 * w.margin).toFixed(0)} of ${g.length}, points ${sum(r => r.score[red(r)])}-${sum(r => r.score[1 - red(r)])}\n  ${describe(g).join('\n  ')}\n`;
    fs.writeFileSync(path.join(__dirname, `games-${out}-${name}.json`), JSON.stringify({ rules: arms[name].rules || {}, games: g }));
  }
  console.log(text);
  fs.appendFileSync(path.join(__dirname, 'results.txt'), text + '\n');
  process.exit(0);
});
