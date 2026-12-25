// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const DEFAULT_RULES = {
    width: 7, length: 9,     // columns, and rows from one end to the other
    baseWidth: 3,            // each player's end platform: that many unbreakable floors
    actions: 3,              // per turn
    breakCost: 2,            // actions to break a piece
    breakTo: 'owner',        // who gets a broken piece's build points: 'owner' (its builder) or 'breaker'
    maxHeight: 3,
    stock: 14,               // build points each; a piece costs 1 + its height
    slip: 'both',            // where luck enters a shove. 'none': nowhere, one cell plus one per level above.
                             // 'extra': one cell for sure, a second one by chance. 'brace': like none, but a held player
                             // may be thrown off by chance. 'both': extra and brace together
    duelChance: 0.5,         // the chance of that on level ground
    heightEdge: 0.25,        // added per level the shover stands above the other
    shoveEnds: true,         // a shove ends the turn
    breakUnder: false,       // may you break the tile the opponent stands on?
    pointsToWin: 3,
    clock: 40,               // turns without a point: whoever is further along gets it (tie: nobody)
    crowd: 10,               // every turn that ends moves the crowd one step toward whoever is further along;
                             // this many steps to one side is a point (0: no crowd)
    crowdPast: false,        // true: the crowd only moves for a player beyond the middle row
    wipe: 'scorer',          // after a point: 'none' builds stay, 'scorer' the scorer takes their own pieces back, 'all' everybody does
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end'];
  const typeOf = a => a >> 2, dirOf = a => a & 3, opp = d => (d + 2) & 3;

  const INFO = { name: 'Shove', tagline: 'Walk into them and they go flying. What is behind you decides the fight.', rules: [] };

  const geometry = new Map();
  function geo(W, L) {
    const id = W * 100 + L;
    let g = geometry.get(id);
    if (g) return g;
    const N = W * L, near = new Int16Array(N * 4).fill(-1);
    for (let c = 0; c < N; c++) {
      const r = (c / W) | 0, x = c % W;
      if (r > 0) near[c * 4] = c - W;
      if (x < W - 1) near[c * 4 + 1] = c + 1;
      if (r < L - 1) near[c * 4 + 2] = c + W;
      if (x > 0) near[c * 4 + 3] = c - 1;
    }
    g = { W, L, N, near };
    geometry.set(id, g);
    return g;
  }

  function newGame(overrides) {
    const R = Object.assign({}, DEFAULT_RULES, overrides), g = geo(R.width, R.length);
    const s = {
      R, g,
      kind: new Uint8Array(g.N), ht: new Int8Array(g.N),
      own: new Int8Array(g.N).fill(-1),   // who built it
      base: new Int8Array(g.N).fill(-1),  // whose end platform it is
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0],
      turn: 0, left: R.actions, turnNo: 1, clock: 0, crowd: 0, winner: -1,
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, crowd: s.crowd, winner: s.winner, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.crowd = s.crowd; to.winner = s.winner;
    return to;
  }

  // ---- heights ----
  // Height you leave a piece at through side d, and the height you need to enter through side d.
  // Beside a ramp counts as low when leaving and high when entering, so ramps are used end to end.
  function outHeight(s, c, d) { const k = s.kind[c]; return s.ht[c] + (k === RAMP + d ? 1 : 0); }
  function inHeight(s, c, d) { const k = s.kind[c]; return s.ht[c] + (k === FLOOR || k === RAMP + opp(d) ? 0 : 1); }
  // Where a new piece can join side d of a piece: a height, or -1 (the sides of a ramp).
  function joint(s, c, d) {
    const k = s.kind[c];
    return k === FLOOR || k === RAMP + opp(d) ? s.ht[c] : k === RAMP + d ? s.ht[c] + 1 : -1;
  }
  const standing = (s, c) => s.ht[c] + (s.kind[c] >= RAMP ? 0.5 : 0);
  const canWalk = (s, c, d) => {
    const n = s.g.near[c * 4 + d];
    return n >= 0 && s.kind[n] !== EMPTY && outHeight(s, c, d) >= inHeight(s, n, opp(d));
  };
  const priceAt = h => 1 + h;

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (s.kind[n] !== EMPTY) {
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || canShove(s, c, d))) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && (n !== foe || R.breakUnder) && s.ht[n] <= standing(s, c) + 1) out.push(BREAK * 4 + d);
      } else {
        const h = joint(s, c, d);
        if (h < 0) continue;
        if (stock >= priceAt(h)) {
          out.push(BUILD_FLOOR * 4 + d);
          if (h < R.maxHeight) out.push(RAMP_UP * 4 + d);
        }
        if (h > 0 && stock >= priceAt(h - 1)) out.push(RAMP_DOWN * 4 + d);
      }
    }
    out.push(END);
    return out;
  }

  // ---- shoves ----
  // Where one shove in direction d moves a player from cell c: a cell, FALL (void or off the
  // board), or HELD (something higher behind them, a ramp going up included).
  const FALL = -1, HELD = -2;
  function slide(s, c, d) {
    const n = s.g.near[c * 4 + d];
    if (n < 0 || s.kind[n] === EMPTY) return FALL;
    return standing(s, n) > standing(s, c) || !canWalk(s, c, d) ? HELD : n;
  }
  // You can't shove uphill, and a held player doesn't move (unless they can topple).
  function canShove(s, c, d) {
    const n = s.g.near[c * 4 + d];
    return standing(s, c) >= standing(s, n) && (s.R.slip === 'brace' || s.R.slip === 'both' || slide(s, n, d) !== HELD);
  }
  // The chance that a shove goes well, 1 if nothing about it is random, -1 if it is no shove.
  function chance(s, a) {
    if (a >= 4) return -1;
    const t = s.turn, c = s.pos[t], n = s.g.near[c * 4 + a];
    if (n !== s.pos[1 - t]) return -1;
    const R = s.R, one = slide(s, n, a);
    if (R.slip === 'none') return 1;
    if (one === HELD ? R.slip === 'extra' : R.slip === 'brace' || one < 0 || slide(s, one, a) === HELD) return 1;
    const p = R.duelChance + R.heightEdge * (standing(s, c) - standing(s, n));
    return p < 0 ? 0 : p > 1 ? 1 : p;
  }
  function shove(s, t, d, n, luckMattered, won) {
    const foe = 1 - t, R = s.R, first = slide(s, n, d);
    let to = n, cells;
    if (R.slip === 'extra' || R.slip === 'both') cells = won ? 2 : 1;
    else cells = 1 + Math.floor(standing(s, s.pos[t]) - standing(s, n));
    if (first === HELD) to = won ? FALL : n; // only shoved at all if they can be thrown
    else for (; cells > 0 && to >= 0; cells--) {
      const next = slide(s, to, d);
      if (next === HELD) break;
      to = next;
    }
    if (s.log) {
      s.log.push({ type: 'shove', cell: n, to });
      if (luckMattered) s.log.push({ type: 'duel', attacker: t, won: !!won, cell: n });
      if (to === FALL) s.log.push({ type: 'fall', team: foe, cell: n }, { type: 'shovedOff' });
    }
    if (to === n) { passTurn(s); return; } // held: nobody moves
    s.pos[t] = n;
    if (to === FALL) sendHome(s, foe); else s.pos[foe] = to;
    if (s.base[n] === foe) givePoint(s, t, 'walk');
    else if (to >= 0 && s.base[to] === t) givePoint(s, foe, 'pushedIn');
    else if (R.shoveEnds || s.left <= 0) passTurn(s);
  }

  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    s.turn = 1 - s.turn; s.left = s.R.actions; s.turnNo++; s.clock++;
    const blue = s.R.length - 1 - ((s.pos[0] / s.g.W) | 0), red = (s.pos[1] / s.g.W) | 0;
    if (s.R.crowd) {
      if (!s.R.crowdPast || Math.max(blue, red) > s.R.length >> 1) s.crowd += Math.sign(blue - red);
      if (Math.abs(s.crowd) >= s.R.crowd) { givePoint(s, s.crowd > 0 ? 0 : 1, 'crowd'); return; }
    }
    if (s.R.clock && s.clock >= s.R.clock) {
      if (s.log) s.log.push({ type: 'clock', blue, red });
      const ahead = s.R.crowd && s.crowd ? s.crowd : blue - red;
      if (ahead) givePoint(s, ahead > 0 ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; s.crowd = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0; s.crowd = 0;
    s.turn = 1 - t; s.left = s.R.actions; // whoever was scored on moves first
    if (s.R.wipe !== 'none') for (let c = 0; c < s.g.N; c++) {
      const o = s.own[c];
      if (o < 0 || (s.R.wipe === 'scorer' && o !== t)) continue;
      s.stock[o] += priceAt(s.ht[c]);
      s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
    const type = a >> 2, d = a & 3, n = s.g.near[c * 4 + d];
    if (type === STEP) {
      s.left--;
      if (n === s.pos[foe]) {
        const p = s.log ? chance(s, a) : 0;
        shove(s, t, d, n, p > 0 && p < 1, won);
        return s;
      }
      s.pos[t] = n;
      if (s.base[n] === foe) { givePoint(s, t, 'walk'); return s; }
    } else if (type === BREAK) {
      s.left -= s.R.breakCost;
      s.stock[s.R.breakTo === 'owner' ? s.own[n] : t] += priceAt(s.ht[n]);
      s.kind[n] = EMPTY; s.ht[n] = 0; s.own[n] = -1;
      if (n === s.pos[foe]) { sendHome(s, foe); if (s.log) s.log.push({ type: 'fall', team: foe, cell: n }); }
    } else {
      s.left--;
      const h = joint(s, c, d), low = type === RAMP_DOWN ? h - 1 : h;
      s.stock[t] -= priceAt(low);
      s.kind[n] = type === BUILD_FLOOR ? FLOOR : RAMP + (type === RAMP_UP ? d : opp(d));
      s.ht[n] = low; s.own[n] = t;
    }
    if (s.left <= 0) passTurn(s);
    return s;
  }

  // ---- for the bot ----
  // Actions player t needs to reach the far platform if nobody interferes,
  // building, climbing and breaking on the way.
  const seen = new Int32Array(4096), buckets = Array.from({ length: 64 }, () => new Int32Array(1024)), fill = new Int32Array(64);
  let stamp = 0;
  function distance(s, t) {
    const near = s.g.near, H = 8, kind = s.kind, ht = s.ht, base = s.base, foe = 1 - t, brk = s.R.breakCost + 2, top = s.R.maxHeight;
    stamp++;
    fill.fill(0);
    buckets[0][fill[0]++] = s.pos[t] * H + ht[s.pos[t]];
    for (let cost = 0; cost < 60; cost++) {
      for (let i = 0; i < fill[cost]; i++) {
        const x = buckets[cost][i];
        if (seen[x] === stamp) continue;
        seen[x] = stamp;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe) return cost;
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          let to = -1, price = 0;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0) {
              to = n * H + o; price = brk;
              if (ht[n] === o && fill[cost + brk] < 1000) { to = -1; } // side of a ramp: same id as the real piece, go round
            }
          } else {
            to = n * H + o; price = 2;
            if (o < top && seen[to + 1] !== stamp && fill[cost + 2] < 1000) buckets[cost + 2][fill[cost + 2]++] = to + 1;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to;
        }
      }
    }
    return 60;
  }

  const TUNE = { ahead: 0.35, tempo: 0.25, stock: 0.02, crowd: 1.5 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const lead = distance(s, 1) - distance(s, 0);
    const mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    const z = TUNE.ahead * lead + TUNE.tempo * 2 * mover * 1.5 + TUNE.stock * (s.stock[0] - s.stock[1])
      + (s.R.crowd ? TUNE.crowd * s.crowd / (s.R.crowd + 1 - Math.abs(s.crowd)) : 0);
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16), b = 0x85ebca6b ^ s.left;
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.crowd, s.turn]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // The crowd's lead, shown at the home of whoever has it.
  function marks(s) {
    return s.R.crowd && s.crowd ? [{ cell: s.home[s.crowd > 0 ? 0 : 1], kind: 'dot', team: s.crowd > 0 ? 0 : 1, label: String(Math.abs(s.crowd)) }] : [];
  }

  const api = { marks, INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
