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
    first: 2,                // actions in the turn that opens a point, to make up for going first
    fall: true,              // pieces cut off from their owner's platform fall when that owner's turn ends: one turn to repair
    evenChance: 0.2,         // attacker's chance when less than a full level above; a full level always wins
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
      turn: 0, left: R.first, turnNo: 1, clock: 0, light: 0, winner: -1,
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
    if (R.fall) {
      const t = s.turn, now = links(s, t);
      let fell = 0;
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t && linkOf[t][c] !== now) {
        s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; fell++;
        if (s.log) s.log.push({ type: 'pieceFell' });
        for (const p of [0, 1]) if (s.pos[p] === c) { sendHome(s, p); if (s.log) s.log.push({ type: 'fall', team: p, cell: c }); }
      }
      if (s.log && fell) s.log.push({ type: fell > 5 ? 'bigCollapse' : 'smallCollapse' });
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
    s.turn = 1 - t; s.left = s.R.first; // whoever was scored on moves first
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

  // How sound t's structure is. One walk through it finds every piece that others hang on (a cut of it
  // drops them); sound[c] is then a rough chance that nothing c hangs on is cut, given how near the other player is.
  const num = new Int32Array(1024), low = new Int32Array(1024), order = new Int32Array(1024), par = new Int32Array(1024);
  const sound = [new Float64Array(1024), new Float64Array(1024)];
  let S = null, T = 0, count = 0;
  const rooted = c => S.base[c] === T;
  function dig(c, from) {
    num[c] = low[c] = ++count; order[count] = c; par[c] = from;
    if (rooted(c)) low[c] = 0; // stands on its own
    const near = S.g.near;
    for (let d = 0; d < 4; d++) {
      const x = near[c * 4 + d];
      if (x < 0 || x === from || (S.own[x] !== T && S.base[x] !== T) || !joins(S, c, d)) continue;
      if (num[x]) { if (num[x] < low[c]) low[c] = num[x]; } else { dig(x, c); if (low[x] < low[c]) low[c] = low[x]; }
    }
  }
  // Returns the pieces expected to be lost.
  function soundness(s, t) {
    const N = s.g.N, W = s.g.W, out = sound[t], foe = s.pos[1 - t], fx = foe % W, fy = (foe / W) | 0;
    S = s; T = t; count = 0;
    num.fill(0, 0, N);
    for (let c = 0; c < N; c++) if (!num[c] && (rooted(c))) dig(c, -1);
    let lost = 0;
    for (let i = 1; i <= count; i++) {
      const c = order[i], p = par[c];
      let v = p < 0 ? 1 : out[p];
      if (p >= 0 && !rooted(p) && low[c] >= num[p]) {
        const far = Math.abs(p % W - fx) + Math.abs(((p / W) | 0) - fy);
        v *= 1 - TUNE.cut * Math.exp(-far / TUNE.reach) - TUNE.anyCut;
      }
      out[c] = v;
      if (s.own[c] === t) lost += 1 - v;
    }
    for (let c = 0; c < N; c++) if (!num[c]) { out[c] = 0; if (s.own[c] === t) lost++; }
    return lost;
  }

  // light: where the light is; ground: the lead now, kept for `turns` more; plans: what ramps and roads could become.
  const TUNE = { near: 2, tempo: 0.3, stock: 0.02, light: 1.2, ground: 2.2, turns: 13, plans: 0.8, race: 8, now: 1.2, mass: 0.035, cut: 0.5, reach: 3, anyCut: 0.03 };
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
      + g * (1 - T.plans) * x[5] + g * T.plans * x[6] + T.now * x[7] + (s.R.fall ? T.mass * (soundness(s, 1) - soundness(s, 0)) : 0))));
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
    if (s.R.fall) for (const t of [0, 1]) {
      const now = links(s, t);
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t && linkOf[t][c] !== now) out.push({ cell: c, kind: 'crack', team: t });
    }
    return out;
  }

  const INFO = {
    name: 'Citadel',
    tagline: 'Tall walls own the ground. Cut the wall and it all comes down.',
    goal: s => `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Ground ${held(s, 0)} – ${held(s, 1)}.`,
    rules: [
      'You have 4 actions a turn, but only 2 in the turn that opens a point. The board is empty except for the two platforms.',
      'Build a floor or ramp on an empty cell beside you, joined to the piece you stand on. It costs 1 build point plus its height; you get 4 points a turn.',
      'A beam lays up to 3 floors in a line for one action, and a run follows your own straight road for one action.',
      'A tower is any floor at height 1 to 3 that a chain of your own pieces joins to your platform. It overlooks as many steps around it as it is high. Cut the chain and it overlooks nothing.',
      'Pieces of yours that no longer hang together with your platform fall when your own turn ends, and their build points are lost. They are marked with a crack: you have one turn to join them again. A loop survives one cut.',
      'Ground belongs to whoever overlooks it more strongly: a tower is strongest on its own cell and one weaker with every step away. Your platform overlooks 2 steps.',
      'On ground the other side owns you can only build at height 0, and within 2 steps of their platform not even that.',
      'Every turn that ends moves the light by the lead in ground. The five middle columns do not count. At 400 the light is a point.',
      'Every action you leave unused moves the light 20 toward the other side.',
      'Reaching the other platform is a point too.',
      'Break any piece beside you for 2 actions and take its build points. From a tower you also hit their nearest lower piece in a straight line, up to height + 1 cells away. Whoever stood on it goes home.',
      'From above you can leap over one cell onto something lower.',
      'Stepping onto the other player is a duel: a full level above always wins, otherwise 20%. You can never step up at them. The loser goes home.',
      'A point clears the board, and whoever lost it moves first. First to 2 wins. After 80 turns without a point, whoever has the light gets it.',
    ],
  };

  const BOT = { explore: 0.04 }; // search settings that suit this game, see core/search.js
  const api = { BOT, INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells, leapTo, farPiece, runTo, joins, held, overlook, force, free, parts, marks, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
