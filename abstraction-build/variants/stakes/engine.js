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
    maxHeight: 3,
    stock: 14,               // build points each; a piece costs 1 + its height, the breaker gets them
    duelChance: 0.25,        // attacker's chance on level ground, nobody's turf: the defender starts ahead
    turfEdge: 0.25,          // added for each of the two tiles that is the attacker's, taken off for each that is the defender's
    prize: 'swap',           // a won attack: 'swap' places with him, or send him 'home'. A lost attack always sends you home
    collapse: false,         // true: a lost attack also destroys the tile you attacked from
    safeOwn: true,           // the tile under a player can't be broken if that player built it
    crown: true,             // one player holds the crown until the other takes it (false: it lapses when nobody is ahead)
    chase: 1,                // extra actions a turn for the player without the crown
    front: 3,                // end this many turns with the crown: your goal line comes a row nearer (0: never)
    frontMax: 8,
    linked: true,            // the crown needs a chain of touching pieces from your tile to your own platform
    refund: 'breaker',       // who gets a broken piece's points: 'breaker' or 'builder'
    heightEdge: 0.25,        // added per level the attacker stands above the defender
    pointsToWin: 3,
    clock: 40,               // turns without a point: whoever is further along gets it (tie: nobody)
    wipe: false,             // true: all builds vanish after a point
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

  // Whose turf a tile is: its builder's, or the owner of the end platform.
  const turf = (s, c) => (s.base[c] >= 0 ? s.base[c] : s.own[c]);
  // How many rows short of the end row player t's goal line is by now.
  const tideOf = (s, t) => (s.R.front ? Math.min(s.R.frontMax, (s.ground[t] / s.R.front) | 0) : 0);
  const along = (s, t) => { const row = (s.pos[t] / s.g.W) | 0; return t ? row : s.R.length - 1 - row; };
  // Does a chain of touching pieces (anyone's, any height) join player t's tile to t's own platform?
  const mark = new Int32Array(1024), queue = new Int16Array(1024);
  let round = 0;
  function isLinked(s, t) {
    const near = s.g.near, start = s.pos[t];
    let n = 1;
    round++; queue[0] = start; mark[start] = round;
    for (let i = 0; i < n; i++) {
      const c = queue[i];
      if (s.base[c] === t) return true;
      for (let d = 0; d < 4; d++) {
        const m = near[c * 4 + d];
        if (m >= 0 && mark[m] !== round && s.kind[m]) { mark[m] = round; queue[n++] = m; }
      }
    }
    return false;
  }
  // Has player t, standing on c, reached the goal?
  function inGoal(s, t, c) {
    const row = (c / s.g.W) | 0, k = tideOf(s, t);
    return s.base[c] === 1 - t || (k > 0 && (t ? row >= s.R.length - 1 - k : row <= k));
  }

  function newGame(overrides) {
    const R = Object.assign({}, DEFAULT_RULES, overrides), g = geo(R.width, R.length);
    const s = {
      R, g,
      kind: new Uint8Array(g.N), ht: new Int8Array(g.N),
      own: new Int8Array(g.N).fill(-1),   // who built it
      base: new Int8Array(g.N).fill(-1),  // whose end platform it is
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0], ground: [0, 0], lead: R.crown ? 1 : -1, // lead: who holds the crown
      turn: 0, left: R.actions, turnNo: 1, clock: 0, winner: -1,
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    s.left = actionsFor(s, 0);
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), ground: s.ground.slice(), lead: s.lead, turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, winner: s.winner, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1]; to.ground[0] = s.ground[0]; to.ground[1] = s.ground[1]; to.lead = s.lead;
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.winner = s.winner;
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
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d))) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && s.ht[n] <= standing(s, c) + 1
          && !(R.safeOwn && n === foe && s.own[n] === 1 - t)) out.push(BREAK * 4 + d);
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
    const e = x => { const o = turf(s, x); return o < 0 ? 0 : o === t ? 1 : -1; };
    const p = s.R.duelChance + s.R.heightEdge * (standing(s, c) - standing(s, n)) + s.R.turfEdge * (e(c) + e(n));
    return p < 0 ? 0 : p > 1 ? 1 : p;
  }

  const actionsFor = (s, t) => s.R.actions + (s.lead === 1 - t ? s.R.chase : 0);
  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    const t = s.turn;
    // The crown goes to a linked player who is further along, or whose opponent is cut off.
    if (s.R.front && s.lead !== t && (!s.R.linked || isLinked(s, t))
      && (along(s, t) > along(s, 1 - t) || (s.R.crown && s.R.linked && !isLinked(s, 1 - t)))) {
      s.lead = t;
      if (s.log) s.log.push({ type: 'crown', team: t });
    } else if (s.R.front && !s.R.crown && s.lead === t && !(along(s, t) > along(s, 1 - t) && isLinked(s, t))) s.lead = -1;
    if (s.R.front && s.lead === t) {
      s.ground[t]++;
      if (inGoal(s, t, s.pos[t])) { givePoint(s, t, 'hold'); return; }
    }
    s.turn = 1 - s.turn; s.left = actionsFor(s, s.turn); s.turnNo++; s.clock++;
    if (s.R.clock && s.clock >= s.R.clock) {
      const blue = s.R.length - 1 - ((s.pos[0] / s.g.W) | 0), red = (s.pos[1] / s.g.W) | 0;
      if (s.log) s.log.push({ type: 'clock', blue, red });
      if (blue !== red) givePoint(s, blue > red ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; s.ground[0] = s.ground[1] = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0; s.ground[0] = s.ground[1] = 0; s.lead = s.R.crown ? t : -1;
    s.turn = 1 - t; s.left = actionsFor(s, s.turn); // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
      s.stock[0] = s.stock[1] = s.R.stock;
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
        if (!won) {
          sendHome(s, t);
          if (s.R.collapse && s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
          passTurn(s);
          return s;
        }
        if (s.R.prize === 'swap') s.pos[foe] = c; else sendHome(s, foe);
        s.pos[t] = n;
        if (inGoal(s, t, n)) givePoint(s, t, 'walk');
        else if (inGoal(s, foe, s.pos[foe])) givePoint(s, foe, 'walk');
        else passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (inGoal(s, t, n)) { givePoint(s, t, 'walk'); return s; }
    } else if (type === BREAK) {
      s.left -= s.R.breakCost;
      s.stock[s.R.refund === 'builder' ? s.own[n] : t] += priceAt(s.ht[n]);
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
    const k = tideOf(s, t), lo = k && !t ? (k + 1) * s.g.W : 0, hi = k && t ? (s.R.length - 1 - k) * s.g.W : 9999;
    stamp++;
    fill.fill(0);
    buckets[0][fill[0]++] = s.pos[t] * H + ht[s.pos[t]];
    for (let cost = 0; cost < 60; cost++) {
      for (let i = 0; i < fill[cost]; i++) {
        const x = buckets[cost][i];
        if (seen[x] === stamp) continue;
        seen[x] = stamp;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe || ((c < lo || c >= hi) && c !== s.pos[t])) return cost;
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

  const TUNE = { ahead: 0.35, tempo: 0.25, stock: 0.02, ground: 0.2, link: 0.25, lead: 0.3 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const lead = distance(s, 1) - distance(s, 0);
    const mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    const z = TUNE.ahead * lead + TUNE.tempo * 2 * mover * 1.5 + TUNE.stock * (s.stock[0] - s.stock[1])
      + (s.R.front ? TUNE.ground * (s.ground[0] % s.R.front - s.ground[1] % s.R.front) : 0)
      + (s.R.front && s.R.linked ? TUNE.link * (isLinked(s, 0) - isLinked(s, 1)) : 0)
      + (s.lead < 0 ? 0 : s.lead ? -TUNE.lead : TUNE.lead);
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
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, (s.ground[0] * 64 + s.ground[1]) * 4 + s.lead + 1]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  const INFO = { name: 'Stakes', tagline: 'Attack only from ground you prepared.', rules: [] };
  function marks(s) {
    const out = [], W = s.g.W, L = s.R.length;
    for (const t of [0, 1]) {
      const k = tideOf(s, t), row = t ? L - 1 - k : k;
      if (k) for (let x = 0; x < W; x++) out.push({ cell: row * W + x, kind: 'dot', team: t, label: 'goal' });
    }
    if (s.lead >= 0) out.push({ cell: s.pos[s.lead], kind: 'crown', team: s.lead, label: String(s.ground[s.lead]) });
    return out;
  }

  const api = { DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt, turf, tideOf, isLinked, INFO, marks };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
