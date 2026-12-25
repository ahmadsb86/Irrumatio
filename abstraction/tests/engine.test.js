// Run with: node --test abstraction/tests/
const test = require('node:test');
const assert = require('node:assert');
const G = require('../engine.js');

const WIN = () => 0, LOSE = () => 0.99;
const piece = (id, team, type, row, col, stamp = 0) =>
  ({ id, team, type, row, col, stamp, heldBy: null, slide: null });
function board(pieces, blue, red, rules) {
  const s = G.newGame(rules);
  s.pieces = pieces;
  s.moveCounter = Math.max(0, ...pieces.map(p => p.stamp));
  if (blue) s.players.blue = { row: blue[0], col: blue[1] };
  if (red) s.players.red = { row: red[0], col: red[1] };
  return s;
}
const run = (s, actions, rnd) => actions.reduce((x, a) => G.apply(x, a, rnd).state, s);
const step = dir => ({ type: 'step', dir });
const has = (s, type) => G.legalActions(s).some(a => a.type === type);
const live = s => G.resolveLinks(s).live.map(l => l.key).sort();

test('setup is the same for both sides after a half turn', () => {
  for (const size of [8, 10, 12, 14]) {
    const s = G.newGame({ size });
    for (const p of s.pieces.filter(p => p.team === 'red')) {
      const q = G.pieceAt(s, size - 1 - p.row, size - 1 - p.col);
      assert.ok(q && q.team === 'blue' && q.type === p.type);
    }
  }
});

test('ground your team does not hold costs two moves; free walking is still an option', () => {
  const s = board([piece(1, 'blue', 'ortho', 9, 5)], [9, 5]);
  assert.equal(G.apply(s, step('up')).state.moves, 2);
  const off = run(s, [step('up'), step('left')]);
  assert.equal(off.moves, 0);
  assert.ok(!has(board([], [9, 5], null, { movesPerTurn: 1 }), 'step'));
  assert.ok(has(board([], [9, 5], null, { movesPerTurn: 1, walk: 'free' }), 'step'));
});

test('three moves a turn, only orthogonal, then the turn must be ended', () => {
  let s = run(G.newGame(), [step('up'), step('up'), step('left')]);
  assert.equal(s.moves, 0);
  assert.ok(!has(s, 'step'));
  assert.throws(() => G.apply(s, step('up')));
  s = G.apply(s, { type: 'end' }).state;
  assert.equal(s.turn, 'red');
  assert.equal(s.moves, 3);
});

test('a piece can only be picked up from the tile you stand on, and only your own', () => {
  const ps = [piece(1, 'blue', 'ortho', 5, 5), piece(2, 'red', 'ortho', 5, 7)];
  assert.ok(!has(board(ps, [5, 4]), 'pickup'));
  assert.ok(has(board(ps, [5, 5]), 'pickup'));
  assert.ok(!has(board(ps, [5, 7]), 'pickup'));
});

test('placing costs a move, needs a held empty tile, and never the goal row', () => {
  const ps = () => [piece(1, 'blue', 'ortho', 5, 5), piece(2, 'blue', 'zone', 5, 6)];
  let s = run(board(ps(), [5, 6]), [{ type: 'pickup' }, step('right')]);
  assert.ok(has(s, 'place'));                         // row 5 is held by the ortho
  s = G.apply(s, { type: 'place' }).state;
  assert.equal(s.moves, 1);
  s = run(board(ps(), [5, 6]), [{ type: 'pickup' }, step('up')]);
  assert.ok(!has(s, 'place'));                        // (4,6) is not held
  const near = board([piece(1, 'blue', 'ortho', 1, 5), piece(2, 'blue', 'zone', 1, 6)], [1, 6]);
  assert.ok(!G.canPlaceAt(near, near.pieces[1], 0, 5));
  assert.ok(G.canPlaceAt(near, near.pieces[1], 2, 5));
});

test('putting a piece back where it was is free and renews nothing', () => {
  const s0 = board([piece(1, 'blue', 'zone', 5, 5, 3)], [5, 5]);
  const s = run(s0, [{ type: 'pickup' }, { type: 'place' }]);
  assert.equal(s.moves, 3);
  assert.equal(s.pieces[0].stamp, 3);
});

test('linked pieces teleport both ways for one move; enemies cannot use them', () => {
  const ps = [piece(1, 'blue', 'ortho', 9, 5), piece(2, 'blue', 'zone', 2, 5)];
  let s = G.apply(board(ps, [9, 5]), { type: 'hop', to: 2 }).state;
  assert.deepEqual(s.players.blue, { row: 2, col: 5 });
  assert.equal(s.moves, 2);
  s = G.apply(s, { type: 'hop', to: 1 }).state;
  assert.deepEqual(s.players.blue, { row: 9, col: 5 });
  const r = board(ps, [11, 11], [9, 5]);
  r.turn = 'red';
  assert.ok(!has(r, 'hop'));
});

test('any piece standing on a line blocks it; a carried piece does not', () => {
  const ps = [piece(1, 'blue', 'ortho', 9, 5), piece(2, 'blue', 'zone', 2, 5), piece(3, 'red', 'zone', 5, 5)];
  const s = board(ps);
  assert.deepEqual(live(s), []);
  s.pieces[2].heldBy = 'red';
  assert.deepEqual(live(s), ['1-2']);
});

const crossing = (blueStamp, redStamp, rules) => board([
  piece(1, 'blue', 'ortho', 9, 5, blueStamp), piece(2, 'blue', 'zone', 2, 5),
  piece(3, 'red', 'ortho', 5, 2, redStamp), piece(4, 'red', 'zone', 5, 10)], null, null, rules);

