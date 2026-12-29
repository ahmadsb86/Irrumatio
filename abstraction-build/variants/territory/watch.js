// Sums up recorded games (plays nothing): land at every turn end.  [ONE=1] node variants/territory/watch.js [from] [to]
const G = require('./engine.js'), fs = require('node:fs'), path = require('node:path');
const [a = 0, b = 999] = process.argv.slice(2);
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/territory' + (process.env.ONE ? '-one' : '') + '-games.json')));
f.games.forEach((g, i) => {
  if (i < a || i > b) return;
  const s = G.newGame(f.rules), lead = [];
  let no = 1;
  for (const m of g.moves) { const [x, w] = Array.isArray(m) ? m : [m, 1]; G.apply(s, x, !!w); if (s.turnNo !== no) { no = s.turnNo; G.survey(s); lead.push(`${G.land[0]}-${G.land[1]}`); } }
  console.log(`game ${i}: ` + g.points.map(p => `${p.how}${p.team}@${p.turns}`).join(' ') + `  turns ${g.turns}\n   ` + lead.join(' '));
});
