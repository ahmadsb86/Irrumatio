// Writes tests/teleport_cases.json: random games of placing and moving pieces, with
// the links the original 2D engine (abstraction/engine.js) finds after each move.
// TeleportTests replays them in the game. Run: node tests/make_teleport_cases.js
const fs = require('fs'), path = require('path');
const Grid = require('../abstraction/engine.js');
let seed = 12345;
const random = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; };
const cases = [];
for (let game = 0; game < 40; game++) {
  const size = 5 + random(5), count = 5 + random(8);
  const s = { rules: Object.assign({}, Grid.DEFAULT_RULES, { size }), pieces: [], moveCounter: 0 };
  const moves = [], used = new Set();
  const freeTile = () => { for (;;) { const r = random(size), c = random(size); if (!used.has(r + ',' + c)) return [r, c]; } };
  for (let i = 0; i < count; i++) {
    const p = { id: i + 1, team: random(2) ? 'red' : 'blue', type: ['cross', 'ortho', 'zone'][random(3)],
      row: 1000 + 37 * i, col: -5000 - 101 * i, stamp: 0, heldBy: 'off', slide: null };
    s.pieces.push(p);
  }
  for (let m = 0; m < count + 25; m++) {
    const p = m < count ? s.pieces[m] : s.pieces[random(count)];
    const fresh = p.stamp === 0, back = !fresh && random(6) === 0;
    let to = back ? [p.row, p.col] : freeTile();
    if (!fresh && !back && random(2)) { // often along a line, to exercise slides
      const [dr, dc] = [[0, 1], [1, 0], [1, 1], [1, -1]][random(4)], k = random(2) ? 1 : -1;
      const r = p.row + dr * k, c = p.col + dc * k;
      if (r >= 0 && c >= 0 && r < size && c < size && !used.has(r + ',' + c)) to = [r, c];
    }
    if (!fresh) used.delete(p.row + ',' + p.col);
    p.heldBy = p.team;
    Grid.putDown(s, p, to[0], to[1]);
    if (fresh) p.slide = null; // its made-up starting tile lies on nobody's line
    used.add(to[0] + ',' + to[1]);
    const links = Grid.resolveLinks(s), keys = ls => ls.map(l => l.key).sort();
    moves.push({ id: p.id, kind: p.type, team: p.team === 'blue' ? 0 : 1, row: to[0], col: to[1],
      live: keys(links.live), cut: keys(links.cut) });
  }
  cases.push(moves);
}
fs.writeFileSync(path.join(__dirname, 'teleport_cases.json'), JSON.stringify(cases));
const all = cases.flat();
console.log(cases.length + ' games, ' + all.length + ' moves, ' + all.filter(m => m.cut.length).length + ' with a cut link');
