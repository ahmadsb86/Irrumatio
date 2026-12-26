// Writes the finished frontier engine: fbase.js (rules) with plan2.js as its guess and one set of weights.  node final2.js WEIGHTS OUT
const fs = require('node:fs'), at = f => __dirname + '/' + f, read = f => fs.readFileSync(at(f), 'utf8').replace(/\r\n/g, '\n');
const [name, out] = process.argv.slice(2), W = JSON.parse(read('weights2.json'))[name];
let e = read('fbase.js');
const a = e.indexOf('  const TUNE = {'), b = e.indexOf('  // A number that is the same only for the same position');
e = e.slice(0, a) + read('plan2.js') + `
  const TUNE = { ${read('plan2.js').match(/FEATURES = \[(.*?)\]/)[1].replace(/'/g, '').split(', ').map(k => `${k}: ${W[k] || 0}`).join(', ')} };
  const weights = FEATURES.map(k => TUNE[k]);
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const f = features(s);
    let z = 0;
    for (let i = 0; i < f.length; i++) z += weights[i] * f[i];
    return 1 / (1 + Math.exp(-z));
  }

` + e.slice(b);
e = e.replace('ACTION_NAMES, TUNE,', 'ACTION_NAMES, TUNE, features, FEATURES,');
fs.writeFileSync(out, e);
