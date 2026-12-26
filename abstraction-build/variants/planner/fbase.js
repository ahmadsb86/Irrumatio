// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const FOREVER = 32000;
  const worth = new Int16Array(1024); // land value of each cell, set by survey()
  const DEFAULT_RULES = {
    width: 13, length: 17,    // columns, and rows from one end to the other
    baseWidth: 3,            // each player's end platform: that many unbreakable floors
    actions: 4,              // per turn
    first: 2,                // but only this many in the turn that opens a point
    breakCost: 2,            // actions to break a piece
    maxHeight: 3,
    stock: 20,               // build points each; a piece costs 1 + its height, the breaker gets them
    wage: 2,                 // build points at the start of each of your turns
    pay: 8,                  // and one more for every this many cells of land you own
    stockMax: 30,            // never more than this from those two
    edge: true,              // the edge of the board helps to close land (false: only full rings count)
    room: 0,                 // one closed area counts for at most this many cells (0: no limit)
    goal: 250,               // every turn that ends moves the light by the lead in land; this far is a point
    run: true,               // one action takes you along a straight line of your own pieces, to its end or a side branch
    beam: 3,                 // one action also lays a straight row of up to this many floors at your height (0: off)
    fall: false,             // true: pieces cut off from their owner's platform fall when a turn ends
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    leapCost: 1,
    farBreak: true,          // from above you can also break a piece two cells away that is a level or more lower
    springs: [[2, 8], [10, 8], [3, 4], [9, 12], [10, 3], [2, 13], [6, 5], [6, 11]], // [column, row]
    springWorth: 12,         // cells of land a walled-in spring counts for. A piece built on it covers it: then it counts for nothing
    chasm: [[5, 8], [6, 8], [7, 8], [6, 7], [6, 9]], // [column, row] cells nobody can ever build on; for land they are void like any other
    gate: true,              // you can enter the far platform only while you own more land than the other side
    guarded: true,           // nobody builds inside the other side's closed land: breach the wall first
    scar: 3,                 // where a piece was broken nobody can build for this many turns, counting that one (0: off)
    breakUp: 0,              // how far above your feet you can break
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
      heal: new Int16Array(g.N),          // the turn number from which a cell can be built on again
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0],
      turn: 0, left: R.first, turnNo: 1, clock: 0, light: 0, winner: -1,
      // light: how far the light is toward Blue (+) or Red (-)
      springAt: R.springs.map(([x, y]) => y * R.width + x),
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    for (const [x, y] of R.chasm) s.heal[y * R.width + x] = FOREVER;
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base, heal: s.heal.slice(),
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, light: s.light, winner: s.winner, springAt: s.springAt, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own); to.heal.set(s.heal);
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

  // The piece two cells away through side d that can be broken from above, or -1.
  function farPiece(s, c, d) {
    const m = s.g.near[c * 4 + d];
    if (m < 0) return -1;
    const n = s.g.near[m * 4 + d], o = outHeight(s, c, d);
    if (n < 0 || s.kind[n] === EMPTY || s.base[n] >= 0 || s.ht[n] > o - 1) return -1;
    return s.kind[m] !== EMPTY && s.ht[m] + (s.kind[m] >= RAMP ? 1 : 0) > o ? -1 : n;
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
  // How many floors a beam from c through side d lays: as many as fit and t can pay for, or 0 if under two.
  // Needs survey(s) to have run on this position, like the two after it.
  const shut = (s, t, n) => s.heal[n] > s.turnNo || (s.R.guarded && landOf[n] === 1 - t);
  function beamCells(s, t, c, d) {
    const h = joint(s, c, d), near = s.g.near;
    if (h < 0) return 0;
    let n = near[c * 4 + d], k = 0;
    while (k < s.R.beam && n >= 0 && s.kind[n] === EMPTY && !shut(s, t, n) && s.stock[t] >= (k + 1) * priceAt(h)) { k++; n = near[n * 4 + d]; }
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
  // Land: a patch of open cells (void, or loose pieces) is yours when every piece around it is yours and
  // joined to your platform. Fills landOf (0, 1, or -1 per cell) and land (cells of void owned by each).
  const landOf = new Int8Array(1024), land = [0, 0], wall = new Int8Array(1024), rooms = [0, 0];
  function survey(s) {
    const near = s.g.near, N = s.g.N, R = s.R, blue = links(s, 0), red = links(s, 1);
    land[0] = land[1] = rooms[0] = rooms[1] = 0;
    for (let c = 0; c < N; c++) { wall[c] = linkOf[0][c] === blue ? 0 : linkOf[1][c] === red ? 1 : -1; landOf[c] = -2; }
    worth.fill(1, 0, N);
    for (const c of s.springAt) worth[c] = R.springWorth;
    for (let from = 0; from < N; from++) {
      if (wall[from] >= 0 || landOf[from] !== -2) continue;
      let head = 0, n = 0, touch = 0, empty = 0;
      stack[n++] = from; landOf[from] = -1;
      while (head < n) {
        const c = stack[head++];
        if (s.kind[c] === EMPTY) empty += worth[c];
        for (let d = 0; d < 4; d++) {
          const x = near[c * 4 + d];
          if (x < 0) { if (!R.edge) touch |= 4; }
          else if (wall[x] >= 0) touch |= 1 << wall[x];
          else if (landOf[x] === -2) { landOf[x] = -1; stack[n++] = x; }
        }
      }
      if (touch !== 1 && touch !== 2) continue;
      const t = touch - 1;
      land[t] += R.room ? Math.min(R.room, empty) : empty;
      rooms[t]++;
      for (let i = 0; i < n; i++) landOf[stack[i]] = t;
    }
    return land;
  }
  const ahead = (s, t) => { const r = (s.pos[t] / s.g.W) | 0; return t ? r : s.R.length - 1 - r; };

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    if (R.guarded || R.gate) survey(s);
    const barred = n => R.gate && s.base[n] === 1 - t && land[t] <= land[1 - t]; // the gate of the far platform
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap && s.left >= R.leapCost) {
        const to = leapTo(s, c, d);
        if (to >= 0 && !barred(to)) out.push(LEAP * 4 + d);
      }
      if (R.run && runTo(s, t, c, d) >= 0) out.push(RUN * 4 + d);
      if (R.farBreak && s.left >= R.breakCost && farPiece(s, c, d) >= 0) out.push(FAR * 4 + d);
      if (s.kind[n] !== EMPTY) {
        // Never strike upward.
        if (!barred(n) && outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || standing(s, c) >= standing(s, n))) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && s.ht[n] <= standing(s, c) + R.breakUp) out.push(BREAK * 4 + d);
      } else {
        const h = joint(s, c, d);
        if (h < 0 || shut(s, t, n)) continue;
        if (stock >= priceAt(h)) {
          out.push(BUILD_FLOOR * 4 + d);
          if (h < R.maxHeight) out.push(RAMP_UP * 4 + d);
          if (R.beam && beamCells(s, t, c, d)) out.push(BEAM * 4 + d);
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
    for (let c = 0; c < s.g.N; c++) if (s.heal[c] && s.heal[c] <= s.turnNo + 1) s.heal[c] = 0;
    survey(s);
    const blue = land[0], red = land[1], before = s.light;
    s.light += blue - red;
    if (s.log && blue + red) s.log.push({ type: 'landTurns' });
    if (s.log && before * s.light < 0) s.log.push({ type: 'lightCrossed' });
    if (R.goal && Math.abs(s.light) >= R.goal) { s.turnNo++; givePoint(s, s.light > 0 ? 0 : 1, 'light'); return; }
    s.turn = 1 - s.turn; s.left = R.actions; s.turnNo++; s.clock++;
    const t = s.turn, more = R.wage + (R.pay ? ((t ? red : blue) / R.pay) | 0 : 0);
    if (s.stock[t] < R.stockMax) s.stock[t] = Math.min(R.stockMax, s.stock[t] + more);
    if (R.clock && s.clock >= R.clock) {
      const lead = s.light || ahead(s, 0) - ahead(s, 1);
      if (s.log) s.log.push({ type: 'clock' });
      if (lead) givePoint(s, lead > 0 ? 0 : 1, 'clock');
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
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; if (s.heal[c] < FOREVER) s.heal[c] = 0; }
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
    const type = a >> 2, d = a & 3, n = type === LEAP ? leapTo(s, c, d) : type === FAR ? farPiece(s, c, d) : type === RUN ? runTo(s, t, c, d) : s.g.near[c * 4 + d];
    if (type === RUN) { s.left--; s.pos[t] = n; }
    else if (type === BEAM) {
      const h = joint(s, c, d);
      if (s.R.guarded) survey(s);
      s.left--;
      for (let k = beamCells(s, t, c, d), x = n; k > 0; k--, x = s.g.near[x * 4 + d]) {
        s.stock[t] -= priceAt(h); s.kind[x] = FLOOR; s.ht[x] = h; s.own[x] = t; s.heal[x] = 0;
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
      s.stock[t] += priceAt(s.ht[n]);
      s.kind[n] = EMPTY; s.ht[n] = 0; s.own[n] = -1; s.heal[n] = s.turnNo + s.R.scar;
      if (n === s.pos[foe]) { sendHome(s, foe); if (s.log) s.log.push({ type: 'fall', team: foe, cell: n }); }
    } else {
      s.left--;
      const h = joint(s, c, d), low = type === RAMP_DOWN ? h - 1 : h;
      s.stock[t] -= priceAt(low);
      s.kind[n] = type === BUILD_FLOOR ? FLOOR : RAMP + (type === RAMP_UP ? d : opp(d));
      s.ht[n] = low; s.own[n] = t; s.heal[n] = 0;
    }
    if (s.left <= 0) passTurn(s);
    return s;
  }

  // ---- for the bot ----
  // Actions player t needs to reach the far platform if nobody interferes,
  // building, climbing and breaking on the way.
  const seen = new Int32Array(4096), buckets = Array.from({ length: 64 }, () => new Int32Array(1024)), fill = new Int32Array(64);
  let stamp = 0;
  // The way there, and the work of taking the lead in land first while the gate is shut (a rough 6 actions).
  function distance(s, t) { survey(s); return walkCost(s, t) + shutGate(s, t); }
  const shutGate = (s, t) => (s.R.gate && land[t] <= land[1 - t] ? 6 : 0); // after survey(s)
  function walkCost(s, t) { // after survey(s)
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
            to = n * H + o; price = s.heal[n] === FOREVER ? 60 : s.heal[n] > s.turnNo ? 5 : s.R.guarded && landOf[n] === foe && landOf[c] !== foe ? 5 : 2; // closed land has to be breached, a scar has to be waited out
            if (price === 2) for (let k = 1, m = near[n * 4 + d]; k < s.R.beam && m >= 0 && kind[m] === EMPTY && !shut(s, t, m); k++, m = near[m * 4 + d]) {
              const id = m * H + o; // lay a row and run along it: two actions however long
              if (seen[id] !== stamp && fill[cost + 2] < 1000) buckets[cost + 2][fill[cost + 2]++] = id;
            }
            if (o < top && seen[to + 1] !== stamp && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to + 1;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to;
        }
      }
    }
    return 26; // walled in
  }

  // Land in the making. A cell is sheltered by a side when, looking up, down, left and right past loose
  // pieces, the first thing seen is that side's wall or the edge (but not the edge behind the other side's
  // platform: that way is still open). Every piece added to a wall shelters more, so closing has a slope.
  const seenUp = new Int8Array(1024), seenLeft = new Int8Array(1024), shelter = [0, 0];
  const EDGE = 2, OPEN = 3;
  function sheltered(s) { // after survey(s)
    const { W, L } = s.g, side = s.R.edge ? EDGE : OPEN;
    shelter[0] = shelter[1] = 0;
    for (let r = 0, c = 0; r < L; r++) for (let x = 0; x < W; x++, c++) {
      seenLeft[c] = x === 0 ? side : wall[c - 1] >= 0 ? wall[c - 1] : seenLeft[c - 1];
      seenUp[c] = r === 0 ? side : wall[c - W] >= 0 ? wall[c - W] : seenUp[c - W];
    }
    for (let x = 0; x < W; x++) below[x] = side;
    for (let r = L - 1; r >= 0; r--) {
      let right = side;
      for (let x = W - 1; x >= 0; x--) {
        const c = r * W + x, w = wall[c];
        if (w >= 0) { right = w; below[x] = w; continue; }
        if (landOf[c] >= 0) continue;
        const up = seenUp[c], left = seenLeft[c], down = below[x];
        for (let t = 0; t < 2; t++) {
          if ((left === t || left === EDGE) && (right === t || right === EDGE)
            && (up === t || (up === EDGE && t === 1)) && (down === t || (down === EDGE && t === 0))) { shelter[t] += worth[c]; break; }
        }
      }
    }
  }
  const below = new Int8Array(64);
  // Reach: open cells nearer (in cells) to one side's joined pieces than to the other's. A slope toward spreading out.
  const far = new Int32Array(1024), who = new Int8Array(1024), reach = [0, 0];
  function spread(s) { // after survey(s)
    const near = s.g.near, N = s.g.N;
    let n = 0;
    reach[0] = reach[1] = 0;
    for (let c = 0; c < N; c++) { who[c] = wall[c]; if (wall[c] >= 0) { far[c] = 0; stack[n++] = c; } else far[c] = 999; }
    for (let i = 0; i < n; i++) {
      const c = stack[i];
      if (far[c] && who[c] >= 0) reach[who[c]] += worth[c];
      for (let d = 0; d < 4; d++) {
        const x = near[c * 4 + d];
        if (x < 0) continue;
        if (far[x] === 999) { far[x] = far[c] + 1; who[x] = who[c]; stack[n++] = x; }
        else if (far[x] === far[c] + 1 && who[x] !== who[c]) who[x] = -1;
      }
    }
  }

  const TUNE = { near: 2.4, tempo: 0.3, stock: 0.012, light: 2.2, land: 10, shelter: 4, reach: 2.5, race: 7 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    survey(s);
    const d0 = walkCost(s, 0) + shutGate(s, 0), d1 = walkCost(s, 1) + shutGate(s, 1), G = s.R.goal, close = d => 1 / (1 + Math.exp((d - TUNE.race) / 1.8));
    const mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    // Only a short way to the far platform counts: a bridge half way across helps both sides.
    let z = TUNE.near * (close(d0) - close(d1)) + 0.02 * (d1 - d0) + TUNE.tempo * mover + TUNE.stock * (s.stock[0] - s.stock[1]);
    if (G) {
      sheltered(s); spread(s);
      const l = s.light / G; // kept gentle: a side that is behind must still see which moves help
      z += TUNE.light * l + l * l * l + (TUNE.reach * (reach[0] - reach[1]) + TUNE.land * (land[0] - land[1]) + TUNE.shelter * (shelter[0] - shelter[1])) / G;
    }
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : s.heal[c] ? -s.heal[c] : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.light]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // The land, in the colour of whoever owns it.
  function marks(s) {
    survey(s);
    const out = s.springAt.filter(c => s.kind[c] === EMPTY).map(c => ({ cell: c, kind: 'lamp', team: landOf[c] }));
    for (let c = 0; c < s.g.N; c++) if (landOf[c] >= 0 && s.kind[c] === EMPTY) out.push({ cell: c, kind: 'land', team: landOf[c] });
    for (let c = 0; c < s.g.N; c++) if (s.kind[c] === EMPTY && s.heal[c] > s.turnNo) out.push({ cell: c, kind: s.heal[c] === FOREVER ? 'chasm' : 'crack', team: -1 });
    return out;
  }

  const INFO = {
    name: 'Frontier',
    tagline: 'Wall in the springs. Every wall is a promise you have to keep.',
    goal: s => { survey(s); return `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Land ${land[0]} – ${land[1]}. ${s.R.gate ? (land[0] === land[1] ? 'Both gates shut.' : land[0] > land[1] ? "Red's gate is open to Blue." : "Blue's gate is open to Red.") : ''}`; },
    rules: [
      `Two ways to a point: hold more land than the other side for long enough, or walk onto their platform while you hold more. First to ${DEFAULT_RULES.pointsToWin} points.`,
      'The far platform has a gate: you can step or leap onto it only while you own more land than the other side at that moment. Equal land, or none, keeps it shut.',
      'An area of void is yours when everything around it is the edge of the board, your platform, or pieces of yours that a chain of your own pieces joins to your platform. Your marks show it. Corners do not leak: only the four sides count.',
      'Pieces cut off from their platform count as void around them: they close nothing and spoil nothing until joined again. One linked piece or platform of the other side touching an area makes it nobody\'s.',
      `The diamonds are springs. A spring inside your land counts for ${DEFAULT_RULES.springWorth} cells. A piece built on it covers it, and then it counts for nothing.`,
      'The grey cells are a chasm: nobody can build there, but it still counts as land for whoever walls it in.',
      'You cannot build inside land the other side owns. Break a piece of its wall first: then it is no longer land.',
      `Whenever a turn ends, the light moves toward whoever owns more void, by the difference in cells. ${DEFAULT_RULES.goal} is a point.`,
      `You have ${DEFAULT_RULES.actions} actions a turn: step 1, build 1, leap 1, break 2. A run along a straight line of your own pieces costs 1, and stops at a side branch. The turn that opens a point has only ${DEFAULT_RULES.first} actions.`,
      `Build a floor or a ramp on an empty tile next to you, joined to the tile you stand on, for 1 build point plus its height. One action can also lay a straight row of up to ${DEFAULT_RULES.beam} floors.`,
      `You start a point with ${DEFAULT_RULES.stock} build points and get ${DEFAULT_RULES.wage} at the start of each turn, plus 1 for every ${DEFAULT_RULES.pay} cells of land you own, up to ${DEFAULT_RULES.stockMax}. Whoever breaks a piece gets what it cost.`,
      `Where a piece was broken a hole stays: nobody can build there for the rest of that turn and the next ${DEFAULT_RULES.scar - 1}.`,
      'Walk on anyone\'s pieces: level, up a ramp, or down a drop. From a full level above you can also leap over one tile, or break a piece two tiles away. You cannot break a piece above you.',
      'Breaking the tile under the other player sends them home. Moving onto them is a fight: a full level above always wins, otherwise 30%, and never from below. The loser goes home and the turn ends.',
      `After a point all pieces vanish and both start at home. ${DEFAULT_RULES.clock} turns without a point: whoever the light leans toward gets it, or if it is even whoever is further forward.`,
    ],
  };

  const api = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells: (s, t, c, d) => { survey(s); return beamCells(s, t, c, d); }, leapTo, farPiece, runTo, joins, survey, landOf, land, rooms, marks, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
