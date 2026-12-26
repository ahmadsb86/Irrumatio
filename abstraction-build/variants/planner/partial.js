// Reads a request still being played (read only) and saves its finished games:  node partial.js PREFIX OUT
const fs = require('node:fs'), d = __dirname + '/../../runs/queue/', f = fs.readdirSync(d).find(x => x.startsWith(process.argv[2]) && x.endsWith('.json'));
const q = JSON.parse(fs.readFileSync(d + f)), rs = fs.readFileSync(d + f + 'l', 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)).filter(r => !r.error);
for (const r of rs) r.rules = q.jobs[r.i].rules;
fs.writeFileSync(process.argv[3], JSON.stringify({ rules: {}, games: rs }));
const w = rs.filter(r => r.aWon).length, red = r => (r.aIsRed ? 1 : 0);
console.log(rs.length, 'games, A won', w, 'B won', rs.filter(r => r.aWon === false).length, 'open', rs.filter(r => r.aWon === null).length, 'turns', Math.round(rs.reduce((t, r) => t + r.turns, 0) / rs.length),
  'points A-B', rs.flatMap(r => r.points).reduce((o, p) => { o[p.how] = (o[p.how] || 0) + 1; return o; }, {}), rs.reduce((t, r) => t + r.score[red(r)], 0), rs.reduce((t, r) => t + r.score[1 - red(r)], 0));
