// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const DEFAULT_RULES = {
    width: 17, length: 13,    // columns, and rows from one end to the other
    baseWidth: 3,            // each player's end platform: that many unbreakable floors
    actions: 4,              // per turn
    breakCost: 2,            // actions to break a piece
    loot: true,              // the breaker gets the piece's build points
    maxHeight: 3,
    stock: 24,               // build points each; a piece costs 1 + its height, the breaker gets them
    wage: 4,                 // build points at the start of each of your turns
    stockMax: 30,            // never more than this from the wage
    reach: [0, 1, 2, 3],     // how far a tower overlooks, by height. A tower is a floor joined to its owner's platform by their own pieces
    baseReach: 2,            // your platform overlooks this far
    claim: 1,                // on ground the other side overlooks more strongly you can only build below this height (9: anything)
    gate: true,              // around the other platform (baseReach steps) even that is not allowed: you need a tower as strong there
    barren: 5,               // this many middle columns count for nothing as ground
    goal: 400,               // every turn that ends moves the light by the lead in ground; this far is a point (0: off)
    idle: 20,                // every action you leave unused moves the light this far toward the other side
    run: true,               // one action takes you along a straight line of your own pieces, to its end or a side branch
    beam: 3,                 // one action also lays a straight row of up to this many floors at your height (0: off)
    fall: false,             // true: pieces cut off from their owner's platform fall when a turn ends
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    leapCost: 1,
    farBreak: true,          // from height h you can also break the other side's nearest piece in a straight line, 2 to h + 1 cells away, if it is a level or more lower
    breakUp: 3,              // how far above your feet you can break
    pointsToWin: 2,
    clock: 80,               // turns without a point: it goes to whoever has the light, then whoever is further along
    wipe: true,              // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20, LEAP = 6, FAR = 7, RUN = 8, BEAM = 9;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end', 'leap', 'break', 'run', 'beam'];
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
      turn: 0, left: R.actions, turnNo: 1, clock: 0, light: 0, winner: -1,
      // light: how far the light is toward Blue (+) or Red (-)
      door: new Int8Array(g.N).fill(-1),  // whose platform is within baseReach steps
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    if (R.gate) for (let c = 0; c < g.N; c++) for (let b = 0; b < g.N; b++) if (s.base[b] >= 0
      && Math.abs(c % R.width - b % R.width) + Math.abs(((c / R.width) | 0) - ((b / R.width) | 0)) <= R.baseReach) s.door[c] = s.base[b];
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, light: s.light, winner: s.winner, door: s.door, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.light = s.light; to.winner = s.winner;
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

  // The enemy piece that can be broken from above through side d, or -1: the nearest one 2 to height + 1 cells away.
  function farPiece(s, c, d) {
    const near = s.g.near, o = outHeight(s, c, d), foe = 1 - s.turn;
    let n = near[c * 4 + d];
    for (let k = 1; n >= 0 && k <= o + 1; k++, n = near[n * 4 + d]) {
      if (s.kind[n] === EMPTY) continue;
      if (k > 1 && s.own[n] === foe && s.ht[n] <= o - 1) return n;
      if (s.ht[n] + (s.kind[n] >= RAMP ? 1 : 0) > o) return -1;
    }
    return -1;
  }
  // Do two neighbouring pieces join, so that you can walk between them at least one way?
  const joins = (s, c, d) => canWalk(s, c, d) || canWalk(s, s.g.near[c * 4 + d], opp(d));
  // Where a run by player t from c through side d ends, or -1 if it is no further than a step.
  function runTo(s, t, c, d) {
    const near = s.g.near, foe = s.pos[1 - t], mine = n => n >= 0 && (s.own[n] === t || s.base[n] === t);
    let x = c, cells = 0;
    for (;;) {
      const n = near[x * 4 + d];
      if (!mine(n) || n === foe || !canWalk(s, x, d)) break;
      x = n; cells++;
      const l = (d + 1) & 3, r = (d + 3) & 3;
      if ((mine(near[x * 4 + l]) && canWalk(s, x, l)) || (mine(near[x * 4 + r]) && canWalk(s, x, r))) break;
    }
    return cells > 1 ? x : -1;
  }
  // ---- ground ----
  // force[t][c]: how strongly t overlooks c. A tower is strongest on its own cell and one weaker per step away.
  const force = [new Int32Array(1024), new Int32Array(1024)], hope = [new Int32Array(1024), new Int32Array(1024)];
  function spread(s, f) {
    const W = s.g.W, N = s.g.N;
    for (let c = 0; c < N; c++) {
      const x = c % W;
      if (x > 0 && f[c - 1] - 1 > f[c]) f[c] = f[c - 1] - 1;
      if (c >= W && f[c - W] - 1 > f[c]) f[c] = f[c - W] - 1;
    }
    for (let c = N - 1; c >= 0; c--) {
      const x = c % W;
      if (x < W - 1 && f[c + 1] - 1 > f[c]) f[c] = f[c + 1] - 1;
      if (c + W < N && f[c + W] - 1 > f[c]) f[c] = f[c + W] - 1;
    }
  }
  function overlook(s, plans) {
    const N = s.g.N, R = s.R;
    for (const t of [0, 1]) {
      const now = links(s, t), mark = linkOf[t], f = force[t], g = hope[t];
      for (let c = 0; c < N; c++) {
        const on = mark[c] === now, k = s.kind[c], h = s.ht[c];
        f[c] = s.base[c] === t ? 1 + R.baseReach : on && k === FLOOR && h > 0 ? 1 + R.reach[h] : 0;
        if (plans) g[c] = !on ? 0 : s.base[c] === t ? f[c] : k >= RAMP ? 3 + R.reach[h + 1] : h ? 2 + R.reach[h] : 2; // a ramp is a tower to be; roads and low towers can grow
      }
      spread(s, f);
      if (plans) spread(s, g);
    }
  }
  const counts = (s, c) => 2 * Math.abs(c % s.g.W - (s.g.W >> 1)) > s.R.barren; // is this cell worth anything as ground?
  // Cells Blue overlooks more strongly, minus those Red does (after overlook).
  function lead(s, f) { let n = 0; for (let c = 0; c < s.g.N; c++) { const x = f[0][c] - f[1][c]; if (x && counts(s, c)) n += x > 0 ? 1 : -1; } return n; }
  // The same with plans, softer: ground counts more the more firmly it is overlooked.
  function outlook(s) { let n = 0; for (let c = 0; c < s.g.N; c++) { const x = hope[0][c] - hope[1][c]; if (x && counts(s, c)) n += x > 3 ? 3 : x < -3 ? -3 : x; } return n / 3; }
  function held(s, t) { overlook(s); let n = 0; for (let c = 0; c < s.g.N; c++) if (force[t][c] > force[1 - t][c] && counts(s, c)) n++; return n; }
  // May t build at height h on c? Uses the last overlook().
  const free = (s, t, c, h) => (h < s.R.claim && s.door[c] !== 1 - t) || force[1 - t][c] <= force[t][c];
  // How many floors a beam from c through side d lays: as many as fit and t can pay for, or 0 if under two.
  function beamCells(s, t, c, d) {
    const h = joint(s, c, d), near = s.g.near;
    if (h < 0) return 0;
    let n = near[c * 4 + d], k = 0;
    while (k < s.R.beam && n >= 0 && s.kind[n] === EMPTY && free(s, t, n, h) && s.stock[t] >= (k + 1) * priceAt(h)) { k++; n = near[n * 4 + d]; }
    return k > 1 ? k : 0;
  }
  // Marks every piece of t that a chain of t's own pieces joins to its platform.
  const linkOf = [new Int32Array(1024), new Int32Array(1024)], stack = new Int32Array(1024);
  let linkStamp = 0;
  function links(s, t) {
    const mark = linkOf[t], near = s.g.near, now = ++linkStamp;
    let n = 0;
    for (let c = 0; c < s.g.N; c++) if (s.base[c] === t) { mark[c] = now; stack[n++] = c; }
    while (n) {
      const c = stack[--n];
      for (let d = 0; d < 4; d++) {
        const x = near[c * 4 + d];
        if (x < 0 || mark[x] === now || s.own[x] !== t || !joins(s, c, d)) continue;
        mark[x] = now; stack[n++] = x;
      }
    }
    return now;
  }
  const ahead = (s, t) => { const r = (s.pos[t] / s.g.W) | 0; return t ? r : s.R.length - 1 - r; };

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    overlook(s);
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap && s.left >= R.leapCost) {
        const to = leapTo(s, c, d);
        if (to >= 0) out.push(LEAP * 4 + d);
      }
      if (R.run && runTo(s, t, c, d) >= 0) out.push(RUN * 4 + d);
      if (R.farBreak && s.left >= R.breakCost && farPiece(s, c, d) >= 0) out.push(FAR * 4 + d);
      if (s.kind[n] !== EMPTY) {
        // Never strike upward.
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || standing(s, c) >= standing(s, n))) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && s.ht[n] <= standing(s, c) + R.breakUp) out.push(BREAK * 4 + d);
      } else {
        const h = joint(s, c, d);
        if (h < 0) continue;
        if (stock >= priceAt(h) && free(s, t, n, h)) {
          out.push(BUILD_FLOOR * 4 + d);
          if (h < R.maxHeight) out.push(RAMP_UP * 4 + d);
          if (R.beam && beamCells(s, t, c, d)) out.push(BEAM * 4 + d);
        }
        if (h > 0 && stock >= priceAt(h - 1) && free(s, t, n, h - 1)) out.push(RAMP_DOWN * 4 + d);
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
    return standing(s, c) - standing(s, n) >= 1 ? 1 : s.R.evenChance;
  }

  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    const R = s.R;
    if (R.fall) for (const t of [0, 1]) {
      const now = links(s, t);
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t && linkOf[t][c] !== now) {
        s.stock[t] += priceAt(s.ht[c]);
        s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1;
        if (s.log) s.log.push({ type: 'pieceFell' });
        for (const p of [0, 1]) if (s.pos[p] === c) { sendHome(s, p); if (s.log) s.log.push({ type: 'fall', team: p, cell: c }); }
      }
    }
    overlook(s);
    const before = s.light;
    s.light += lead(s, force);
    if (s.log && before * s.light < 0) s.log.push({ type: 'lightCrossed' });
    if (R.goal && Math.abs(s.light) >= R.goal) { s.turnNo++; givePoint(s, s.light > 0 ? 0 : 1, 'light'); return; }
    s.turn = 1 - s.turn; s.left = R.actions; s.turnNo++; s.clock++;
    const t = s.turn, more = R.wage;
    if (s.stock[t] < R.stockMax) s.stock[t] = Math.min(R.stockMax, s.stock[t] + more);
    if (R.clock && s.clock >= R.clock) {
      const far = s.light || ahead(s, 0) - ahead(s, 1);
      if (s.log) s.log.push({ type: 'clock' });
      if (far) givePoint(s, far > 0 ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0;
    s.light = 0;
    s.turn = 1 - t; s.left = s.R.actions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { s.light -= (t ? -1 : 1) * s.R.idle * s.left; passTurn(s); return s; }
    const type = a >> 2, d = a & 3, n = type === LEAP ? leapTo(s, c, d) : type === FAR ? farPiece(s, c, d) : type === RUN ? runTo(s, t, c, d) : s.g.near[c * 4 + d];
    if (type === RUN) { s.left--; s.pos[t] = n; }
    else if (type === BEAM) {
      const h = joint(s, c, d);
      overlook(s);
      s.left--;
      for (let k = beamCells(s, t, c, d), x = n; k > 0; k--, x = s.g.near[x * 4 + d]) {
        s.stock[t] -= priceAt(h); s.kind[x] = FLOOR; s.ht[x] = h; s.own[x] = t;
      }
    }
    else if (type === STEP || type === LEAP) {
      s.left -= type === LEAP ? s.R.leapCost : 1;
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
    } else if (type === BREAK || type === FAR) {
      if (type === FAR && s.log) s.log.push({ type: 'farBreak' });
      s.left -= s.R.breakCost;
      if (s.R.loot) s.stock[t] += priceAt(s.ht[n]);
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
    const leap = s.R.leap, leapCost = s.R.leapCost, up = s.R.breakUp;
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
          if (s.R.run && real && (s.own[n] === t || base[n] === t)) {
            const m = runTo(s, t, c, d);
            if (m >= 0 && seen[m * H + ht[m]] !== stamp && fill[cost + 1] < 1000) buckets[cost + 1][fill[cost + 1]++] = m * H + ht[m];
          }
          if (leap && o > 0) { // over the next cell, down onto something lower
            const m = near[n * 4 + d];
            if (m >= 0 && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
              && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o) {
              const id = m * H + ht[m];
              if (seen[id] !== stamp && fill[cost + leapCost] < 1000) buckets[cost + leapCost][fill[cost + leapCost]++] = id;
            }
          }
          let to = -1, price = 0;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0 && ht[n] <= o + up) {
              to = n * H + o; price = brk;
              if (ht[n] === o && fill[cost + brk] < 1000) { to = -1; } // side of a ramp: same id as the real piece, go round
            }
          } else {
            to = n * H + o; price = free(s, t, n, o) ? 2 : 7;
            if (o < top && seen[to + 1] !== stamp && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to + 1;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to;
        }
      }
    }
    return 26; // walled in
  }

  // light: where the light is; ground: the lead now, kept for `turns` more; plans: what ramps and roads could become.
  const TUNE = { near: 2, tempo: 0.3, stock: 0.02, light: 1.2, ground: 2.2, turns: 13, plans: 0.8, race: 8, now: 1.2 };
  // What guess() weighs, Blue minus Red: way to the platform (only a short one counts much: a bridge half way
  // helps both sides), whose turn, material, light, ground, plans, and a point that can be taken this very turn.
  const part = new Float64Array(8);
  function parts(s) {
    overlook(s, true);
    const d0 = distance(s, 0), d1 = distance(s, 1), G = s.R.goal || 1e9, close = d => 1 / (1 + Math.exp((d - TUNE.race) / 2.5));
    const now = lead(s, force);
    part[0] = close(d0) - close(d1);
    part[1] = d1 - d0;
    part[2] = s.turn === 0 ? 1 : -1; // not by actions left: that made every action look like a loss and passing look good
    part[3] = Math.min(12, s.stock[0]) - Math.min(12, s.stock[1]);
    part[4] = s.light / (G * 1.15 - Math.abs(s.light));
    part[5] = now / G;
    part[6] = outlook(s) / G;
    part[7] = s.turn === 0 ? (d0 <= s.left ? 1 : 0) : d1 <= s.left ? -1 : 0;
    return Array.from(part);
  }
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    const x = parts(s), T = TUNE, g = T.ground * T.turns;
    return 1 / (1 + Math.exp(-(T.near * x[0] + 0.02 * x[1] + T.tempo * x[2] + T.stock * x[3] + T.light * x[4]
      + g * (1 - T.plans) * x[5] + g * T.plans * x[6] + T.now * x[7])));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.light]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // Whose ground each cell is.
  function marks(s) {
    overlook(s);
    const out = [];
    for (let c = 0; c < s.g.N; c++) { const x = force[0][c] - force[1][c]; if (x) out.push({ cell: c, kind: 'land', team: x > 0 ? 0 : 1 }); }
    return out;
  }

  const INFO = {
    name: 'Towers',
    tagline: 'Whoever overlooks more of the board wins it. Spread your towers, and guard the roads that feed them.',
    goal: s => `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Ground ${held(s, 0)} – ${held(s, 1)}.`,
    rules: [
      'You have 4 actions a turn. The board is empty except for the two platforms.',
      'Build a floor or ramp on an empty cell beside you, joined to the piece you stand on. It costs 1 build point plus its height; you get 4 points a turn.',
      'A beam lays up to 3 floors in a line for one action, and a run follows your own straight road for one action.',
      'A tower is any floor at height 1 to 3 that a chain of your own pieces joins to your platform. It overlooks as many steps around it as it is high. Cut the chain and it overlooks nothing.',
      'Ground belongs to whoever overlooks it more strongly: a tower is strongest on its own cell and one weaker with every step away. Your platform overlooks 2 steps.',
      'On ground the other side owns you can only build at height 0, and within 2 steps of their platform not even that.',
      'Every turn that ends moves the light by the lead in ground. The five middle columns do not count. At 400 the light is a point.',
      'Every action you leave unused moves the light 20 toward the other side.',
      'Reaching the other platform is a point too.',
      'Break any piece beside you for 2 actions and take its build points. From a tower you also hit their nearest lower piece in a straight line, up to height + 1 cells away. Whoever stood on it goes home.',
      'From above you can leap over one cell onto something lower.',
      'Stepping onto the other player is a duel: a full level above always wins, otherwise 30%. You can never step up at them. The loser goes home.',
      'A point clears the board, and whoever lost it moves first. First to 2 wins. After 80 turns without a point, whoever has the light gets it.',
    ],
  };

  const inner = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells, leapTo, farPiece, runTo, joins, held, overlook, force, free, parts, marks, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };

  const SEARCH = { core: (() => { const module = { exports: {} }; (function () {
// The computer player: Monte Carlo tree search over single actions (step, build,
// break, end turn). It knows no strategy, only the rules and a rough guess of who is
// closer. Duels are real chance events. The same position reached by different move
// orders is shared, so effort goes into genuinely different plans.
// Works with any engine that has the functions of core/engine.js.
(function (root) {
  'use strict';
  const DEFAULTS = {
    explore: 0.25,  // how much to favour rarely tried moves
    trust: 2,       // how many visits the first guess about a move is worth
    hurry: 0.01,    // how much a lead fades per action, so a bot that is ahead cashes it in
    ban: [],        // things this bot never does: 'ramp', 'break', 'floor', 'duel', 'wide' (building outside
                    // the three middle columns). It expects the other side to do them
    luck: 0,        // what it believes about its own duel luck, in log-odds
    jitter: 0,      // blurs the first guess a little (log-odds), differently every game, so games differ
    opening: 0,     // for this many turns, pick among good moves at random so games differ
  };
  // Shifts a chance by log-odds; certain results stay certain.
  const lucky = (p, shift) => (p <= 0 || p >= 1 || !shift ? p : 1 / (1 + ((1 - p) / p) * Math.exp(-shift)));

  // A small seeded random generator, so every simulated game can be repeated.
  function seeded(seed) {
    let a = seed >>> 0;
    return () => {
      a = (a + 0x6d2b79f5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function makeBot(G, rules, options, random) {
    const o = Object.assign({}, DEFAULTS, options), rnd = random || Math.random;
    const salt = (rnd() * 4294967296) | 0, scratch = G.newGame(rules), walk = G.newGame(rules), target = scratch.R.pointsToWin;
    // Blue's chance of winning the match from a score, if every point were a coin flip.
    const match = Array.from({ length: target + 2 }, () => new Float64Array(target + 2));
    for (let b = target + 1; b >= 0; b--) for (let r = target + 1; r >= 0; r--) {
      match[b][r] = b >= target ? 1 : r >= target ? 0 : (match[b + 1][r] + match[b][r + 1]) / 2;
    }
    function value(s) {
      if (s.winner >= 0) return s.winner === 0 ? 1 : 0;
      const b = s.score[0], r = s.score[1];
      let p = G.guess(s);
      if (o.jitter) p = lucky(p, o.jitter * (((Math.imul((G.key(s) % 4294967296) ^ salt, 0x5bd1e995) >>> 8) & 1023) / 511.5 - 1));
      return p * match[b + 1][r] + (1 - p) * match[b][r + 1];
    }

    let table = new Map(), me = 0, deepest = 0, count = 0;
    const node = first => ({ first, n: 0, w: 0, kids: null });
    const banned = (s, a) => {
      if (!o.ban.length || s.turn !== me || a === G.END) return false;
      if (o.ban.includes('duel') && G.chance(s, a) >= 0) return true;
      const name = G.ACTION_NAMES[a >> 2];
      if (o.ban.includes('wide') && (a >> 2 === G.BEAM || (a >> 2 >= G.BUILD_FLOOR && a >> 2 <= G.RAMP_DOWN))) {
        const W = s.g.W, d = a & 3;
        let n = s.g.near[s.pos[me] * 4 + d];
        for (let k = a >> 2 === G.BEAM ? G.beamCells(s, me, s.pos[me], d) : 1; k > 0; k--, n = s.g.near[n * 4 + d]) if (Math.abs(n % W - (W >> 1)) > 1) return true;
      }
      return o.ban.includes(name) || (o.ban.includes('ramp') && name.startsWith('ramp'));
    };
    function reach(s, a, won) {
      G.apply(G.copy(scratch, s), a, won);
      count++;
      const id = G.key(scratch);
      let x = table.get(id);
      if (!x) { x = node(value(scratch)); x.over = scratch.winner >= 0; table.set(id, x); }
      return x;
    }
    function expand(x, s) {
      const kids = [];
      for (const a of G.legal(s)) {
        if (banned(s, a)) continue;
        let p = G.chance(s, a);
        if (p >= 0) p = lucky(p, s.turn === me ? o.luck : -o.luck);
        const kid = { a, p, win: null, lose: null, n: 0, q: 0 };
        if (p !== 0) kid.win = reach(s, a, true);
        if (p >= 0 && p < 1) kid.lose = reach(s, a, false);
        refresh(kid);
        kids.push(kid);
      }
      x.kids = kids;
    }
    const keep = 1 - o.hurry;
    const worth = x => 0.5 + keep * ((x.n ? (x.w + o.trust * x.first) / (x.n + o.trust) : x.first) - 0.5);
    function refresh(k) {
      k.q = !k.lose ? worth(k.win) : !k.win ? worth(k.lose) : k.p * worth(k.win) + (1 - k.p) * worth(k.lose);
    }
    function visit(x, s, depth) {
      let v;
      if (x.over) v = x.first;
      else if (x.n === 0 && depth > 0) v = x.first;
      else {
        if (!x.kids) expand(x, s);
        const kid = choose(x, s);
        // Look at both duel results in proportion to their odds instead of rolling dice.
        const won = !!kid.win && (!kid.lose || kid.win.n * (1 - kid.p) <= kid.lose.n * kid.p);
        G.apply(s, kid.a, won);
        v = visit(won ? kid.win : kid.lose, s, depth + 1);
        refresh(kid);
        kid.n++;
        v = kid.lose && kid.win ? kid.q : 0.5 + keep * (v - 0.5);
      }
      if (depth > deepest) deepest = depth;
      x.n++;
      x.w += v;
      return v;
    }
    function choose(x, s) {
      const b = s.score[0], r = s.score[1], c = o.explore * (match[b + 1][r] - match[b][r + 1]);
      const log = Math.log(x.n + 1), sign = s.turn ? -1 : 1;
      let best = null, top = -Infinity;
      for (const kid of x.kids) {
        const u = sign * kid.q + c * Math.sqrt(log / (kid.n + 1));
        if (u > top) { top = u; best = kid; }
      }
      return best;
    }

    // Returns a search that can be run a little at a time, so a page stays responsive.
    function think(state) {
      if (table.size > 250000) table = new Map();
      me = state.turn;
      deepest = 0;
      const id = G.key(state);
      let top = table.get(id);
      if (!top) table.set(id, top = node(value(state)));
      const sign = me ? -1 : 1;
      const search = {
        top,
        visits(n) { for (let i = 0; i < n; i++) visit(top, G.copy(walk, state), 0); },
        upTo(n) { while (top.n < n) visit(top, G.copy(walk, state), 0); },
        // The most examined move, not the best looking one: it has the most evidence.
        best() {
          if (state.turnNo <= o.opening) {
            const most = Math.max(...top.kids.map(k => k.n)), good = top.kids.filter(k => k.n > most * 0.35);
            let pick = rnd() * good.reduce((t, k) => t + k.n, 0);
            for (const k of good) if ((pick -= k.n) <= 0) return k;
          }
          return top.kids.reduce((x, k) => (k.n > x.n || (k.n === x.n && sign * k.q > sign * x.q) ? k : x));
        },
        blueChance: () => search.best().q,
        depth: () => deepest,
      };
      return search;
    }
    return { think, value, options: o, evals: () => count };
  }

  const api = { makeBot, lucky, seeded, DEFAULTS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildBot = api;
})(typeof window !== 'undefined' ? window : globalThis);

})(); return module.exports; })(), mine: (() => { const module = { exports: {} }; (function () {
// The computer player: Monte Carlo tree search over single actions (step, build,
// break, end turn). It knows no strategy, only the rules and a rough guess of who is
// closer. Duels are real chance events. The same position reached by different move
// orders is shared, so effort goes into genuinely different plans.
// Works with any engine that has the functions of core/engine.js.
(function (root) {
  'use strict';
  const DEFAULTS = {
    explore: 0.25,  // how much to favour rarely tried moves
    mix: 0,         // a position is worth this much of its best well-tried move, the rest the average of all tries
    trust: 2,       // how many visits the first guess about a move is worth
    hurry: 0.01,    // how much a lead fades per action, so a bot that is ahead cashes it in
    ban: [],        // things this bot never does: 'ramp', 'break', 'floor', 'duel', 'wide' (building outside
                    // the three middle columns). It expects the other side to do them
    luck: 0,        // what it believes about its own duel luck, in log-odds
    jitter: 0,      // blurs the first guess a little (log-odds), differently every game, so games differ
    opening: 0,     // for this many turns, pick among good moves at random so games differ
  };
  // Shifts a chance by log-odds; certain results stay certain.
  const lucky = (p, shift) => (p <= 0 || p >= 1 || !shift ? p : 1 / (1 + ((1 - p) / p) * Math.exp(-shift)));

  // A small seeded random generator, so every simulated game can be repeated.
  function seeded(seed) {
    let a = seed >>> 0;
    return () => {
      a = (a + 0x6d2b79f5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function makeBot(G, rules, options, random) {
    const o = Object.assign({}, DEFAULTS, options), rnd = random || Math.random;
    const salt = (rnd() * 4294967296) | 0, scratch = G.newGame(rules), walk = G.newGame(rules), target = scratch.R.pointsToWin;
    // Blue's chance of winning the match from a score, if every point were a coin flip.
    const match = Array.from({ length: target + 2 }, () => new Float64Array(target + 2));
    for (let b = target + 1; b >= 0; b--) for (let r = target + 1; r >= 0; r--) {
      match[b][r] = b >= target ? 1 : r >= target ? 0 : (match[b + 1][r] + match[b][r + 1]) / 2;
    }
    function value(s) {
      if (s.winner >= 0) return s.winner === 0 ? 1 : 0;
      const b = s.score[0], r = s.score[1];
      let p = G.guess(s);
      if (o.jitter) p = lucky(p, o.jitter * (((Math.imul((G.key(s) % 4294967296) ^ salt, 0x5bd1e995) >>> 8) & 1023) / 511.5 - 1));
      return p * match[b + 1][r] + (1 - p) * match[b][r + 1];
    }

    let table = new Map(), me = 0, deepest = 0, count = 0;
    const node = first => ({ first, n: 0, w: 0, kids: null, top: -1 }); // top: the value of its best well-tried move, once known
    const banned = (s, a) => {
      if (!o.ban.length || s.turn !== me || a === G.END) return false;
      if (o.ban.includes('duel') && G.chance(s, a) >= 0) return true;
      const name = G.ACTION_NAMES[a >> 2];
      if (o.ban.includes('wide') && (a >> 2 === G.BEAM || (a >> 2 >= G.BUILD_FLOOR && a >> 2 <= G.RAMP_DOWN))) {
        const W = s.g.W, d = a & 3;
        let n = s.g.near[s.pos[me] * 4 + d];
        for (let k = a >> 2 === G.BEAM ? G.beamCells(s, me, s.pos[me], d) : 1; k > 0; k--, n = s.g.near[n * 4 + d]) if (Math.abs(n % W - (W >> 1)) > 1) return true;
      }
      return o.ban.includes(name) || (o.ban.includes('ramp') && name.startsWith('ramp'));
    };
    function reach(s, a, won) {
      G.apply(G.copy(scratch, s), a, won);
      count++;
      const id = G.key(scratch);
      let x = table.get(id);
      if (!x) { x = node(value(scratch)); x.over = scratch.winner >= 0; table.set(id, x); }
      return x;
    }
    function expand(x, s) {
      const kids = [];
      for (const a of G.legal(s)) {
        if (banned(s, a)) continue;
        let p = G.chance(s, a);
        if (p >= 0) p = lucky(p, s.turn === me ? o.luck : -o.luck);
        const kid = { a, p, win: null, lose: null, n: 0, q: 0 };
        if (p !== 0) kid.win = reach(s, a, true);
        if (p >= 0 && p < 1) kid.lose = reach(s, a, false);
        refresh(kid);
        kids.push(kid);
      }
      x.kids = kids;
    }
    const keep = 1 - o.hurry;
    // The average alone punishes whoever has many poor moves to try, which makes handing over the turn look good.
    const mean = x => (x.n ? (x.w + o.trust * x.first) / (x.n + o.trust) : x.first);
    const worth = x => 0.5 + keep * ((x.top < 0 ? mean(x) : (1 - o.mix) * mean(x) + o.mix * x.top) - 0.5);
    function settle(x, sign) {
      let most = 0, best = -Infinity;
      for (const k of x.kids) if (k.n > most) most = k.n;
      for (const k of x.kids) if (k.n >= most * 0.3 && sign * k.q > best) best = sign * k.q;
      x.top = sign * best;
    }
    function refresh(k) {
      k.q = !k.lose ? worth(k.win) : !k.win ? worth(k.lose) : k.p * worth(k.win) + (1 - k.p) * worth(k.lose);
    }
    function visit(x, s, depth) {
      let v;
      if (x.over) v = x.first;
      else if (x.n === 0 && depth > 0) v = x.first;
      else {
        if (!x.kids) expand(x, s);
        const kid = choose(x, s), sign = s.turn ? -1 : 1;
        // Look at both duel results in proportion to their odds instead of rolling dice.
        const won = !!kid.win && (!kid.lose || kid.win.n * (1 - kid.p) <= kid.lose.n * kid.p);
        G.apply(s, kid.a, won);
        v = visit(won ? kid.win : kid.lose, s, depth + 1);
        refresh(kid);
        kid.n++;
        if (o.mix) settle(x, sign);
        v = kid.lose && kid.win ? kid.q : 0.5 + keep * (v - 0.5);
      }
      if (depth > deepest) deepest = depth;
      x.n++;
      x.w += v;
      return v;
    }
    function choose(x, s) {
      const b = s.score[0], r = s.score[1], c = o.explore * (match[b + 1][r] - match[b][r + 1]);
      const log = Math.log(x.n + 1), sign = s.turn ? -1 : 1;
      let best = null, top = -Infinity;
      for (const kid of x.kids) {
        const u = sign * kid.q + c * Math.sqrt(log / (kid.n + 1));
        if (u > top) { top = u; best = kid; }
      }
      return best;
    }

    // Returns a search that can be run a little at a time, so a page stays responsive.
    function think(state) {
      if (table.size > 250000) table = new Map();
      me = state.turn;
      deepest = 0;
      const id = G.key(state);
      let top = table.get(id);
      if (!top) table.set(id, top = node(value(state)));
      const sign = me ? -1 : 1;
      const search = {
        top,
        visits(n) { for (let i = 0; i < n; i++) visit(top, G.copy(walk, state), 0); },
        upTo(n) { while (top.n < n) visit(top, G.copy(walk, state), 0); },
        // The most examined move, not the best looking one: it has the most evidence.
        best() {
          if (state.turnNo <= o.opening) {
            const most = Math.max(...top.kids.map(k => k.n)), good = top.kids.filter(k => k.n > most * 0.35);
            let pick = rnd() * good.reduce((t, k) => t + k.n, 0);
            for (const k of good) if ((pick -= k.n) <= 0) return k;
          }
          return top.kids.reduce((x, k) => (k.n > x.n || (k.n === x.n && sign * k.q > sign * x.q) ? k : x));
        },
        blueChance: () => search.best().q,
        depth: () => deepest,
      };
      return search;
    }
    return { think, value, options: o, evals: () => count };
  }

  const api = { makeBot, lucky, seeded, DEFAULTS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildBot = api;
})(typeof window !== 'undefined' ? window : globalThis);

})(); return module.exports; })() };
  const games = new WeakMap();
  let real = null, move = -1, unique = 1;
  function decide(s) {
    let g = games.get(s.R);
    if (!g) { const rnd = SEARCH.core.seeded((s.R.seed || 1) * 104729 + 7); games.set(s.R, g = s.R.bots.map(b => ({ v: b.v, bot: SEARCH[b.s || 'core'].makeBot(inner, Object.assign({}, s.R, { bots: null }), Object.assign({ opening: 6, jitter: 0.25 }, b.o), rnd) }))); }
    const t = g[s.turn], c = inner.clone(s), th = t.bot.think(c);
    th.upTo(t.v); move = th.best().a; real = String(inner.key(s));
  }
  const api = Object.assign({}, inner, { inner,
    key: s => { if (!s.R.bots) return inner.key(s); if (s.log) decide(s); return unique++; },
    legal: (s, out) => (s.R.bots && real === String(inner.key(s)) ? [move] : inner.legal(s, out)),
    guess: s => (s.R.bots ? 0.5 : inner.guess(s)) });
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
