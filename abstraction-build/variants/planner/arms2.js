// Test bench on the farm:  node arms2.js SPEC.json OUT      SPEC: { arm: { games, a: {v,w,s,o}, b: {v,w,s,o}, rules } }
const fs = require('node:fs'), path = require('node:path'), { runGames } = require('../../tools/client.js'), { describe, winRate } = require('../../tools/card.js');
const [file, out] = process.argv.slice(2), arms = JSON.parse(fs.readFileSync(file)), jobs = [], cut = [], t = Date.now(), most = Math.max(...Object.values(arms).map(a => a.games));
for (const k in arms) cut.push(k); // arms take turns, so partial results say something about each
for (let i = 0; i < most; i++) for (const k of cut) { const m = arms[k]; if (i >= m.games) continue;
  jobs.push({ arm: k, rules: Object.assign({}, m.rules, { seed: 500 + (i >> 1), bots: i & 1 ? [m.b, m.a] : [m.a, m.b] }), a: {}, b: {}, visits: [1, 1], seed: 500 + (i >> 1), aIsRed: !!(i & 1), luck: m.luck || 0 }); }
runGames(path.join(__dirname, arms[cut[0]].engine || 'fengine.js'), jobs, process.argv[4] || 'planner').then(rs => {
  rs.forEach((r, i) => { r.rules = jobs[i].rules; r.arm = jobs[i].arm; });
  let text = `== ${out}, ${((Date.now() - t) / 60000).toFixed(1)} min\n`;
  for (const k of cut) { const g = rs.filter(r => r.arm === k && !r.error), w = winRate(g), red = r => (r.aIsRed ? 1 : 0), sum = f => g.reduce((x, r) => x + f(r), 0);
    text += `${k}: A wins ${(100 * w.p).toFixed(0)}% +-${(100 * w.margin).toFixed(0)} of ${g.length}, points ${sum(r => r.score[red(r)])}-${sum(r => r.score[1 - red(r)])}  ${JSON.stringify(arms[k])}\n  ${describe(g).join('\n  ')}\n`; }
  console.log(text); fs.appendFileSync(path.join(__dirname, 'results.txt'), text + '\n');
  fs.writeFileSync(path.join(__dirname, 'games-' + out + '.json'), JSON.stringify({ rules: {}, games: rs.filter(r => !r.error) }));
  process.exit(0);
});
