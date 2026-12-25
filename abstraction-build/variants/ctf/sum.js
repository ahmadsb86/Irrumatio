// Quick facts from the recorded mirror games: how long nobody acts, how points come about.
const f = JSON.parse(require('fs').readFileSync(__dirname + '/../../runs/ctf-games.json')), G = require('./engine.js');
let idle = 0, turns = 0, stolenSame = 0, pts = 0, swings = 0; const lens = [];
for (const g of f.games) {
  const s = G.newGame(f.rules); s.log = []; let acted = 0, last = -1, sw = 0;
  for (const m of g.moves) {
    const [a, w] = Array.isArray(m) ? m : [m, 1], no = s.turnNo;
    if (a !== G.END) acted++;
    G.apply(s, a, !!w);
    if (s.turnNo !== no) { turns++; if (!acted) idle++; acted = 0; }
    for (const e of s.log.splice(0)) { if (e.type === 'steal') { if (last >= 0 && last !== e.team) sw++; last = e.team; } if (e.type === 'point') { pts++; if (sw) swings++; sw = 0; last = -1; lens.push(e.how); } }
  }
}
console.log(`turns with no action ${(100 * idle / turns).toFixed(0)}%, points in which both sides stole ${(100 * swings / pts).toFixed(0)}%`);
