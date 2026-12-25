// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const DEFAULT_RULES = {
    width: 7, length: 7,     // columns, and rows from one end to the other
    baseWidth: 3,            // each player's end platform: that many unbreakable floors
    actions: 3,              // per turn
    breakCost: 2,            // actions to break a piece
    maxHeight: 3,
    stock: 14,               // build points each; a piece costs 1 + its height, the breaker gets them
    flagWeight: 1,           // whoever carries a flag duels as if this many levels lower
    safe: true,              // nobody without a flag can be attacked or dropped; they only stand in the way
    burn: 4,                 // own turns a thief has to bring a flag home, else it is sent home empty handed (0: no limit)
    pace: 6,                 // every this many turns without a point, both sides get one more action a turn (0: never)
    surge: true,             // taking the flag refills the thief's actions
    lastTouch: true,         // on the clock the point goes to whoever stole last (nobody stole: no point)
    firstActions: 3,         // actions in the first turn of a point
    carrierAttacks: true,    // may a carrier start a duel?
    carrierBuilds: true,     // may a carrier build?
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    farBreak: true,          // from above you can also break a piece two cells away that is a level or more lower
    breakUp: 0,              // how far above your feet you can break
    pointsToWin: 3,
    clock: 40,               // turns without a point: whoever is further along gets it (tie: nobody)
    wipe: false,             // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20, LEAP = 6, FAR = 7;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end', 'leap', 'break'];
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
      turn: 0, left: R.firstActions, turnNo: 1, clock: 0, winner: -1,
      home: [0, 0], flag: [0, 0], burn: [0, 0], touch: 0, held: [0, 0], // burn[t]: turns t has left with the flag. held[t]: 1 while t carries the other side's flag (else that flag is at its home)
      log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    s.home = [(R.length - 1) * R.width + mid + 1, mid - 1]; // each side starts on the right of its platform
    s.flag = [(R.length - 1) * R.width + mid - 1, mid + 1]; // and its flag stands on the left, straight ahead of the thief
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, winner: s.winner, home: s.home, flag: s.flag, held: s.held.slice(), burn: s.burn.slice(), touch: s.touch, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.held[0] = s.held[0]; to.held[1] = s.held[1]; to.burn[0] = s.burn[0]; to.burn[1] = s.burn[1]; to.touch = s.touch;
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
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
  // Where a leap from c through side d lands, or -1. You need to be a full level above the landing,
  // nothing in between may stick up higher than your feet, and you cannot leap over a player.
  function leapTo(s, c, d) {
    const m = s.g.near[c * 4 + d];
    if (m < 0) return -1;
    const n = s.g.near[m * 4 + d];
    if (n < 0 || s.kind[n] === EMPTY) return -1;
    const o = outHeight(s, c, d);
    if (inHeight(s, n, opp(d)) > o - 1) return -1;
    if (s.kind[m] !== EMPTY && s.ht[m] + (s.kind[m] >= RAMP ? 1 : 0) > o) return -1;
    return m === s.pos[0] || m === s.pos[1] ? -1 : n;
  }
  // The piece two cells away through side d that can be broken from above, or -1.
  function farPiece(s, c, d) {
    const m = s.g.near[c * 4 + d];
    if (m < 0) return -1;
    const n = s.g.near[m * 4 + d], o = outHeight(s, c, d);
    if (n < 0 || s.kind[n] === EMPTY || s.base[n] >= 0 || s.ht[n] > o - 1) return -1;
    return s.kind[m] !== EMPTY && s.ht[m] + (s.kind[m] >= RAMP ? 1 : 0) > o ? -1 : n;
  }
  // How many levels above player 1 - t player t fights, from cell c against cell n.
  const edge = (s, t, c, n) => standing(s, c) - standing(s, n) + s.R.flagWeight * (s.held[1 - t] - s.held[t]);
  // May player t stand on, or strike whoever stands on, cell n coming from c?
  function open(s, t, c, n) {
    if (n === s.flag[t]) return false;
    if (n !== s.pos[1 - t]) return true;
    return (s.R.carrierAttacks || !s.held[t]) && (!s.R.safe || !!s.held[1 - t]) && edge(s, t, c, n) >= 0;
  }

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap) { const to = leapTo(s, c, d); if (to >= 0 && open(s, t, c, to)) out.push(LEAP * 4 + d); }
      if (R.farBreak && s.left >= R.breakCost) {
        const m = farPiece(s, c, d);
        if (m >= 0 && (m !== foe || !R.safe || s.held[1 - t])) out.push(FAR * 4 + d);
      }
      if (s.kind[n] !== EMPTY) {
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && open(s, t, c, n)) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && s.ht[n] <= standing(s, c) + R.breakUp && (n !== foe || !R.safe || s.held[1 - t])) out.push(BREAK * 4 + d);
      } else {
        const h = joint(s, c, d);
        if (h < 0 || (s.held[t] && !R.carrierBuilds)) continue;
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
    const type = a >> 2;
    if (type !== STEP && type !== LEAP) return -1;
    const t = s.turn, c = s.pos[t], n = type === LEAP ? leapTo(s, c, a & 3) : s.g.near[c * 4 + a];
    if (n !== s.pos[1 - t]) return -1;
    return edge(s, t, c, n) >= 1 ? 1 : s.R.evenChance;
  }

  // Actions in a turn, now.
  const pace = s => s.R.actions + (s.R.pace ? (s.clock / s.R.pace) | 0 : 0);
  // To its starting tile, or the middle of its platform if the other player stands there. A carried flag flies back.
  function sendHome(s, t) {
    const h = s.home[t], foe = s.pos[1 - t];
    if (s.held[t]) { s.held[t] = s.burn[t] = 0; if (s.log) s.log.push({ type: 'flagLost', team: t }); }
    s.pos[t] = foe === h ? (t ? h + 1 : h - 1) : h;
  }
  // t has just arrived on its tile: take the flag, or bring it in. True if that ended the point.
  function arrive(s, t) {
    const n = s.pos[t];
    if (!s.held[t] && n === s.flag[1 - t]) { s.held[t] = 1; s.burn[t] = s.R.burn; s.touch = t + 1; if (s.R.surge) s.left = pace(s); if (s.log) s.log.push({ type: 'steal', team: t }); }
    if (s.held[t] && s.base[n] === t) { givePoint(s, t, 'flag'); return true; }
    return false;
  }
  function resetBoth(s) { s.touch = s.held[0] = s.held[1] = s.burn[0] = s.burn[1] = 0; s.pos[0] = s.home[0]; s.pos[1] = s.home[1]; }
  function passTurn(s) {
    if (s.burn[s.turn] && --s.burn[s.turn] === 0) {
      if (s.log) s.log.push({ type: 'burnt', team: s.turn });
      sendHome(s, s.turn);
    }
    s.turn = 1 - s.turn; s.turnNo++; s.clock++; s.left = pace(s);
    if (s.R.clock && s.clock >= s.R.clock) {
      // Rows covered of the round trip: out counts up, and with the flag the way back counts on.
      const L = s.R.length - 1, r0 = L - ((s.pos[0] / s.g.W) | 0), r1 = (s.pos[1] / s.g.W) | 0;
      const blue = s.held[0] ? 2 * L - r0 : r0, red = s.held[1] ? 2 * L - r1 : r1;
      if (s.log) s.log.push({ type: 'clock', blue, red });
      if (s.R.lastTouch) { if (s.touch) givePoint(s, s.touch - 1, 'clock'); else { resetBoth(s); s.clock = 0; s.left = s.R.firstActions; } }
      else if (blue !== red) givePoint(s, blue > red ? 0 : 1, 'clock');
      else { resetBoth(s); s.clock = 0; s.left = s.R.firstActions; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    resetBoth(s);
    s.clock = 0;
    s.turn = 1 - t; s.left = s.R.firstActions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
    const type = a >> 2, d = a & 3, n = type === LEAP ? leapTo(s, c, d) : type === FAR ? farPiece(s, c, d) : s.g.near[c * 4 + d];
    if (type === STEP || type === LEAP) {
      s.left--;
      if (n === s.pos[foe]) {
        if (s.log) s.log.push({ type: 'duel', attacker: t, won: !!won, cell: n });
        if (!won) { sendHome(s, t); passTurn(s); return s; }
        sendHome(s, foe); // the winner stays where it is
        passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (arrive(s, t)) return s;
    } else if (type === BREAK || type === FAR) {
      if (type === FAR && s.log) s.log.push({ type: 'farBreak' });
      s.left -= s.R.breakCost;
      s.stock[t] += priceAt(s.ht[n]);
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
  // Actions player t needs to finish the whole trip if nobody interferes: out to the flag
  // (building, climbing and breaking on the way), then back to its own platform over what
  // stands after that. Drops taken on the way out must be climbed again on the way back.
  const seen = new Int32Array(4096), from = new Int32Array(4096), buckets = Array.from({ length: 64 }, () => new Int32Array(1024)), fill = new Int32Array(64);
  const pfrom = Array.from({ length: 64 }, () => new Int32Array(1024));
  const vk = new Uint8Array(512), vh = new Int8Array(512);
  let stamp = 0, last = 0;
  function put(cost, x, prev) { const i = fill[cost]; if (cost < 64 && i < 1000) { buckets[cost][i] = x; pfrom[cost][i] = prev; fill[cost] = i + 1; } }
  // Cheapest way over the board kind/ht from a cell to cell `goal`, or to any tile of its own platform if goal < 0.
  function trip(s, kind, ht, start, goal, me, foeAt) {
    const near = s.g.near, H = 8, base = s.base, brk = s.R.breakCost + 2, top = s.R.maxHeight, block = s.flag[me];
    stamp++;
    fill.fill(0);
    put(0, start * H + ht[start], -1);
    for (let cost = 0; cost < 60; cost++) {
      for (let i = 0; i < fill[cost]; i++) {
        const x = buckets[cost][i];
        if (seen[x] === stamp) continue;
        seen[x] = stamp; from[x] = pfrom[cost][i];
        const c = x >> 3, h = x & 7;
        if (goal < 0 ? base[c] === me : c === goal) { last = x; return cost; }
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          if (s.R.leap && real && o > 0 && n !== foeAt) { // over the next cell, down onto something lower
            const m = near[n * 4 + d];
            if (m >= 0 && m !== block && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
              && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o && seen[m * H + ht[m]] !== stamp) put(cost + (m === foeAt ? 1 + TUNE.foe : 1), m * H + ht[m], x);
          }
          if (n === block) continue;
          let to = -1, price = 0;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0 && ht[n] !== o) { to = n * H + o; price = brk; } // ht equal: side of a ramp, go round
          } else {
            to = n * H + o; price = 2; // level first: a flat way out is also a way back
          }
          if (n === foeAt) price += TUNE.foe;
          if (to >= 0 && seen[to] !== stamp) put(cost + price, to, x);
          if (kn === EMPTY && o < top && seen[to + 1] !== stamp) put(cost + 2, to + 1, x);
        }
      }
    }
    return 60;
  }
  function distance(s, t) {
    const foe = 1 - t, at = s.pos[foe];
    if (s.held[t]) {
      const back = trip(s, s.kind, s.ht, s.pos[t], -1, t, at);
      if (!s.burn[t]) return back;
      const time = s.turn === t ? s.left + (s.burn[t] - 1) * pace(s) : s.burn[t] * pace(s);
      return back <= time ? back : Math.min(60, back + 2 * s.R.length); // too late: it will all have to be done again
    }
    const out = trip(s, s.kind, s.ht, s.pos[t], s.flag[foe], t, at);
    if (out >= 60) return 60;
    vk.set(s.kind); vh.set(s.ht);
    // Lay down what the way out would have built, then find the way back over it.
    for (let x = last; x >= 0; x = from[x]) {
      const c = x >> 3, h = x & 7, p = from[x];
      if (p < 0 || (s.kind[c] !== EMPTY && s.ht[c] === h)) continue;
      const pc = p >> 3, ph = p & 7, d = c === pc - s.g.W ? 0 : c === pc + 1 ? 1 : c === pc + s.g.W ? 2 : 3;
      const o = s.kind[pc] === RAMP + d && s.ht[pc] === ph ? ph + 1 : ph;
      if (h > o) { vk[c] = RAMP + d; vh[c] = o; } else { vk[c] = FLOOR; vh[c] = h; }
    }
    return Math.min(60, out + trip(s, vk, vh, s.flag[foe], -1, t, -1));
  }

  const TUNE = { ahead: 0.35, tempo: 0.25, stock: 0.02, foe: 3, touch: 2.5 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const lead = distance(s, 1) - distance(s, 0);
    const mover = (s.turn === 0 ? 1 : -1) * s.left / 3;
    let z = TUNE.ahead * lead + TUNE.tempo * 2 * mover * 1.5 + TUNE.stock * (s.stock[0] - s.stock[1]);
    if (s.touch && s.R.lastTouch && s.R.clock) { const c = s.clock / s.R.clock; z += (s.touch === 1 ? 1 : -1) * TUNE.touch * c * c; }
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
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1] + s.held[0] * 256 + s.held[1] * 512, s.clock + s.burn[0] * 256 + s.burn[1] * 8192 + s.touch * 262144]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  function marks(s) {
    return [0, 1].map(t => ({ cell: s.held[1 - t] ? s.pos[1 - t] : s.flag[t], kind: 'flag', team: t, label: s.held[1 - t] ? s.burn[1 - t] : '' }));
  }
  const INFO = { name: 'High flag', tagline: 'Capture the flag, where height wins fights.',
    hintGoal: true, // shown in the hint line
    goal: s => (s.held[s.turn] ? 'You have the flag: get back to your own platform.' : 'Take the flag from the far platform and bring it home.'),
    rules: [
      'Step onto the other side\'s flag to take it, then reach any tile of your own platform to score. First to 3. Builds stay after a point.',
      'You have 3 actions a turn. Moving one tile costs 1, building costs 1, breaking costs 2. Taking the flag gives you a full set of actions again.',
      'Build a floor or a ramp on an empty tile next to you, joined to the tile you stand on. It costs 1 build point plus its height, and whoever breaks it gets those points.',
      'Walk level, go up a ramp, or drop down. You can never climb without a ramp, so check that your way out is also a way back.',
      'Only a player carrying a flag can be attacked, or dropped by breaking the tile under them. Anyone else just stands in the way.',
      'Leap (1 action): from above, jump in a straight line over one tile onto something at least a level lower. You can\'t leap over a player or over anything higher than you.',
      'Break a neighbouring piece that is not higher than your feet, or, two tiles away in a straight line, one at least a level lower.',
      'Step or leap onto a flag carrier to strike. From a full level above it always wins, otherwise 30%, and never from below. Carrying a flag counts as standing one level lower, so on level ground a strike on a carrier always wins, unless you carry a flag too. The loser goes home and the turn ends.',
      'A carrier who is sent home loses the flag, and it flies back to its place. You have 4 of your own turns to bring it in, counting the one you took it in, or you are sent home without it.',
      'Every 6 turns without a point, both sides get one more action a turn. After 40 turns, the point goes to whoever took a flag last.',
      'You can\'t step on the tile your own flag belongs to, even while it is gone. So a thief is safe there until they leave it.',
    ] };

  const api = { INFO, marks, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, leapTo, farPiece, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
