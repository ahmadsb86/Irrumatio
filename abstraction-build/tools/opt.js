// The same bot with changed options against the plain one:  node tools/opt.js NAME '{"explore":0.06}' games visits '{rules}'
const fs = require('node:fs'), path = require('node:path'), { runGames } = require('./client.js'), { winRate } = require('./card.js');
const [name, a, games = 24, visits = 500, rules = '{}'] = process.argv.slice(2), v = +visits;
const jobs = Array.from({ length: +games }, (_, i) => ({ rules: JSON.parse(rules), a: JSON.parse(a), b: {}, visits: [v, v], seed: 900 + (i >> 1), aIsRed: !!(i & 1) }));
runGames(path.join(__dirname, '../variants', name, 'engine.js'), jobs, name).then(rs => {
  const ok = rs.filter(r => !r.error), w = winRate(ok);
  const line = `${name} ${rules} options ${a} beat the plain bot: ${(100 * w.p).toFixed(0)}% +-${(100 * w.margin).toFixed(0)}, ${ok.length} games, ${v} futures`;
  console.log(line); fs.appendFileSync(path.join(__dirname, '../runs/cards.txt'), line + '\n\n'); process.exit(0);
});
