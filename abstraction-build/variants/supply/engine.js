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
    ownBreakCost: 2,         // actions to pick up a piece you built
    breakReach: 0,           // how far above you a piece may be and still be broken
    maxHeight: 3,
    stock: 6,               // build points each; a piece costs 1 + its height, the breaker gets them
    duelChance: 0.5,         // attacker's chance on level ground
    heightEdge: 0.25,        // added per level the attacker stands above the defender
    pointsToWin: 3,
    clock: 30,               // turns without a point: whoever is further along gets it (tie: nobody)
    depots: [22, 26, 36, 40], // supply cells: one column out from the platforms, one row either side of the middle
    wage: 0,                 // build points everyone gets at the start of their turn
    pay: 3,                  // build points each linked depot pays at the start of its owner's turn
    hoard: 20,               // hold this many build points and you score (0: off)
    stake: 0,                // build points a duel's loser hands to the winner
    clockBy: 'depots',       // the clock looks at linked depots first, then who is further along ('rich': build points)
    wipe: true,             // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end'];
  const typeOf = a => a >> 2, dirOf = a => a & 3, opp = d => (d + 2) & 3;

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
      turn: 0, left: R.actions, turnNo: 1, clock: 0, winner: -1,
      hold: [0, 0], gap: [9, 9],            // linked depots, and cells missing to the next one (follow from the board)
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    relink(s);
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, winner: s.winner, hold: s.hold.slice(), gap: s.gap.slice(), home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.winner = s.winner;
    to.hold[0] = s.hold[0]; to.hold[1] = s.hold[1]; to.gap[0] = s.gap[0]; to.gap[1] = s.gap[1];
    return to;
  }

  // ---- supply ----
  // A depot is held by whoever has a piece of their own on it, joined to their platform
  // through their own pieces, side by side at any height.
  const mark = new Int32Array(1024), queue = new Int16Array(1024);
  let round = 0;
  function relink(s) {
    const { W, N, near } = s.g, deps = s.R.depots;
    for (let t = 0; t < 2; t++) {
      let n = 0, held = 0, gap = 9;
      round++;
      for (let c = 0; c < N; c++) if (s.base[c] === t) { mark[c] = round; queue[n++] = c; }
      for (let i = 0; i < n; i++) for (let d = 0; d < 4; d++) {
        const m = near[queue[i] * 4 + d];
        if (m >= 0 && mark[m] !== round && s.kind[m] !== EMPTY && s.own[m] === t) { mark[m] = round; queue[n++] = m; }
      }
      for (const c of deps) {
        if (mark[c] === round) { held++; continue; }
        const x = c % W, y = (c / W) | 0;
        for (let i = 0; i < n; i++) {
          const q = queue[i], far = Math.abs(q % W - x) + Math.abs(((q / W) | 0) - y);
          if (far < gap) gap = far;
        }
      }
      s.hold[t] = held; s.gap[t] = gap;
    }
  }
  // Rich enough to score? Checked whenever build points are gained.
  function cash(s, t) {
    if (s.R.hoard && s.winner < 0 && s.stock[t] >= s.R.hoard) { givePoint(s, t, 'hoard'); return true; }
    return false;
  }
  const breakPrice = (s, t, n) => (s.own[n] === t ? s.R.ownBreakCost : s.R.breakCost);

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
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d))) out.push(d);
        if (s.base[n] < 0 && s.left >= breakPrice(s, t, n) && s.ht[n] <= standing(s, c) + R.breakReach) out.push(BREAK * 4 + d);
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

  // The attacker's chance if this action starts a duel, else -1.
  function chance(s, a) {
    if (a >= 4) return -1;
    const t = s.turn, c = s.pos[t], n = s.g.near[c * 4 + a];
    if (n !== s.pos[1 - t]) return -1;
    const p = s.R.duelChance + s.R.heightEdge * (standing(s, c) - standing(s, n));
    return p < 0 ? 0 : p > 1 ? 1 : p;
  }

  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    s.turn = 1 - s.turn; s.left = s.R.actions; s.turnNo++; s.clock++;
    if (s.R.clock && s.clock >= s.R.clock) {
      let blue = s.R.length - 1 - ((s.pos[0] / s.g.W) | 0), red = (s.pos[1] / s.g.W) | 0;
      if (s.R.clockBy === 'rich') { blue = s.stock[0]; red = s.stock[1]; }
      else if (s.R.clockBy === 'depots') { blue += 10 * s.hold[0]; red += 10 * s.hold[1]; }
      if (s.log) s.log.push({ type: 'clock', blue, red });
      if (blue !== red) givePoint(s, blue > red ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; }
      return;
    }
    const t = s.turn, got = s.R.wage + s.hold[t] * s.R.pay;
    if (got) { s.stock[t] += got; if (s.log && s.hold[t]) s.log.push({ type: 'supplied' }); cash(s, t); }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0;
    if (s.R.hoard) s.stock[0] = s.stock[1] = s.R.stock;
    s.turn = 1 - t; s.left = s.R.actions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
      s.stock[0] = s.stock[1] = s.R.stock;
      relink(s);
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
        if (s.log) s.log.push({ type: 'duel', attacker: t, won: !!won, cell: n });
        const w = won ? t : foe, l = 1 - w, paid = Math.min(s.R.stake, s.stock[l]);
        s.stock[l] -= paid; s.stock[w] += paid;
        if (!won) { sendHome(s, t); if (!cash(s, foe)) passTurn(s); return s; }
        sendHome(s, foe);
        s.pos[t] = n;
        if (s.base[n] === foe) givePoint(s, t, 'walk'); else if (!cash(s, t)) passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (s.base[n] === foe) { givePoint(s, t, 'walk'); return s; }
    } else if (type === BREAK) {
      const mine = s.own[n] === t, held = s.hold[foe];
      s.left -= breakPrice(s, t, n);
      s.stock[t] += priceAt(s.ht[n]);
      s.kind[n] = EMPTY; s.ht[n] = 0; s.own[n] = -1;
      if (n === s.pos[foe]) { sendHome(s, foe); if (s.log) s.log.push({ type: 'fall', team: foe, cell: n }); }
      relink(s);
      if (s.log) { s.log.push({ type: mine ? 'pickup' : 'tear' }); if (s.hold[foe] < held) s.log.push({ type: 'cut' }); }
      if (cash(s, t)) return s;
    } else {
      s.left--;
      const h = joint(s, c, d), low = type === RAMP_DOWN ? h - 1 : h;
      s.stock[t] -= priceAt(low);
      s.kind[n] = type === BUILD_FLOOR ? FLOOR : RAMP + (type === RAMP_UP ? d : opp(d));
      s.ht[n] = low; s.own[n] = t;
      const held = s.hold[t];
      relink(s);
      if (s.log && s.hold[t] > held) s.log.push({ type: 'linked' });
    }
    if (s.left <= 0) passTurn(s);
    return s;
  }

  // ---- for the bot ----
  // Actions player t needs to reach the far platform if nobody interferes,
  // building, climbing and breaking on the way.
  const seen = new Int32Array(4096), buckets = Array.from({ length: 64 }, () => new Int32Array(1024)), fill = new Int32Array(64);
  let stamp = 0, spent = 0; // spent: build points the last distance() had to pay
  function distance(s, t) {
    const near = s.g.near, H = 8, kind = s.kind, ht = s.ht, base = s.base, foe = 1 - t, reach = s.R.breakReach, top = s.R.maxHeight;
    stamp++;
    spent = 0;
    fill.fill(0);
    buckets[0][fill[0]++] = s.pos[t] * H + ht[s.pos[t]]; // an entry is place + 512 * build points spent so far
    for (let cost = 0; cost < 60; cost++) {
      for (let i = 0; i < fill[cost]; i++) {
        const y = buckets[cost][i], x = y & 511, paid = y >> 9;
        if (seen[x] === stamp) continue;
        seen[x] = stamp;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe) { spent = paid; return cost; }
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          let to = -1, price = 0, bill = paid, up = false;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0 && ht[n] <= o + reach) {
              const brk = breakPrice(s, t, n) + 2;
              to = n * H + o; price = brk; bill += 1 + o;
              if (ht[n] === o && fill[cost + brk] < 1000) { to = -1; } // side of a ramp: same id as the real piece, go round
            }
          } else {
            to = n * H + o; price = 2; bill += 1 + o;
            up = o < top;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to + (bill << 9);
          if (up && seen[to + 1] !== stamp && fill[cost + 2] < 1000) buckets[cost + 2][fill[cost + 2]++] = to + 1 + (bill << 9); // after the level one, so ties go to the cheaper way
        }
      }
    }
    return 60;
  }

  const TUNE = { sharp: 5, slow: 2, soft: 6, short: 0.7, link: 2 };
  // Actions to walk there, counting the time to find build points the way there needs but we lack.
  function walkTime(s, t) {
    const cost = distance(s, t), short = spent - s.stock[t];
    return short > 0 ? cost + short * Math.min(TUNE.short, s.R.actions / (s.R.wage + s.R.pay * s.hold[t] + 0.01)) : cost;
  }
  // Actions until t has saved enough to score by hoarding, if nobody interferes.
  function hoardTime(s, t) {
    const R = s.R, need = R.hoard - s.stock[t], h = s.hold[t];
    // Either live on what is linked now, or link one more depot first.
    const now = need * R.actions / (R.wage + R.pay * h + 0.01);
    const more = h < R.depots.length ? TUNE.link * s.gap[t] + (need + s.gap[t]) * R.actions / (R.wage + R.pay * (h + 1)) : 999;
    return now < more ? now : more;
  }
  // Actions until t scores by the better of the two plans. Walking gets interfered with, so it counts double.
  function scoreTime(s, t) {
    const w = TUNE.slow * walkTime(s, t), h = s.R.hoard ? hoardTime(s, t) : 999, low = w < h ? w : h;
    return Math.max(0, low - TUNE.soft * Math.log(1 + Math.exp(-Math.abs(w - h) / TUNE.soft)));
  }
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    // Actions still left this turn count as time already gained, so wasting them costs something.
    const gain = s.left - s.R.actions / 2, b = scoreTime(s, 0) - (s.turn ? 0 : gain), r = scoreTime(s, 1) - (s.turn ? gain : 0);
    const z = TUNE.sharp * (r - b) / ((b < r ? b : r) + 6);
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left;
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  const marks = s => s.R.depots.map(c => ({ cell: c, kind: 'crown', team: s.own[c] >= 0 && s.kind[c] ? s.own[c] : -1, label: '+' + s.R.pay }));
  const INFO = { name: 'Supply', tagline: 'Build points are the prize: spend them to race, or save them to win.', rules: [] };

  const api = { INFO, marks, _t: { walkTime, hoardTime, scoreTime }, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
