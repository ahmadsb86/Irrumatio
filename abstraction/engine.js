// The rules of GRID, with no drawing code. The page (game.js), the tests and any
// future AI all play through this file, so they can never disagree on a rule.
//
// States are plain data. `apply` never changes the state it is given.
// Works as a browser <script> (window.Grid) and in Node (require).
(function (root) {
  'use strict';

  const DEFAULT_RULES = {
    size: 12,
    movesPerTurn: 3,
    pointsToWin: 5,
    duelChance: 0.5,          // chance that the player who starts the duel wins
    groundEdge: 0,            // added to a player's duel chance when only they hold the tile
    repeatLimit: 3,           // the same position this many times: both go home, no point. 0: off
    repeatPenalty: false,     // true: whoever repeats it the last time also gives away the point
    pieces: null,             // custom setup: [[team, type, row, col], ...]
    cutMode: 'new-wins',      // 'new-wins' | 'block' | 'shorter' | 'annihilate' | null
    interference: 'universal',// pieces standing on a line block it: 'universal' | 'friendly' | null
    walk: 'rough',            // see stepCost: 'free' | 'rough' | 'enemy-rough' | 'held'
    sight: false,             // true: a piece's influence stops at the first piece in its way
    restrict: true,           // place only on tiles your team already holds
    spawn: 'center',          // 'corner' | 'center'
    zoneRadius: 1,
  };

  const TEAMS = ['blue', 'red'];
  const DIRS = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
  const other = team => (team === 'blue' ? 'red' : 'blue');

  // ============ Setup ============
  function homeRow(rules, team) { return team === 'blue' ? rules.size - 1 : 0; }
  function goalRow(rules, team) { return homeRow(rules, other(team)); }

  function spawnTile(rules, team) {
    const n = rules.size;
    const col = rules.spawn === 'center' ? Math.floor(n / 2) - 1 : 0;
    // Half-turn symmetry: each player sees the same distance to everything.
    return { row: homeRow(rules, team), col: team === 'red' ? col : n - 1 - col };
  }

  function newGame(overrides) {
    const rules = Object.assign({}, DEFAULT_RULES, overrides);
    const n = rules.size;
    const c1 = Math.round(n * 0.25), c2 = Math.round(n * 0.5), c3 = Math.round(n * 0.75);
    const layout = [
      ['cross', 0, c1], ['ortho', 0, c2], ['cross', 0, c3],
      ['zone', 1, Math.max(0, c1 - 1)], ['zone', 1, c2], ['zone', 1, Math.min(n - 1, c3 + 1)],
    ];
    const pieces = (rules.pieces || []).map(([team, type, row, col], i) =>
      ({ id: i + 1, team, type, row, col, stamp: 0, heldBy: null, slide: null }));
    if (!rules.pieces) for (const team of TEAMS) {
      for (const [type, depth, col] of layout) {
        // Blue is red turned by 180 degrees, so neither side has a better setup.
        const row = team === 'red' ? depth : n - 1 - depth;
        pieces.push({
          id: pieces.length + 1, team, type, row,
          col: team === 'red' ? col : n - 1 - col,
          stamp: 0, heldBy: null, slide: null,
        });
      }
    }
    return {
      rules, pieces,
      players: { blue: spawnTile(rules, 'blue'), red: spawnTile(rules, 'red') },
      turn: 'blue', moves: rules.movesPerTurn, turnNumber: 1,
      score: { blue: 0, red: 0 }, winner: null, moveCounter: 0,
      seen: {}, // how often each position has come up since the players last went home
    };
  }

  function clone(s) {
    return {
      rules: s.rules,
      pieces: s.pieces.map(p => Object.assign({}, p)),
      players: { blue: Object.assign({}, s.players.blue), red: Object.assign({}, s.players.red) },
      turn: s.turn, moves: s.moves, turnNumber: s.turnNumber,
      score: Object.assign({}, s.score), winner: s.winner, moveCounter: s.moveCounter,
      seen: s.seen, // never changed in place, so sharing it is safe
    };
  }

  // ============ Influence ============
  function influences(rules, p, r, c) {
    const dr = Math.abs(r - p.row), dc = Math.abs(c - p.col);
    if (dr === 0 && dc === 0) return false;
    if (p.type === 'ortho') return dr === 0 || dc === 0;
    if (p.type === 'cross') return dr === dc;
    return Math.max(dr, dc) <= rules.zoneRadius;
  }

  // A tile is held when a piece stands on it or projects onto it.
  function isHeld(s, team, r, c, ignoreId) {
    return s.pieces.some(p => !p.heldBy && p.team === team && p.id !== ignoreId &&
      ((p.row === r && p.col === c) || (influences(s.rules, p, r, c) &&
        !(s.rules.sight && s.pieces.some(q => !q.heldBy && q.id !== ignoreId &&
          strictlyBetween(q, p, { row: r, col: c }))))));
  }

  // Moves needed to walk onto a tile.
  function stepCost(s, team, r, c) {
    const mode = s.rules.walk;
    if (mode === 'free' || isHeld(s, team, r, c)) return 1;
    if (mode === 'held') return Infinity;
    if (mode === 'enemy-rough') return isHeld(s, other(team), r, c) ? 2 : 1;
    return 2;
  }

  const isAt = (p, tile) => p.row === tile.row && p.col === tile.col;
  const pieceAt = (s, r, c) => s.pieces.find(p => !p.heldBy && p.row === r && p.col === c) || null;
  const carried = (s, team) => s.pieces.find(p => p.heldBy === team) || null;

  // ============ Links (the portals) ============
  function strictlyBetween(p, a, b) {
    const dr1 = p.row - a.row, dc1 = p.col - a.col, dr2 = b.row - a.row, dc2 = b.col - a.col;
    if (dr1 * dc2 !== dc1 * dr2) return false;
    const dot = dr1 * dr2 + dc1 * dc2;
    return dot > 0 && dot < dr2 * dr2 + dc2 * dc2;
  }

  // Do the open segments a-b and c-d cross? Shared ends and overlaps don't count.
  // Integer arithmetic only, so a crossing exactly at a piece is never misjudged.
  function crosses(a, b, c, d) {
    const side = (p, q, t) =>
      Math.sign((q.row - p.row) * (t.col - p.col) - (q.col - p.col) * (t.row - p.row));
    return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0;
  }

  function potentialLinks(s) {
    const on = s.pieces.filter(p => !p.heldBy);
    const out = [];
    for (let i = 0; i < on.length; i++) {
      for (let j = i + 1; j < on.length; j++) {
        const a = on[i], b = on[j];
        if (a.team !== b.team) continue;
        if (!influences(s.rules, a, b.row, b.col) && !influences(s.rules, b, a.row, a.col)) continue;
        if (s.rules.interference && on.some(p => p !== a && p !== b &&
            (s.rules.interference === 'universal' || p.team === a.team) &&
            strictlyBetween(p, a, b))) continue;
        // A link is as new as its most recently placed piece. Sliding a piece
        // along an existing link doesn't make that link new (see `slide`).
        const age = p => (p.slide && p.slide.partner === (p === a ? b : a).id ? p.slide.stamp : p.stamp);
        out.push({
          key: a.id + '-' + b.id, team: a.team, a, b,
          freshness: Math.max(age(a), age(b)),
          placed: Math.max(a.stamp, b.stamp),
          length: Math.hypot(a.row - b.row, a.col - b.col),
        });
      }
    }
    return out;
  }

  const CUT_ORDER = {
    'new-wins': (x, y) => y.freshness - x.freshness || y.placed - x.placed,
    'block': (x, y) => x.freshness - y.freshness || x.placed - y.placed,
    'shorter': (x, y) => x.length - y.length || y.freshness - x.freshness,
  };

  // Splits every potential link into live ones and cut ones. Strongest link first:
  // a link lives unless it crosses an opposing link that is itself live.
  function resolveLinks(s) {
    const all = potentialLinks(s);
    const clash = (x, y) => x.team !== y.team && crosses(x.a, x.b, y.a, y.b);
    const mode = s.rules.cutMode;
    if (!mode) return { live: all, cut: [] };
    if (mode === 'annihilate') {
      return { live: all.filter(x => !all.some(y => clash(x, y))),
               cut: all.filter(x => all.some(y => clash(x, y))) };
    }
    const live = [], cut = [];
    const order = CUT_ORDER[mode];
    for (const link of all.slice().sort((x, y) => order(x, y) || (x.key < y.key ? -1 : 1))) {
      (live.some(l => clash(l, link)) ? cut : live).push(link);
    }
    return { live, cut };
  }

  // Pieces the player can teleport to from the tile they stand on.
  function hopTargets(s, team, at) {
    at = at || s.players[team];
    const here = pieceAt(s, at.row, at.col);
    if (!here || here.team !== team) return [];
    return resolveLinks(s).live
      .filter(l => l.a.id === here.id || l.b.id === here.id)
      .map(l => (l.a.id === here.id ? l.b : l.a));
  }

  // ============ Placing ============
  const isPutBack = (piece, r, c) => piece.row === r && piece.col === c;

  function canPlaceAt(s, piece, r, c) {
    if (pieceAt(s, r, c)) return false;
    if (isPutBack(piece, r, c)) return true;
    if (r === goalRow(s.rules, piece.team)) return false; // the last step is always on foot
    return !s.rules.restrict || isHeld(s, piece.team, r, c, piece.id);
  }

  // A slide moves a piece along the row, column or diagonal that already links it
  // to `pivot`. Without this, wiggling a piece on its line would renew the link.
  function slidePivot(s, piece, r, c) {
    return s.pieces.find(q => {
      if (q.id === piece.id || q.heldBy || q.team !== piece.team) return false;
      if (q.type === 'ortho') {
        return (piece.col === q.col && c === q.col) || (piece.row === q.row && r === q.row);
      }
      if (q.type === 'cross') {
        return (piece.row - piece.col === q.row - q.col && r - c === q.row - q.col) ||
               (piece.row + piece.col === q.row + q.col && r + c === q.row + q.col);
      }
      return false;
    }) || null;
  }

  function putDown(s, piece, r, c) {
    piece.heldBy = null;
    if (isPutBack(piece, r, c)) return; // back where it was: nothing is new
    const pivot = slidePivot(s, piece, r, c);
    piece.slide = pivot ? { partner: pivot.id, stamp: piece.stamp } : null;
    piece.stamp = ++s.moveCounter;
    piece.row = r;
    piece.col = c;
  }

  // ============ Actions ============
  // { type:'step', dir } { type:'hop', to } { type:'place' }  cost 1 move
  // { type:'pickup' } { type:'end' }                          free
  function legalActions(s) {
    if (s.winner) return [];
    const team = s.turn, me = s.players[team], out = [];
    const here = pieceAt(s, me.row, me.col), load = carried(s, team);
    if (s.moves > 0) {
      for (const dir in DIRS) {
        const r = me.row + DIRS[dir][0], c = me.col + DIRS[dir][1];
        if (r >= 0 && c >= 0 && r < s.rules.size && c < s.rules.size &&
            stepCost(s, team, r, c) <= s.moves) out.push({ type: 'step', dir });
      }
      for (const p of hopTargets(s, team)) out.push({ type: 'hop', to: p.id });
    }
    if (!load && here && here.team === team) out.push({ type: 'pickup' });
    if (load && canPlaceAt(s, load, me.row, me.col) &&
        (s.moves > 0 || isPutBack(load, me.row, me.col))) out.push({ type: 'place' });
    out.push({ type: 'end' });
    return out;
  }

  const sameAction = (a, b) => a.type === b.type && a.dir === b.dir && a.to === b.to;
  const isLegal = (s, action) => legalActions(s).some(a => sameAction(a, action));

  function sendBothHome(s) {
    for (const t of TEAMS) s.players[t] = spawnTile(s.rules, t);
    s.seen = {};
  }

  // What the players would call "the same position": who is where, and whose turn.
  const positionKey = s => s.turn[0] + '|' + TEAMS.map(t => s.players[t].row + ',' + s.players[t].col).join() + '|' +
    s.pieces.map(p => (p.heldBy ? 'h' : p.row + ',' + p.col)).join(';');

  // Without the repeat rule, two players standing face to face can shuffle forever:
  // neither wants to start the coin flip and neither can safely turn away.
  function passTurn(s, to, events) {
    s.turn = to;
    s.moves = s.rules.movesPerTurn;
    s.turnNumber++;
    if (!s.rules.repeatLimit) return;
    const key = positionKey(s), times = ((s.seen && s.seen[key]) || 0) + 1;
    if (times < s.rules.repeatLimit) { s.seen = Object.assign({}, s.seen, { [key]: times }); return; }
    events.push({ type: 'repeat' });
    if (s.rules.repeatPenalty) givePoint(s, to, events);
    sendBothHome(s);
  }

  function givePoint(s, team, events) {
    s.score[team]++;
    events.push({ type: 'score', team, col: s.players[team].col });
    if (s.score[team] < s.rules.pointsToWin) return;
    s.winner = team;
    events.push({ type: 'win', team });
  }

  // Chance that `team` wins a duel it starts on this tile.
  function duelOdds(s, team, r, c) {
    const mine = isHeld(s, team, r, c), theirs = isHeld(s, other(team), r, c);
    return s.rules.duelChance + (mine === theirs ? 0 : mine ? s.rules.groundEdge || 0 : -(s.rules.groundEdge || 0));
  }

  // `random` returns a number in [0, 1) and is only used by duels.
  // Returns { state, events }; events tell the screen what to animate.
  function apply(prev, action, random) {
    if (!isLegal(prev, action)) throw new Error('Illegal action ' + JSON.stringify(action));
    const s = clone(prev), team = s.turn, foe = other(team), me = s.players[team], events = [];

    if (action.type === 'end') { passTurn(s, foe, events); return { state: s, events }; }
    if (action.type === 'pickup') {
      pieceAt(s, me.row, me.col).heldBy = team;
      return { state: s, events };
    }
    if (action.type === 'place') {
      const load = carried(s, team);
      if (!isPutBack(load, me.row, me.col)) s.moves--;
      putDown(s, load, me.row, me.col);
      return { state: s, events };
    }

    if (action.type === 'step') {
      const r = me.row + DIRS[action.dir][0], c = me.col + DIRS[action.dir][1];
      s.moves -= stepCost(prev, team, r, c);
      me.row = r;
      me.col = c;
    } else {
      s.moves--;
      const to = s.pieces.find(p => p.id === action.to);
      me.row = to.row;
      me.col = to.col;
    }

    let duelled = false;
    const them = s.players[foe];
    if (them.row === me.row && them.col === me.col) {
      duelled = true;
      const winner = (random || Math.random)() < duelOdds(s, team, me.row, me.col) ? team : foe;
      events.push({ type: 'duel', attacker: team, winner, row: me.row, col: me.col });
      s.players[other(winner)] = spawnTile(s.rules, other(winner));
    }

    if (s.players[team].row === goalRow(s.rules, team)) {
      givePoint(s, team, events);
      sendBothHome(s);
      if (!s.winner) passTurn(s, foe, events); // whoever was scored on moves first
    } else if (duelled) {
      passTurn(s, foe, events);   // a duel ends the turn, whoever won it
    }
    return { state: s, events };
  }

  // Every tile the current player can get to with the moves left, by walking and
  // teleporting. Map "r,c" -> { cost, path:[actions], duel, score }.
  function reachable(s) {
    const found = new Map();
    if (s.winner) return found;
    const team = s.turn, foe = s.players[other(team)], start = s.players[team], n = s.rules.size;
    const live = resolveLinks(s).live;
    const layers = [[{ row: start.row, col: start.col, cost: 0, path: [] }]];
    const done = new Set();
    for (let cost = 0; cost <= s.moves; cost++) {
      for (const from of layers[cost] || []) {
        const key = from.row + ',' + from.col;
        if (done.has(key)) continue;
        done.add(key);
        if (cost > 0) {
          from.duel = foe.row === from.row && foe.col === from.col;
          from.score = from.row === goalRow(s.rules, team);
          found.set(key, from);
          if (from.duel || from.score) continue; // both end the turn
        }
        const visit = (row, col, price, action) => {
          const total = cost + price;
          if (row < 0 || col < 0 || row >= n || col >= n || total > s.moves) return;
          (layers[total] = layers[total] || []).push({ row, col, cost: total, path: from.path.concat(action) });
        };
        for (const dir in DIRS) {
          const row = from.row + DIRS[dir][0], col = from.col + DIRS[dir][1];
          visit(row, col, stepCost(s, team, row, col), { type: 'step', dir });
        }
        for (const l of live) {
          if (l.team !== team) continue;
          const to = isAt(l.a, from) ? l.b : isAt(l.b, from) ? l.a : null;
          if (to) visit(to.row, to.col, 1, { type: 'hop', to: to.id });
        }
      }
    }
    return found;
  }

  // What the links would look like if the carried piece were placed at (r, c).
  function previewPlace(s, r, c) {
    const load = carried(s, s.turn);
    if (!load || !canPlaceAt(s, load, r, c)) return null;
    const next = clone(s);
    putDown(next, carried(next, s.turn), r, c);
    return Object.assign({ pieceId: load.id }, resolveLinks(next));
  }

  const api = { DEFAULT_RULES, TEAMS, DIRS, other, homeRow, goalRow, spawnTile, newGame, clone,
    influences, isHeld, stepCost, pieceAt, carried, crosses, resolveLinks, hopTargets, canPlaceAt, putDown, duelOdds, positionKey,
    legalActions, isLegal, apply, reachable, previewPlace };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.Grid = api;
})(typeof window !== 'undefined' ? window : globalThis);
