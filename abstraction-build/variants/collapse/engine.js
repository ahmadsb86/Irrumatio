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
    duelChance: 0.5,         // attacker's chance on level ground; where the chance is 0 the step is not allowed
    heightEdge: 0.5,         // added per level the attacker stands above the defender
    pointsToWin: 3,
    clock: 30,               // turns without a point: whoever is further along gets it (tie: nobody)
    support: 3,              // 0: pieces float. 1: joined to either platform. 2: joined to its owner's platform.
                             // 3: joined to its owner's platform through its owner's own pieces
    rocks: [[1, 5, 0, 1], [3, 4, 2, 1], [5, 3, 0, 1]], // column, row, height, stones a turn
    scar: 8,                 // turns nothing can be built where a piece was broken (99: until the next point)
    net: true,               // true: each turn pays only the lead in linked rocks, so a tie pays nobody
    goal: 5,                 // stones that make a point
    firstActions: 2,         // the very first turn of the match is shorter, to make up for moving first
    fallTo: 'owner',         // who gets the points of pieces that fall: 'owner', 'cutter' or 'nobody'
    pillar: 0,               // above 0: a pillar action exists and costs this many points; a pillar piece holds itself up
    lateBreak: 0,            // above 0: this many turns without a point and nothing can be broken any more
    wipe: true,              // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20, PILLAR = 24;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end', 'pillar'];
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
      post: new Uint8Array(g.N),          // 1: a pillar holds this piece up
      base: new Int8Array(g.N).fill(-1),  // whose end platform it is
      rock: new Uint8Array(g.N),          // a neutral unbreakable rock nobody can stand on: stones it pays a turn
      scar: new Int16Array(g.N),         // the turn number until which nothing can be built here
      stones: [0, 0],
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0],
      turn: 0, left: R.firstActions, turnNo: 1, clock: 0, winner: -1,
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    for (const [x, y, h, pay] of R.rocks) {
      const c = y * R.width + x;
      s.kind[c] = FLOOR; s.ht[c] = h; s.rock[c] = pay;
    }
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), post: s.post.slice(), base: s.base, rock: s.rock, scar: s.scar.slice(), stones: s.stones.slice(),
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, winner: s.winner, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own); to.post.set(s.post); to.scar.set(s.scar); to.stones[0] = s.stones[0]; to.stones[1] = s.stones[1];
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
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
    return n >= 0 && s.kind[n] !== EMPTY && !s.rock[n] && outHeight(s, c, d) >= inHeight(s, n, opp(d));
  };
  const priceAt = h => 1 + h;

  // ---- support ----
  // Marks every piece joined, through ends that meet at one height, to platform t (or to any, t = -1) or to a pillar.
  const held = new Int32Array(1024), queue = new Int16Array(1024);
  let round = 0;
  function markHeld(s, t) {
    const N = s.g.N, near = s.g.near;
    const pure = s.R.support === 3;
    let end = 0;
    round++;
    for (let c = 0; c < N; c++) if ((s.base[c] >= 0 && (t < 0 || s.base[c] === t)) || s.post[c]) { held[c] = round; queue[end++] = c; }
    for (let i = 0; i < end; i++) {
      const c = queue[i];
      for (let d = 0; d < 4; d++) {
        const n = near[c * 4 + d];
        if (n < 0 || held[n] === round || s.kind[n] === EMPTY || (pure && s.own[n] !== t && !s.rock[n])) continue;
        const h = joint(s, c, d);
        if (h >= 0 && h === joint(s, n, opp(d))) { held[n] = round; if (!s.rock[n]) queue[end++] = n; }
      }
    }
    return round;
  }
  function removePiece(s, c) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; s.post[c] = 0; }
  // Drops everything that lost its support; returns how many pieces fell.
  function collapse(s, cutter) {
    let fell = 0;
    if (!s.R.support) return 0;
    for (let again = true; again;) {
      again = false;
      for (let t = 0; t < (s.R.support >= 2 ? 2 : 1); t++) {
        markHeld(s, s.R.support >= 2 ? t : -1);
        for (let c = 0; c < s.g.N; c++) {
          if (s.kind[c] === EMPTY || s.base[c] >= 0 || s.rock[c] || held[c] === round || (s.R.support >= 2 && s.own[c] !== t)) continue;
          const to = s.R.fallTo === 'owner' ? s.own[c] : s.R.fallTo === 'cutter' ? cutter : -1;
          if (to >= 0) s.stock[to] += priceAt(s.ht[c]);
          removePiece(s, c); fell++;
          again = s.R.support === 2;
        }
      }
    }
    return fell;
  }

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near;
    // With owner support, a piece built off the other side's structure needs a joined way back to your platform.
    const footing = R.support < 2 || s.own[c] === t || s.base[c] === t || ((R.support === 2 || s.rock[c]) && markHeld(s, t) === held[c]), stock = footing ? s.stock[t] : -1;
    const canBreak = s.left >= R.breakCost && !(R.lateBreak && s.clock >= R.lateBreak);
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (s.kind[n] !== EMPTY) {
        if (!s.rock[n] && outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || chance(s, d) > 0)) out.push(d);
        if (canBreak && s.base[n] < 0 && !s.rock[n] && s.ht[n] <= standing(s, c) + 1) out.push(BREAK * 4 + d);
      } else if (!s.scar[n]) {
        const h = joint(s, c, d);
        if (h < 0) continue;
        if (stock >= priceAt(h)) {
          out.push(BUILD_FLOOR * 4 + d);
          if (h < R.maxHeight) out.push(RAMP_UP * 4 + d);
        }
        if (h > 0 && stock >= priceAt(h - 1)) out.push(RAMP_DOWN * 4 + d);
      }
    }
    if (R.pillar && s.own[c] === t && !s.post[c] && s.stock[t] >= R.pillar) out.push(PILLAR);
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

  // What the rocks joined to t's platform are worth. A rock joined to both sides counts for both.
  function linkedWorth(s, t) {
    const mine = markHeld(s, t);
    let sum = 0;
    for (const [x, y, , pay] of s.R.rocks) if (held[y * s.g.W + x] === mine) sum += pay;
    return sum;
  }
  // Stones player t collects now. With `net` only a lead in linked rocks pays.
  const income = (s, t) => Math.max(0, linkedWorth(s, t) - (s.R.net ? linkedWorth(s, 1 - t) : 0));
  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    s.turn = 1 - s.turn; s.left = s.R.actions; s.turnNo++; s.clock++;
    if (s.R.scar) for (let c = 0; c < s.g.N; c++) if (s.scar[c] && s.scar[c] <= s.turnNo) s.scar[c] = 0;
    if (s.R.support === 3 && s.R.rocks.length) {
      s.stones[s.turn] += income(s, s.turn);
      if (s.stones[s.turn] >= s.R.goal) { if (s.log) s.log.push({ type: 'stonePoint' }); givePoint(s, s.turn, 'stones'); return; }
    }
    if (s.R.clock && s.clock >= s.R.clock) {
      const blue = s.R.length - 1 - ((s.pos[0] / s.g.W) | 0), red = (s.pos[1] / s.g.W) | 0;
      if (s.log) s.log.push({ type: 'clock', blue, red });
      const more = s.stones[0] - s.stones[1] || blue - red;
      if (more) givePoint(s, more > 0 ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0; s.stones[0] = s.stones[1] = 0; s.scar.fill(0);
    s.turn = 1 - t; s.left = s.R.actions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0 && !s.rock[c]) removePiece(s, c);
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
    if (a === PILLAR) {
      s.left--; s.stock[t] -= s.R.pillar; s.post[c] = 1;
      if (s.left <= 0) passTurn(s);
      return s;
    }
    const type = a >> 2, d = a & 3, n = s.g.near[c * 4 + d];
    if (type === STEP) {
      s.left--;
      if (n === s.pos[foe]) {
        if (s.log) s.log.push({ type: 'duel', attacker: t, won: !!won, cell: n });
        if (!won) { sendHome(s, t); passTurn(s); return s; }
        sendHome(s, foe);
        s.pos[t] = n;
        if (s.base[n] === foe) givePoint(s, t, 'walk'); else passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (s.base[n] === foe) { givePoint(s, t, 'walk'); return s; }
    } else if (type === BREAK) {
      s.left -= s.R.breakCost;
      s.stock[t] += priceAt(s.ht[n]);
      if (s.post[n]) s.stock[t] += s.R.pillar;
      removePiece(s, n);
      if (s.R.scar) s.scar[n] = s.turnNo + s.R.scar;
      const fell = collapse(s, t);
      if (s.log && fell) { s.log.push({ type: 'collapse', cell: n, fell }); for (let i = 0; i < fell; i++) s.log.push({ type: 'pieceFell' }); }
      for (const p of [foe, t]) if (s.kind[s.pos[p]] === EMPTY) {
        if (s.log) { s.log.push({ type: 'fall', team: p, cell: s.pos[p] }); if (s.pos[p] !== n) s.log.push({ type: p === t ? 'fellSelf' : 'fellByCollapse' }); }
        sendHome(s, p);
      }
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
          if (n < 0 || s.rock[n]) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          let to = -1, price = 0;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0 && !s.rock[n]) {
              to = n * H + o; price = brk;
              if (ht[n] === o && fill[cost + brk] < 1000) { to = -1; } // side of a ramp: same id as the real piece, go round
            }
          } else {
            to = n * H + o; price = s.scar[n] ? 5 : 2;
            if (o < top && seen[to + 1] !== stamp && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to + 1;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to;
        }
      }
    }
    return 60;
  }

  // Pieces player t still has to build to join each rock to t's platform (6 = 6 or more).
  // Enemy pieces in the way count as 3. Returns them in the order of R.rocks.
  function links(s, t, out) {
    const near = s.g.near, kind = s.kind, ht = s.ht, own = s.own, top = s.R.maxHeight, FAR = 6;
    stamp++;
    fill.fill(0, 0, 12);
    const put = (x, cost) => { if (cost < FAR && seen[x] !== stamp && fill[cost] < 1000) buckets[cost][fill[cost]++] = x; };
    const rocks = s.R.rocks, W = s.g.W;
    for (let i = 0; i < rocks.length; i++) out[i] = FAR;
    for (let c = 0; c < s.g.N; c++) if (s.base[c] === t) put(c * 8, 0);
    let left = rocks.length;
    for (let cost = 0; cost < FAR && left; cost++) for (let i = 0; i < fill[cost]; i++) {
      const x = buckets[cost][i];
      if (seen[x] === stamp) continue;
      seen[x] = stamp;
      const c = x >> 3, h = x & 7, solid = kind[c] !== EMPTY && (own[c] === t || s.base[c] === t || s.rock[c]) && ht[c] === h;
      if (s.rock[c]) for (let j = 0; j < rocks.length; j++) if (rocks[j][1] * W + rocks[j][0] === c) { out[j] = cost; left--; }
      if (s.rock[c]) continue; // a rock carries nothing further
      for (let d = 0; d < 4; d++) {
        const n = near[c * 4 + d];
        if (n < 0 || s.base[n] >= 0) continue;
        const o = solid ? joint(s, c, d) : h;
        if (o < 0) continue;
        if (kind[n] !== EMPTY && (own[n] === t || s.rock[n])) { if (joint(s, n, opp(d)) === o) put(n * 8 + ht[n], cost); }
        else {
          const p = cost + (kind[n] !== EMPTY ? 4 : s.scar[n] ? 3 : 1);
          put(n * 8 + o, p);                    // a floor
          if (o < top) put(n * 8 + o + 1, p);   // a ramp up: it is left one level higher
          if (o > 0) put(n * 8 + o - 1, p);
        }
      }
    }
    return out;
  }

  const TUNE = { ahead: 0.12, near: 1.2, tempo: 0.15, stock: 0.03, stones: 0.4, turns: 4, fade: 0.6 };
  const linkA = new Int8Array(16), linkB = new Int8Array(16);
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const db = distance(s, 0), dr = distance(s, 1), mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    let z = TUNE.ahead * (dr - db) + TUNE.near * (Math.exp(-db / 3) - Math.exp(-dr / 3)) * 2 + TUNE.tempo * mover + TUNE.stock * (s.stock[0] - s.stock[1]);
    if (s.R.support === 3 && s.R.rocks.length) {
      links(s, 0, linkA); links(s, 1, linkB);
      let rate = 0;
      for (let i = 0; i < s.R.rocks.length; i++) {
        const p = Math.pow(TUNE.fade, linkA[i]), q = Math.pow(TUNE.fade, linkB[i]);
        rate += s.R.rocks[i][3] * (p - q); // p(1-q) - q(1-p): a rock both sides hold pays nobody
      }
      const a = s.stones[0], b = s.stones[1], need = s.R.goal - Math.max(a, b);
      z += TUNE.stones * (8 / s.R.goal) * ((a - b) * (1 + 3 / (need + 1)) + TUNE.turns * rate);
    }
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + s.post[c] * 128 + 1 : s.scar[c] * 256;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.stones[0] * 64 + s.stones[1]]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  const INFO = { name: 'Collapse', tagline: 'Cut the right piece and the rest comes down.', rules: [] };
  function marks(s) {
    const out = [];
    for (let c = 0; c < s.g.N; c++) if (s.post[c]) out.push({ cell: c, kind: 'dot', team: s.own[c], label: 'pillar' });
      else if (s.scar[c]) out.push({ cell: c, kind: 'crack', team: -1, label: String(s.scar[c] - s.turnNo) });
      else if (s.rock[c]) out.push({ cell: c, kind: 'crown', team: -1, label: String(s.rock[c]) });
    return out;
  }

  const api = { DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, PILLAR, INFO, marks, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
