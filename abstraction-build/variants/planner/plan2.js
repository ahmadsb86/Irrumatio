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
