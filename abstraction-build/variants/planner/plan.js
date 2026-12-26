  // ---- the planner's guess ----
  let thinker = 0;
  const brainOf = s => s.R.brain[thinker];

  // Like distance(), but it knows that a beam and a run carry you up to `beam` cells for two actions.
  const bestAt = new Float64Array(8192); // the cheapest way found to each cell and height, stamped so it needs no clearing
  let bestNow = 0;
  function put(cost, id) {
    const v = bestNow - cost;
    if (v > bestAt[id] && cost < 40) { bestAt[id] = v; buckets[cost][fill[cost]++] = id; }
  }
  function reach2(s, t) {
    const near = s.g.near, kind = s.kind, ht = s.ht, base = s.base, own = s.own, foe = 1 - t, R = s.R, brk = R.breakCost + 2;
    const leap = R.leap, leapCost = R.leapCost, up = R.breakUp, beam = R.beam, run = R.run, stock = s.stock[t];
    let top = 0; // more than one level above everything standing gains nothing
    for (let c = 0; c < s.g.N; c++) if (ht[c] > top) top = ht[c];
    top = Math.min(R.maxHeight, top + 1);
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
            put(cost + 2, n * 8 + o);
            if (o < top) put(cost + 2, n * 8 + o + 1);
            // The rest of a beam: same two actions, further along.
            let m = n;
            for (let j = Math.min(beam, (stock / (1 + o)) | 0); j > 1; j--) { m = near[m * 4 + d]; if (m < 0 || kind[m] !== EMPTY) break; put(cost + 2, m * 8 + o); }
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

  // Walks t's network from its platform once and finds what hangs on what (Tarjan's cut points).
  // Leaves: linkOf marks; net[t] = lamps held, lamps the worst single cut near the foe would cost,
  // and lamps that hang on some single piece at all (no loop round it).
  const disc = new Int32Array(1024), low = new Int32Array(1024), par = new Int32Array(1024), dirAt = new Uint8Array(1024), lampsIn = new Int32Array(1024), lossAt = new Int32Array(1024), isLamp = new Int32Array(1024);
  const net = [{ held: 0, risk: 0, frail: 0, size: 0 }, { held: 0, risk: 0, frail: 0, size: 0 }];
  function network(s, t) {
    const near = s.g.near, W = s.g.W, N = s.g.N, now = ++linkStamp, mark = linkOf[t], r = net[t], own = s.own, base = s.base;
    const f = s.pos[1 - t], fx = f % W, fy = (f / W) | 0, fh = standing(s, f);
    for (const c of s.lampAt) isLamp[c] = now;
    let clock = 1, size = 0, total = 0, risk = 0, worst = 0;
    for (let c = 0; c < N; c++) if (base[c] === t) { mark[c] = now; disc[c] = 0; }
    for (let b = 0; b < N; b++) {
      if (base[b] !== t) continue;
      for (let bd = 0; bd < 4; bd++) {
        const first = near[b * 4 + bd];
        if (first < 0 || mark[first] === now || own[first] !== t || !joins(s, b, bd)) continue;
        let sp = 0;
        mark[first] = now; disc[first] = low[first] = clock++; par[first] = -1; dirAt[first] = 0; lampsIn[first] = lossAt[first] = isLamp[first] === now ? 1 : 0; stack[sp++] = first; size++;
        // The platform itself never breaks; a second way back to it makes a loop.
        while (sp) {
          const c = stack[sp - 1];
          if (dirAt[c] < 4) {
            const d = dirAt[c]++, n = near[c * 4 + d];
            if (n < 0 || n === par[c] || (own[n] !== t && base[n] !== t) || !joins(s, c, d)) continue;
            if (mark[n] === now) { if (disc[n] < low[c] && !(base[n] === t && c === first && n === b)) low[c] = disc[n]; }
            else { mark[n] = now; disc[n] = low[n] = clock++; par[n] = c; dirAt[n] = 0; lampsIn[n] = lossAt[n] = isLamp[n] === now ? 1 : 0; stack[sp++] = n; size++; }
          } else {
            sp--;
            const p = par[c];
            if (p >= 0) {
              if (low[c] < low[p]) low[p] = low[c];
              lampsIn[p] += lampsIn[c];
              if (low[c] >= disc[p]) lossAt[p] += lampsIn[c];
            } else total += lampsIn[c];
            const loss = lossAt[c];
            if (loss) {
              if (loss > worst) worst = loss;
              const away = Math.abs(fx - c % W) + Math.abs(fy - ((c / W) | 0));
              const w = loss * (away < 3 ? 1 : away < 9 ? (9 - away) / 7 : 0) * (fh >= s.ht[c] ? 1 : 0.5);
              if (w > risk) risk = w;
            }
          }
        }
      }
    }
    r.held = total; r.risk = risk; r.frail = worst; r.size = size;
  }

  // Building work (in thirds of an action) to join each lamp to t's network, after network().
  const work = [new Float64Array(64), new Float64Array(64)];
  function lampWork(s, t) {
    const near = s.g.near, N = s.g.N, W = s.g.W, mark = linkOf[t], out = work[t], stampT = markStamp[t];
    ringN.fill(0);
    let left = 0;
    for (const c of s.lampAt) if (mark[c] !== stampT) left++;
    if (left) {
      for (let c = 0; c < N; c++) { if (mark[c] === stampT) { cost[c] = 0; ring[0][ringN[0]++] = c; } else cost[c] = 99; }
      for (let v = 0; v < 40 && left; v++) for (let i = 0; i < ringN[v]; i++) {
        const c = ring[v][i];
        if (cost[c] !== v) continue;
        if (v && isLampCell[c]) left--;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0 || s.base[n] === 1 - t) continue;
          const to = v + (s.kind[n] === EMPTY ? 2 : s.own[n] === t ? 1 : 8);
          if (to < cost[n] && to < 48 && ringN[to] < 1000) { cost[n] = to; ring[to][ringN[to]++] = n; }
        }
      }
    }
    const px = s.pos[t] % W, py = (s.pos[t] / W) | 0;
    for (let i = 0; i < s.lampAt.length; i++) {
      const c = s.lampAt[i];
      out[i] = mark[c] === stampT ? 0 : 1 + Math.min(40, cost[c]) / 3 + 0.25 * (Math.abs(px - c % W) + Math.abs(py - ((c / W) | 0)));
    }
  }
  const markStamp = [0, 0], isLampCell = new Uint8Array(1024);

  // Everything the guess looks at, each as Blue minus Red.
  const FEATURES = ['race', 'raceNow', 'dist', 'tempo', 'stock', 'light', 'lead', 'lamps', 'risk', 'frail', 'high', 'danger', 'size', 'front', 'strike'];
  const feat = new Float64Array(FEATURES.length);
  function features(s) {
    const R = s.R, G = R.goal, A = R.actions, W = s.g.W, m = s.turn, f = feat;
    const d0 = reach2(s, 0), d1 = reach2(s, 1);
    // Actions until each arrives, counted from now: the side to move has `left` in hand.
    const e0 = d0 - (m ? 0 : s.left), e1 = d1 - (m ? s.left : 0), close = d => 1 / (1 + Math.exp((d - 4) / 2));
    f[0] = close(e0) - close(e1);
    f[1] = m ? (e1 <= 0 ? -1 : 0) : (e0 <= 0 ? 1 : 0);
    f[2] = Math.tanh((d1 - d0) / 8);
    f[3] = (m ? -1 : 1) * (0.5 + 0.5 * s.left / A);
    f[4] = Math.sqrt(s.stock[0]) - Math.sqrt(s.stock[1]);
    for (let i = 0; i < s.lampAt.length; i++) isLampCell[s.lampAt[i]] = 1;
    network(s, 0); markStamp[0] = linkStamp; lampWork(s, 0);
    network(s, 1); markStamp[1] = linkStamp; lampWork(s, 1);
    for (let i = 0; i < s.lampAt.length; i++) isLampCell[s.lampAt[i]] = 0;
    f[5] = G ? s.light / (G * 1.15 - Math.abs(s.light)) : 0;
    f[6] = net[0].held - net[1].held;
    let l = 0;
    for (let i = 0; i < s.lampAt.length; i++) l += 5 / (5 + work[0][i]) - 5 / (5 + work[1][i]); // grows faster the closer a lamp is, but never flat
    f[7] = l;
    f[8] = net[1].risk - net[0].risk;
    f[9] = net[1].frail - net[0].frail;
    // Standing higher than the other, close by; and standing where the other can knock you down.
    const a = s.pos[0], b = s.pos[1], away = Math.abs(a % W - b % W) + Math.abs(((a / W) | 0) - ((b / W) | 0)), up = standing(s, a) - standing(s, b);
    const by = away < 7 ? (7 - away) / 5 : 0;
    f[10] = Math.max(-1.5, Math.min(1.5, up)) * Math.min(1, by);
    const out0 = s.base[a] >= 0 ? 0 : ahead(s, 0) / s.g.L, out1 = s.base[b] >= 0 ? 0 : ahead(s, 1) / s.g.L;
    f[11] = away < 6 ? (up > -0.5 ? out1 : 0) - (up < 0.5 ? out0 : 0) : 0;
    f[12] = Math.tanh(net[0].size / 20) - Math.tanh(net[1].size / 20);
    f[13] = (ahead(s, 0) - ahead(s, 1)) / s.g.L;
    // The side to move can break the tile under the other right now: worth what the other has to walk again.
    f[14] = 0;
    if (away < 3 && s.left >= R.breakCost) {
      const c = s.pos[m], v = s.pos[1 - m];
      let hit = false;
      if (s.base[v] < 0) for (let d = 0; d < 4 && !hit; d++) hit = s.g.near[c * 4 + d] === v ? s.ht[v] <= standing(s, c) + R.breakUp : R.farBreak && farPiece(s, c, d) === v;
      if (hit) f[14] = (m ? -1 : 1) * (0.3 + (m ? out0 : out1));
    }
    return f;
  }
  // Fitted to who really won 211 points in recorded games (fit.js), pulled toward common sense.
  const TUNE = { race: 0.85, raceNow: 1.5, dist: 0.25, tempo: 0, stock: 0.03, light: 2, lead: 0.28, lamps: 0.5, risk: 0.24, frail: 0.2, high: 0.05, danger: 0.55, size: -0.3, front: 0.15, strike: 0.5 };
  const HAND = { race: 1.6, raceNow: 2, dist: 0.3, tempo: 0.35, stock: 0.15, light: 2.2, lead: 0.4, lamps: 1, risk: 0.2, frail: 0.05, high: 0.2, danger: 0.3, size: 0.2, front: 0, strike: 0 };
  const REFIT = { race: 0.65, raceNow: 1.3, dist: 0.3, tempo: -0.1, stock: 0.05, light: 1.75, lead: 0.37, lamps: 0.25, risk: 0.2, frail: 0.28, high: 0, danger: 0.73, size: -0.55, front: 0.1, strike: 0.3 };
  // Third fit, from games between the strong bots only (133 points).
  const THIRD = { race: 1, raceNow: 1.7, dist: 0.7, tempo: -0.2, stock: 0.3, light: 1.3, lead: 0.2, lamps: 0.2, risk: 0.1, frail: 0.15, high: 0.4, danger: 0.7, size: -0.55, front: 0.7, strike: 0.8 };
  // The second fit with sense: never paid for hoarding points or for having built little (that made both sides wait forever).
  const SENSE = { race: 0.8, raceNow: 1.5, dist: 0.5, tempo: -0.1, stock: 0.04, light: 1.9, lead: 0.35, lamps: 0.6, risk: 0.2, frail: 0.25, high: 0.2, danger: 0.7, size: 0, front: 0.3, strike: 0.5 };
  // Brains: 1 the planner, 2 first hand-set weights, 3 the planner without legal()'s pruning, 4 a second fit, 5 a third (it stalls), 6 the second with sense.
  const weightsOf = [null, TUNE, HAND, TUNE, REFIT, THIRD, SENSE].map(w => w && FEATURES.map(k => w[k]));
  // Blue's chance of the next point, a first guess that search corrects.
  function guess(s) {
    if (!brainOf(s)) return guessOld(s);
    const f = features(s), weights = weightsOf[brainOf(s)];
    let z = 0;
    for (let i = 0; i < f.length; i++) z += weights[i] * f[i];
    return 1 / (1 + Math.exp(-z));
  }

  // Leaves out actions that almost never help, so the search spends its time on real plans:
  // ramps that lead off the board, and tearing down your own piece with nobody near who could use it.
  function legal(s, out) {
    out = legalAll(s, out);
    if (![1, 4, 5, 6].includes(s.R.brain[thinker])) return out;
    const t = s.turn, c = s.pos[t], f = s.pos[1 - t], near = s.g.near, W = s.g.W;
    let k = 0;
    for (let i = 0; i < out.length; i++) {
      const a = out[i], type = a >> 2, d = a & 3, n = near[c * 4 + d];
      if ((type === RAMP_UP || type === RAMP_DOWN) && near[n * 4 + d] < 0) continue;
      if (type === BREAK && s.own[n] === t && n !== f && Math.abs(f % W - n % W) + Math.abs(((f / W) | 0) - ((n / W) | 0)) > 4) continue;
      out[k++] = a;
    }
    out.length = k;
    return out;
  }
