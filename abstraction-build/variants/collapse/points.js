// First-move and score numbers from the recorded games.
const { games } = JSON.parse(require('fs').readFileSync(__dirname + '/../../runs/collapse-games.json'));
const f = [0, 0], l = [0, 0], sc = {};
for (const g of games) { sc[g.score.join('-')] = (sc[g.score.join('-')] || 0) + 1; g.points.forEach((p, i) => { const k = i ? l : f; k[0] += i ? p.starter : p.team === 0; k[1]++; }); }
console.log('blue wins first point', (f[0] / f[1]).toFixed(2), ' later points won by starter', (l[0] / l[1]).toFixed(2), JSON.stringify(sc));
