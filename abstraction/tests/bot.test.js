// Run with: node --test "tests/*.test.js"
const test = require('node:test');
const assert = require('node:assert');
const G = require('../engine.js');
const B = require('../ai/board.js');
const { makeBot } = require('../ai/search.js');

let seed = 11;
const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
const look = s => G.positionKey(s) + '|' + JSON.stringify([s.score, G.resolveLinks(s).live.map(l => l.key).sort()]);

// Every way to end the turn according to engine.js, the slow and trusted way.
function engineTurns(s) {
  const out = new Set(), seen = new Set();
  const walk = st => {
    const key = JSON.stringify([st.players, st.moves, st.pieces]);
    if (seen.has(key)) return;
    seen.add(key);
    for (const a of G.legalActions(st)) {
      const x = G.apply(st, a, () => 0), y = G.apply(st, a, () => 0.999);
      const duel = x.events.some(e => e.type === 'duel');
      if (x.state.turn !== st.turn || x.state.winner) out.add(duel ? look(x.state) + ' or ' + look(y.state) : look(x.state));
      else walk(x.state);
    }
  };
  walk(s);
  return out;
}

const VARIANTS = [{}, { size: 8 }, { cutMode: 'shorter', walk: 'enemy-rough' }, { groundEdge: 0.25, movesPerTurn: 4, size: 10 },
  { sight: true, interference: 'friendly' }, { walk: 'held', restrict: false, cutMode: 'annihilate' }, { cutMode: null, walk: 'free', spawn: 'corner' }];

test('the bot sees exactly the turns the rules allow, under every rule set', () => {
  for (const rules of VARIANTS) {
    const board = B.makeBoard(Object.assign({}, G.DEFAULT_RULES, rules));
    let s = G.newGame(rules), checked = 0;
    for (let i = 0; i < 700 && !s.winner; i++) {
      if (i % 20 === 0) {
        const t = s.turn === 'blue' ? 0 : 1, P = [board.tileOf(s.players.blue), board.tileOf(s.players.red)];
        const list = board.turns(board.layoutOf(s.pieces), t, P[t], P[t ^ 1], s.moves), got = new Set();
        for (const turn of list) {
          const play = r => board.pathOf(turn).reduce((x, a) => { assert.equal(x.turn, s.turn); return G.apply(x, a, r).state; }, s);
          got.add(turn.kind === B.DUEL ? look(play(() => 0)) + ' or ' + look(play(() => 0.999)) : look(play(() => 0)));
        }
        assert.deepEqual([...got].sort(), [...engineTurns(s)].sort());
        checked++;
      }
      // Lean towards carrying pieces, so unusual arrangements come up.
      const acts = G.legalActions(s), handy = acts.filter(a => a.type === 'place' || a.type === 'pickup' || a.type === 'hop');
      const from = handy.length && rnd() < 0.4 ? handy : acts;
      s = G.apply(s, from[Math.floor(rnd() * from.length)], rnd).state;
    }
    assert.ok(checked > 3);
  }
});

test('the bot takes a point when it can, and never leaves an illegal move', () => {
  const s = G.newGame({ pointsToWin: 1 });
  s.players.blue = { row: 1, col: 9 };
  const end = makeBot(s.rules, {}, rnd).pick(s, 200).path().reduce((x, a) => G.apply(x, a).state, s);
  assert.equal(end.score.blue, 1);
  for (const leaf of ['guess', 'playout', 'mix']) {
    const bot = makeBot({}, { leaf }, rnd);
    let g = G.newGame();
    for (let i = 0; i < 40 && !g.winner; i++) for (const a of bot.pick(g, 60).path()) g = G.apply(g, a, rnd).state;
  }
});
