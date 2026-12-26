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

  // ---- the planner's guess ----
  // Like walkCost(), a little faster: actions until player t stands on the far platform if left alone. After survey(s).
  const bestAt = new Float64Array(8192); // the cheapest way found to each cell and height, stamped so it needs no clearing
  let bestNow = 0;
  function put(cost, id) {
    const v = bestNow - cost;
    if (v > bestAt[id] && cost < 40) { bestAt[id] = v; buckets[cost][fill[cost]++] = id; }
  }
  function arrival(s, t) {
    const near = s.g.near, kind = s.kind, ht = s.ht, base = s.base, own = s.own, heal = s.heal, foe = 1 - t, R = s.R, brk = R.breakCost + 2;
    const leap = R.leap, leapCost = R.leapCost, up = R.breakUp, beam = R.beam, run = R.run, stock = s.stock[t], turnNo = s.turnNo;
    let top = 0; // climbing above everything that stands gains nothing
    for (let c = 0; c < s.g.N; c++) { const h = ht[c] + (kind[c] >= RAMP ? 1 : 0); if (h > top) top = h; }
    if (top > R.maxHeight) top = R.maxHeight;
    bestNow += 64;
    fill.fill(0);
    put(0, s.pos[t] * 8 + ht[s.pos[t]]);
    for (let cost = 0; cost < 40; cost++) {
      const list = buckets[cost], v = bestNow - cost;
      for (let i = 0; i < fill[cost]; i++) {
        const x = list[i];
        if (bestAt[x] !== v) continue;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe) return cost;
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          if (kn === EMPTY) {
            if (heal[n] !== FOREVER) {
              // Closed land has to be breached first, a scar has to be waited out.
              const price = heal[n] > turnNo ? 5 : R.guarded && landOf[n] === foe && landOf[c] !== foe ? 5 : 2;
              put(cost + price, n * 8 + o);
              if (o < top) put(cost + price, n * 8 + o + 1);
              if (price === 2) for (let j = Math.min(beam, (stock / (1 + o)) | 0), m = near[n * 4 + d]; j > 1 && m >= 0 && kind[m] === EMPTY && !shut(s, t, m); j--, m = near[m * 4 + d]) put(cost + 2, m * 8 + o);
            }
          } else {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) {
              put(cost + 1, n * 8 + ht[n]);
              if (run && real && (own[n] === t || base[n] === t)) {
                const m = runTo(s, t, c, d);
                if (m >= 0) put(cost + 1, m * 8 + ht[m]);
              }
            } else if (base[n] < 0 && ht[n] <= o + up && ht[n] !== o) put(cost + brk, n * 8 + o);
          }
          if (leap && o > 0) {
            const m = near[n * 4 + d];
            if (m >= 0 && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
              && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o) put(cost + leapCost, m * 8 + ht[m]);
          }
        }
      }
    }
    return 26;
  }

  // What one break could cost t in land, after survey(s). Tarjan's cut points over t's joined pieces: taking a
  // piece out opens every closed area of t that it alone keeps from open void, and every one that needs a
  // piece hanging on it. risk: the worst such break, weighed by how near the other side is; frail: just the worst.
  const disc = new Int32Array(1024), low = new Int32Array(1024), par = new Int32Array(1024), dirAt = new Uint8Array(1024), under = new Int32Array(1024), lost = new Int32Array(1024);
  const roomOf = new Int8Array(1024), roomWorth = new Float64Array(32), cut = [{ risk: 0, frail: 0 }, { risk: 0, frail: 0 }];
  function weakest(s, t) {
    const near = s.g.near, W = s.g.W, N = s.g.N, r = cut[t], base = s.base;
    r.risk = r.frail = 0;
    if (!land[t]) return;
    let ids = 0;
    for (let c = 0; c < N; c++) roomOf[c] = -1;
    for (let from = 0; from < N; from++) {
      if (landOf[from] !== t || roomOf[from] >= 0) continue;
      const id = ids < 30 ? ids++ : 30;
      let head = 0, n = 0, sum = 0;
      stack[n++] = from; roomOf[from] = id;
      while (head < n) {
        const c = stack[head++];
        if (s.kind[c] === EMPTY) sum += worth[c];
        for (let d = 0; d < 4; d++) { const x = near[c * 4 + d]; if (x >= 0 && landOf[x] === t && roomOf[x] < 0) { roomOf[x] = id; stack[n++] = x; } }
      }
      roomWorth[id] = sum;
    }
    const f = s.pos[1 - t], fx = f % W, fy = (f / W) | 0, fh = standing(s, f);
    let clock = 1, sp = 0;
    const now = ++bestStamp;
    // Every platform cell counts as one unbreakable root.
    for (let b = 0; b < N; b++) if (base[b] === t) { mk[b] = now; disc[b] = 0; }
    for (let b = 0; b < N; b++) {
      if (base[b] !== t) continue;
      for (let bd = 0; bd < 4; bd++) {
        const first = near[b * 4 + bd];
        if (first < 0 || mk[first] === now || s.own[first] !== t || !joins(s, b, bd)) continue;
        sp = 0;
        mk[first] = now; disc[first] = low[first] = clock++; par[first] = -1; dirAt[first] = 0; stack[sp++] = first; look(s, t, first);
        while (sp) {
          const c = stack[sp - 1];
          if (dirAt[c] < 4) {
            const d = dirAt[c]++, n = near[c * 4 + d];
            if (n < 0 || n === par[c] || (s.own[n] !== t && base[n] !== t) || !joins(s, c, d)) continue;
            if (mk[n] === now) { if (disc[n] < low[c] && !(c === first && n === b)) low[c] = disc[n]; }
            else { mk[n] = now; disc[n] = low[n] = clock++; par[n] = c; dirAt[n] = 0; stack[sp++] = n; look(s, t, n); }
            continue;
          }
          sp--;
          const p = par[c];
          if (p >= 0) {
            if (low[c] < low[p]) low[p] = low[c];
            under[p] |= under[c];
            if (low[c] >= disc[p]) lost[p] |= under[c];
          }
          let loss = 0;
          for (let m = lost[c], i = 0; m; m >>>= 1, i++) if (m & 1) loss += roomWorth[i];
          if (!loss) continue;
          if (loss > r.frail) r.frail = loss;
          const away = Math.abs(fx - c % W) + Math.abs(fy - ((c / W) | 0));
          const w = loss * (away < 3 ? 1 : away < 9 ? (9 - away) / 7 : 0) * (fh >= s.ht[c] ? 1 : 0.5);
          if (w > r.risk) r.risk = w;
        }
      }
    }
  }
  const mk = new Int32Array(1024);
  let bestStamp = 0;
  // under: the closed areas beside piece c; lost: those that open if c goes, because c also borders open void.
  function look(s, t, c) {
    let in_ = 0, open = false;
    for (let d = 0; d < 4; d++) {
      const x = s.g.near[c * 4 + d];
      if (x < 0) continue;
      if (roomOf[x] >= 0) in_ |= 1 << roomOf[x];
      else if (wall[x] !== t) open = true;
    }
    under[c] = in_; lost[c] = open ? in_ : 0;
  }

  // A cut-off part of t's structure that one tile would join again: worth more the bigger it is and the nearer
  // t stands to the gap. Without it a side whose trunk was cut sees no reason to walk back. After survey(s).
  function mend(s, t) {
    const near = s.g.near, W = s.g.W, N = s.g.N, px = s.pos[t] % W, py = (s.pos[t] / W) | 0;
    let loose = 0, best = 99;
    for (let c = 0; c < N; c++) if (s.own[c] === t && wall[c] !== t) loose++;
    if (loose < 3) return 0;
    for (let c = 0; c < N; c++) {
      if (s.kind[c] !== EMPTY || s.heal[c] === FOREVER) continue;
      let joined = false, cutOff = false;
      for (let d = 0; d < 4; d++) { const x = near[c * 4 + d]; if (x < 0) continue; if (wall[x] === t) joined = true; else if (s.own[x] === t) cutOff = true; }
      if (joined && cutOff) { const far = Math.abs(px - c % W) + Math.abs(py - ((c / W) | 0)); if (far < best) best = far; }
    }
    return best === 99 ? 0 : Math.min(1, loose / 15) * 4 / (4 + best);
  }

  // Everything the guess looks at, each as Blue minus Red.
  const FEATURES = ['race', 'raceNow', 'dist', 'tempo', 'stock', 'light', 'light3', 'land', 'shelter', 'reach', 'risk', 'frail', 'high', 'danger', 'front', 'strike', 'pace', 'clock', 'mend'];
  const feat = new Float64Array(FEATURES.length);
  function features(s) {
    const R = s.R, G = R.goal, A = R.actions, W = s.g.W, m = s.turn, f = feat;
    survey(s);
    const d0 = arrival(s, 0) + shutGate(s, 0), d1 = arrival(s, 1) + shutGate(s, 1);
    // Actions until each arrives, counted from now: the side to move has `left` in hand.
    const e0 = d0 - (m ? 0 : s.left), e1 = d1 - (m ? s.left : 0), close = d => 1 / (1 + Math.exp((d - 4) / 2));
    f[0] = close(e0) - close(e1);
    f[1] = m ? (e1 <= 0 ? -1 : 0) : (e0 <= 0 ? 1 : 0);
    f[2] = Math.tanh((d1 - d0) / 8);
    f[3] = (m ? -1 : 1) * s.left / A;
    f[4] = Math.sqrt(s.stock[0]) - Math.sqrt(s.stock[1]);
    const l = G ? s.light / G : 0;
    f[5] = l; f[6] = l * l * l;
    sheltered(s); spread(s);
    f[7] = (land[0] - land[1]) / 40;
    f[8] = (shelter[0] - shelter[1]) / 40;
    f[9] = (reach[0] - reach[1]) / 40;
    weakest(s, 0); weakest(s, 1);
    f[10] = (cut[1].risk - cut[0].risk) / 40;
    f[11] = (cut[1].frail - cut[0].frail) / 40;
    // Standing higher than the other, close by; and standing where the other can knock you down.
    const a = s.pos[0], b = s.pos[1], away = Math.abs(a % W - b % W) + Math.abs(((a / W) | 0) - ((b / W) | 0)), up = standing(s, a) - standing(s, b);
    f[12] = Math.max(-1.5, Math.min(1.5, up)) * (away < 7 ? Math.min(1, (7 - away) / 5) : 0);
    const out0 = s.base[a] >= 0 ? 0 : ahead(s, 0) / s.g.L, out1 = s.base[b] >= 0 ? 0 : ahead(s, 1) / s.g.L;
    f[13] = away < 6 ? (up > -0.5 ? out1 : 0) - (up < 0.5 ? out0 : 0) : 0;
    f[14] = (ahead(s, 0) - ahead(s, 1)) / s.g.L;
    // The side to move can break the tile under the other right now: worth what the other has to walk again.
    f[15] = 0;
    if (away < 3 && s.left >= R.breakCost) {
      const c = s.pos[m], v = s.pos[1 - m];
      let hit = false;
      if (s.base[v] < 0) for (let d = 0; d < 4 && !hit; d++) hit = s.g.near[c * 4 + d] === v ? s.ht[v] <= standing(s, c) + R.breakUp : R.farBreak && farPiece(s, c, d) === v;
      if (hit) f[15] = (m ? -1 : 1) * (0.3 + (m ? out0 : out1));
    }
    // How soon the light would finish at this lead: the same land is worth more once the light is most of the way.
    const lead = land[0] - land[1];
    f[16] = lead ? 5 * lead / Math.max(20, G - (lead > 0 ? s.light : -s.light)) : 0;
    // When the clock runs out the light decides, so waiting only suits the side it leans to.
    const late = R.clock ? s.clock / R.clock : 0, lean = s.light || ahead(s, 0) - ahead(s, 1);
    f[17] = l * late * 2 + (lean > 0 ? 1 : lean < 0 ? -1 : 0) * late * late;
    f[18] = mend(s, 0) - mend(s, 1);
    if (f[16] > 3) f[16] = 3; else if (f[16] < -3) f[16] = -3;
    return f;
  }

  const WEIGHTS = {
 "hand": {
  "race": 1.2,
  "raceNow": 1.5,
  "dist": 0.5,
  "tempo": 0.4,
  "stock": 0.05,
  "light": 2.2,
  "light3": 1,
  "land": 1.1,
  "shelter": 0.5,
  "reach": 0.3,
  "risk": 0.3,
  "frail": 0.15,
  "high": 0.2,
  "danger": 0.5,
  "front": 0.3,
  "strike": 0.5
 },
 "one": {
  "race": 1.15,
  "raceNow": 1.8,
  "dist": 0.75,
  "tempo": 0.3,
  "stock": 0.03,
  "light": 1.4,
  "light3": 0.7,
  "land": 0.95,
  "shelter": 1,
  "reach": 0.25,
  "risk": 0.45,
  "frail": 0.35,
  "high": 0.5,
  "danger": 0.45,
  "front": 0.7,
  "strike": 0.8
 },
 "two": {
  "race": 1.15,
  "raceNow": 1.8,
  "dist": 0.75,
  "tempo": 0.1,
  "stock": 0.03,
  "light": 1.4,
  "light3": 0.7,
  "land": 0.95,
  "shelter": 1,
  "reach": 0.25,
  "risk": 0.45,
  "frail": 0.35,
  "high": 0.5,
  "danger": 0.45,
  "front": 0.7,
  "strike": 0.8
 },
 "three": {
  "race": 1.1,
  "raceNow": 1.9,
  "dist": 0.9,
  "tempo": 0.1,
  "stock": 0.02,
  "light": 1.2,
  "light3": 0.8,
  "land": 0.9,
  "shelter": 1.3,
  "reach": 0.2,
  "risk": 0.45,
  "frail": 0.4,
  "high": 0.6,
  "danger": 0.3,
  "front": 0.9,
  "strike": 1
 },
 "four": {
  "race": 1.1,
  "raceNow": 1.9,
  "dist": 0.9,
  "tempo": 0.1,
  "stock": 0.02,
  "light": 1.0,
  "light3": 0.8,
  "land": 0.5,
  "shelter": 1.3,
  "reach": 0.2,
  "risk": 0.45,
  "frail": 0.4,
  "high": 0.6,
  "danger": 0.3,
  "front": 0.9,
  "strike": 1,
  "pace": 0.6
 },
 "five": {
  "race": 1.1,
  "raceNow": 1.9,
  "dist": 0.7,
  "tempo": 0.1,
  "stock": 0.02,
  "light": 1.5,
  "light3": 1.0,
  "land": 1.3,
  "shelter": 0.9,
  "reach": 0.2,
  "risk": 0.6,
  "frail": 0.4,
  "high": 0.6,
  "danger": 0.3,
  "front": 0.6,
  "strike": 1,
  "pace": 1.0
 },
 "six": {
  "race": 1.56,
  "raceNow": 2.1,
  "dist": 0.85,
  "tempo": 0.39,
  "stock": 0.02,
  "light": 1.1,
  "light3": 0.3,
  "land": 1.07,
  "shelter": 0.78,
  "reach": 0.17,
  "risk": 0.51,
  "frail": 0.6,
  "high": 0.05,
  "danger": 0.65,
  "front": 1.2,
  "strike": 0.94,
  "pace": 0.8
 },
 "seven": {
  "race": 1.56,
  "raceNow": 2.1,
  "dist": 0.85,
  "tempo": 0.39,
  "stock": 0.02,
  "light": 1.1,
  "light3": 0.3,
  "land": 1.07,
  "shelter": 0.78,
  "reach": 0.17,
  "risk": 0.51,
  "frail": 0.6,
  "high": 0.05,
  "danger": 0.65,
  "front": 1.2,
  "strike": 0.94,
  "pace": 0.8,
  "clock": 1
 },
 "eight": {
  "race": 1.5,
  "raceNow": 2.1,
  "dist": 0.5,
  "tempo": 0.39,
  "stock": 0.02,
  "light": 1.5,
  "light3": 0.3,
  "land": 1.3,
  "shelter": 1.3,
  "reach": 0.4,
  "risk": 0.51,
  "frail": 0.6,
  "high": 0.05,
  "danger": 0.65,
  "front": 0.3,
  "strike": 0.94,
  "pace": 0.8,
  "clock": 1.5
 },
 "nine": {
  "race": 0.6,
  "raceNow": 1.7,
  "dist": 0.5,
  "tempo": 0.3,
  "stock": 0.04,
  "light": 1.35,
  "light3": 0.1,
  "land": 1.1,
  "shelter": 0.95,
  "reach": 0.25,
  "risk": 0.9,
  "frail": 0.8,
  "high": 0.1,
  "danger": 1.4,
  "front": 0.9,
  "strike": 1.1,
  "pace": 0.6,
  "clock": 1.4
 },
 "ten": {
  "race": 0.6,
  "raceNow": 1.7,
  "dist": 0.5,
  "tempo": 0.3,
  "stock": 0.04,
  "light": 1.35,
  "light3": 0.1,
  "land": 1.1,
  "shelter": 0.95,
  "reach": 0.25,
  "risk": 0.9,
  "frail": 0.8,
  "high": 0.1,
  "danger": 1.4,
  "front": 0.9,
  "strike": 1.1,
  "pace": 0.6,
  "clock": 1.4,
  "mend": 1.2
 },
 "eleven": {
  "race": 1.5,
  "raceNow": 2.1,
  "dist": 0.3,
  "tempo": 0.39,
  "stock": 0.02,
  "light": 1.5,
  "light3": 0.3,
  "land": 1.3,
  "shelter": 1.3,
  "reach": 0.4,
  "risk": 0.8,
  "frail": 0.6,
  "high": 0.05,
  "danger": 0.65,
  "front": 0,
  "strike": 0.94,
  "pace": 0.8,
  "clock": 2.5,
  "mend": 2.5
 }
};
  const listOf = {}; for (const k in WEIGHTS) listOf[k] = FEATURES.map(x => WEIGHTS[k][x] || 0);
  function guessWith(w, s) { const f = features(s); let z = 0; for (let i = 0; i < f.length; i++) z += w[i] * f[i]; return 1 / (1 + Math.exp(-z)); }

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
    goal: s => { survey(s); return `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Land ${land[0]} – ${land[1]} ${s.R.gate ? (land[0] === land[1] ? 'Both gates shut.' : land[0] > land[1] ? "Red's gate is open to Blue." : "Blue's gate is open to Red.") : ''}`; },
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

  const inner = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells: (s, t, c, d) => { survey(s); return beamCells(s, t, c, d); }, leapTo, farPiece, runTo, joins, survey, landOf, land, rooms, marks, ACTION_NAMES, TUNE,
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
    if (!g) {
      const rnd = SEARCH.core.seeded((s.R.seed || 1) * 104729 + 7);
      games.set(s.R, g = s.R.bots.map(b => ({ v: b.v, bot: SEARCH[b.s || 'core'].makeBot(b.w === 'old' ? inner : Object.assign({}, inner, { guess: x => guessWith(listOf[b.w], x) }), Object.assign({}, s.R, { bots: null }), Object.assign({ opening: 6, jitter: 0.25 }, b.o), rnd) })));
    }
    const t = g[s.turn], c = clone(s), th = t.bot.think(c); // no log on the copy
    th.upTo(t.v);
    move = th.best().a;
    real = String(inner.key(s));
  }
  const PARTS = { arrival: s => { survey(s); arrival(s, 0); arrival(s, 1); }, shelter: s => { survey(s); sheltered(s); }, spread: s => { survey(s); spread(s); }, weakest: s => { survey(s); weakest(s, 0); weakest(s, 1); } };
  const api = Object.assign({}, inner, { PARTS, features, FEATURES, WEIGHTS, SEARCH, guessWith, listOf, inner,
    key: s => { if (!s.R.bots) return inner.key(s); if (s.log) decide(s); return unique++; },
    legal: (s, out) => (s.R.bots && real === String(inner.key(s)) ? [move] : legal(s, out)),
    guess: s => (s.R.bots ? 0.5 : guess(s)) });
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
