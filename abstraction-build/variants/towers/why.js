// What the bot thinks at the start of a turn of the last watched game:  node variants/towers/why.js turn visits  (one position, one core)
const fs = require('node:fs'), path = require('node:path'), G = require('./engine.js'), { makeBot, seeded } = require('../../core/search.js');
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/towers-one-games.json'))), s = G.newGame(f.rules), N = '^>v<', at = +process.argv[2];
for (const m of f.games[0].moves) { if (s.turnNo >= at) break; const [x, w] = Array.isArray(m) ? m : [m, 1]; G.apply(s, x, !!w); }
const b = makeBot(G, f.rules, {}, seeded(3)), S = b.think(s);
S.upTo(+process.argv[3] || 600);
const say = k => G.ACTION_NAMES[k.a >> 2] + (k.a === G.END ? '' : N[k.a & 3]) + ' n' + k.n + ' q' + k.q.toFixed(4);
console.log('turn', s.turn, 'guess', G.guess(s).toFixed(3), S.top.kids.map(say).join('  '));
let x = S.top, p = G.clone(s);
for (let i = 0; i < 10 && x.kids; i++) { const k = x.kids.reduce((a, c) => (c.n > a.n ? c : a)); console.log(say(k)); x = k.win || k.lose; }
for (const a of (process.argv[4] || '').split(',').filter(Boolean)) { if (!G.legal(p).includes(+a)) console.log('illegal', a); G.apply(p, +a, true); console.log(G.ACTION_NAMES[a >> 2] + N[a & 3], 'guess', G.guess(p).toFixed(4), 'turn', p.turn); }