test('cut modes', () => {
  assert.deepEqual(live(crossing(1, 2)), ['3-4']);
  assert.deepEqual(live(crossing(2, 1)), ['1-2']);
  assert.deepEqual(live(crossing(1, 2, { cutMode: 'block' })), ['1-2']);
  assert.deepEqual(live(crossing(1, 2, { cutMode: 'shorter' })), ['1-2']);
  assert.deepEqual(live(crossing(1, 2, { cutMode: 'annihilate' })), []);
  assert.deepEqual(live(crossing(1, 2, { cutMode: null })), ['1-2', '3-4']);
});

test('a cut link comes back when its cutter is itself cut', () => {
  const s = crossing(1, 2);
  s.pieces.push(piece(5, 'blue', 'ortho', 8, 7, 3), piece(6, 'blue', 'zone', 3, 7));
  assert.deepEqual(live(s), ['1-2', '5-6']);
});

test('sliding a piece along its own link does not make that link new', () => {
  const s = crossing(1, 2);
  s.players.blue = { row: 2, col: 5 };
  const after = run(s, [{ type: 'pickup' }, step('up'), { type: 'place' }]);
  assert.ok(live(after).includes('3-4'));
  assert.ok(!live(after).includes('1-2'));
});

test('duels: the loser goes home, the turn ends, a carried piece stays in hand', () => {
  const s = board([piece(1, 'red', 'zone', 5, 6)], [5, 5], [5, 6]);
  s.pieces[0].heldBy = 'red';
  const won = G.apply(s, step('right'), WIN);
  assert.equal(won.events[0].winner, 'blue');
  assert.deepEqual(won.state.players, { blue: { row: 5, col: 6 }, red: G.spawnTile(s.rules, 'red') });
  assert.equal(won.state.turn, 'red');
  assert.equal(G.carried(won.state, 'red').id, 1);
  const lost = G.apply(s, step('right'), LOSE).state;
  assert.deepEqual(lost.players, { blue: G.spawnTile(s.rules, 'blue'), red: { row: 5, col: 6 } });
  assert.equal(lost.turn, 'red');
});

test('scoring: a point, both home, pieces stay, the scored-on player starts', () => {
  const s = board([piece(1, 'blue', 'zone', 4, 4)], [1, 5], [6, 6]);
  const { state } = G.apply(s, step('up'));
  assert.equal(state.score.blue, 1);
  assert.deepEqual(state.players, { blue: G.spawnTile(s.rules, 'blue'), red: G.spawnTile(s.rules, 'red') });
  assert.equal(state.turn, 'red');
  assert.equal(state.pieces[0].row, 4);
});

test('a defender on the goal tile must be beaten in a duel first', () => {
  const s = board([], [1, 0], [0, 0]);
  assert.equal(G.apply(s, step('up'), WIN).state.score.blue, 1);
  assert.equal(G.apply(s, step('up'), LOSE).state.score.blue, 0);
});

test('reaching the target ends the game', () => {
  const s = board([], [1, 5], [6, 6], { pointsToWin: 1 });
  const { state, events } = G.apply(s, step('up'));
  assert.equal(state.winner, 'blue');
  assert.equal(events.at(-1).type, 'win');
  assert.deepEqual(G.legalActions(state), []);
});

test('the third time a position comes up, both go home and nobody scores', () => {
  const s0 = board([], [6, 5], [5, 5]);
  const both = s => run(s, [{ type: 'end' }, { type: 'end' }]);
  const s = both(both(s0)); // blue to move here: the start itself was never counted
  assert.deepEqual(s.players, s0.players);
  const { state, events } = G.apply(G.apply(s, { type: 'end' }).state, { type: 'end' });
  const homes = { blue: G.spawnTile(s.rules, 'blue'), red: G.spawnTile(s.rules, 'red') };
  assert.ok(events.some(e => e.type === 'repeat') || state.players.blue.row === homes.blue.row);
  assert.deepEqual(state.players, homes);
  assert.deepEqual(state.score, { blue: 0, red: 0 });
  const off = both(both(both(both(board([], [6, 5], [5, 5], { repeatLimit: 0 })))));
  assert.deepEqual(off.players, s0.players);
});

test('ground edge: the only holder of the tile gets better duel odds', () => {
  const mine = board([piece(1, 'blue', 'zone', 5, 6)], [5, 5], [5, 7], { groundEdge: 0.25 });
  assert.equal(G.duelOdds(mine, 'blue', 5, 7), 0.75);
  assert.equal(G.duelOdds(mine, 'red', 5, 7), 0.25);
  assert.equal(G.duelOdds(mine, 'blue', 9, 9), 0.5);
});

test('random games: every reachable path is legal and invariants hold', () => {
  let seed = 7;
  const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  for (let g = 0; g < 40; g++) {
    let s = G.newGame({ size: [8, 10, 12][g % 3] });
    for (let i = 0; i < 400 && !s.winner; i++) {
      if (i % 10 === 0) {
        for (const node of G.reachable(s).values()) {
          const end = run(s, node.path, WIN);
          if (!node.duel && !node.score) {
            assert.deepEqual(end.players[s.turn], { row: node.row, col: node.col });
            assert.equal(end.moves, s.moves - node.cost);
          }
        }
      }
      const acts = G.legalActions(s), before = JSON.stringify(s);
      const next = G.apply(s, acts[Math.floor(rnd() * acts.length)], rnd).state;
      assert.equal(JSON.stringify(s), before);
      s = next;
      const tiles = s.pieces.filter(p => !p.heldBy).map(p => p.row + ',' + p.col);
      assert.equal(new Set(tiles).size, tiles.length);
      assert.ok(G.TEAMS.every(t => s.pieces.filter(p => p.heldBy === t).length <= 1));
    }
  }
});
