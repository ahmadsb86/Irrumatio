// One comparison only, printed when done:  node tools/arm.js NAME arm games visits '{rules}'
const fs = require('node:fs'), path = require('node:path'), { card } = require('./card.js');
const [name, arm, games = 24, visits = 500, rules = '{}'] = process.argv.slice(2);
card(path.join(__dirname, '../variants', name, 'engine.js'), +games, +visits, JSON.parse(rules), [arm], name).then(r => {
  const line = `${name} ${rules} ${arm}: ${(100 * r[arm].p).toFixed(0)}% +-${(100 * r[arm].margin).toFixed(0)}, ${r[arm].results.length} games, ${visits} futures`;
  console.log(line); fs.appendFileSync(path.join(__dirname, '../runs/cards.txt'), line + '\n\n'); process.exit(0);
});
