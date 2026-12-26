// One quick game on one core, printed:  node tools/one.js NAME visits '{rules}' [seed]   (only for checking bot sense)
const fs = require('node:fs'), path = require('node:path'), { playMatch } = require('./match.js'), { describe } = require('./card.js');
require('node:os').setPriority(19);
const [name, v = 300, rules = '{}', seed = 1] = process.argv.slice(2), R = JSON.parse(rules), G = require('../variants/' + name + '/engine.js');
const t = Date.now(), g = playMatch(G, { rules: R, a: {}, b: {}, visits: [+v, +v], seed: +seed, maxTurns: 150 });
fs.writeFileSync(path.join(__dirname, '../runs/' + name + '-one-games.json'), JSON.stringify({ rules: R, games: [g] }));
console.log(((Date.now() - t) / 1000).toFixed(0) + ' s\n' + describe([g]).join('\n'));
