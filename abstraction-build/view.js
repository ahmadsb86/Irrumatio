// Drawing the board straight from above: every piece fills exactly its own cell. Height is
// shown by brightness and a number; a thick edge is a wall you can't climb from the other side.
'use strict';
const $ = id => document.getElementById(id);
const TEAM = ['blue', 'red'], NAME = ['Blue', 'Red'];
const UNDER = new Set(['lamp', 'land', 'chasm']); // marks drawn below the targets
const CELL = 100, PAD = 8; // drawing units

const view = {
  size(s) { return { w: s.g.W * CELL + PAD * 2, h: s.g.L * CELL }; },
  xy(s, c) { return [PAD + (c % s.g.W) * CELL, ((c / s.g.W) | 0) * CELL]; },
  piece(G, s, c, k, h, own, base, className) {
    const [x, y] = view.xy(s, c), i = 3, w = CELL - 2 * i, ramp = k !== G.FLOOR, up = k - G.RAMP;
    const team = base >= 0 ? TEAM[base] + ' base' : own >= 0 ? TEAM[own] : 'neutral';
    let out = `<g class="piece ${team} ${className || ''}" data-cell="${c}" style="--h:${h}">`;
    if (ramp) { // darker at the low end, lighter at the high end, like the floors it joins
      const [x1, y1, x2, y2] = [[0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1], [1, 0, 0, 0]][up], id = `slope${c}${className === 'ghost' ? 'g' : ''}`;
      out += `<linearGradient id="${id}" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}"><stop offset="0" class="low"/><stop offset="1" class="high"/></linearGradient>` +
        `<rect class="top" style="fill:url(#${id})" x="${x + i}" y="${y + i}" width="${w}" height="${w}"/>` +
        `<g class="uphill" transform="translate(${x + CELL / 2} ${y + CELL / 2}) rotate(${up * 90})"><path d="M-20 26 L0 8 L20 26 M-20 2 L0 -16 L20 2"/></g>`;
    } else out += `<rect class="top" x="${x + i}" y="${y + i}" width="${w}" height="${w}"/>`;
    if (base < 0) out += `<text class="level" x="${x + 10}" y="${y + 25}">${ramp ? h + '→' + (h + 1) : h}</text>`;
    return out + '</g>';
  },
  // Thick edges where a neighbouring piece can't be walked up from.
  walls(G, s) {
    let out = '';
    for (let c = 0; c < s.g.N; c++) if (s.kind[c]) for (let d = 0; d < 4; d++) {
      const n = s.g.near[c * 4 + d];
      if (n < 0 || !s.kind[n] || G.canWalk(s, n, G.opp(d))) continue;
      const [x, y] = view.xy(s, c), e = CELL - 4;
      const [x1, y1, x2, y2] = [[4, 4, e, 4], [e, 4, e, e], [4, e, e, e], [4, 4, 4, e]][d];
      out += `<line class="wall" x1="${x + x1}" y1="${y + y1}" x2="${x + x2}" y2="${y + y2}"/>`;
    }
    return out;
  },

  // targets: Map cell -> { className, ghost: [kind, height] | null, label }
  board(G, s, targets) {
    const { w, h } = view.size(s), N = s.g.N;
    let out = '';
    for (let c = 0; c < N; c++) {
      const [x, y] = view.xy(s, c);
      out += `<rect class="void" data-cell="${c}" x="${x}" y="${y}" width="${CELL}" height="${CELL}"/>`;
    }
    const marks = G.marks ? G.marks(s) : [];
    for (let c = 0; c < N; c++) {
      const [x, y] = view.xy(s, c), t = targets.get(c);
      if (s.kind[c]) out += view.piece(G, s, c, s.kind[c], s.ht[c], s.own[c], s.base[c], t ? 'can ' + t.className : '');
      else if (t && t.ghost) out += view.piece(G, s, c, t.ghost[0], t.ghost[1], s.turn, -1, 'ghost');
      for (const m of marks) if (m.cell === c && UNDER.has(m.kind)) out += view.mark(m, x, y); // under the targets
      if (t) {
        out += `<g class="target ${t.className}" data-cell="${c}"><circle cx="${x + CELL / 2}" cy="${y + CELL / 2}" r="13"/>` +
          (t.label ? `<text x="${x + CELL / 2}" y="${y + CELL / 2 + 34}">${t.label}</text>` : '') + '</g>';
      }
    }
    out += view.walls(G, s);
    out += marks.filter(m => !UNDER.has(m.kind)).map(m => view.mark(m, ...view.xy(s, m.cell))).join('');
    let svg = $('board').querySelector('#pieces');
    if (!svg) {
      $('board').innerHTML = '<g id="pieces"></g><g id="tokens"></g>';
      svg = $('board').querySelector('#pieces');
    }
    $('board').setAttribute('viewBox', `0 -${PAD} ${w} ${h + PAD * 2}`);
    $('board').style.setProperty('--shape', w / (h + PAD * 2));
    svg.innerHTML = out;
    view.players(G, s);
  },
  mark(m, x, y) {
    const team = m.team >= 0 ? TEAM[m.team] : 'neutral', at = `transform="translate(${x + CELL / 2} ${y + CELL / 2})"`;
    const shape = {
      flag: '<path d="M22 26 V-34 M22 -34 L48 -22 L22 -10"/>',
      crown: '<path d="M-16 -24 L-16 -42 L-6 -32 L0 -44 L6 -32 L16 -42 L16 -24 Z"/>',
      shield: '<path d="M-38 -30 H-18 V-16 Q-18 -4 -28 0 Q-38 -4 -38 -16 Z"/>',
      crack: '<path d="M-34 -30 L-14 -10 L-24 2 L-4 30"/>',
      lamp: '<circle class="halo" r="42"/><path d="M0 -30 L26 0 L0 30 L-26 0 Z"/>',
      land: '<rect x="-50" y="-50" width="100" height="100"/>',
      chasm: '<rect x="-50" y="-50" width="100" height="100"/>',
      dot: '<circle r="9" cx="30" cy="-30"/>',
    }[m.kind] || '<circle r="9" cx="30" cy="-30"/>';
    return `<g class="mark ${m.kind} ${team}" ${at}>${shape}${m.label !== undefined && m.label !== '' ? `<text x="30" y="40">${m.label}</text>` : ''}</g>`;
  },
  players(G, s) {
    const box = $('board').querySelector('#tokens');
    for (const t of [0, 1]) {
      let el = box.querySelector('.' + TEAM[t]);
      if (!el) {
        box.insertAdjacentHTML('beforeend', `<g class="player ${TEAM[t]}"><ellipse class="shade" cx="0" cy="12" rx="25" ry="12"/><circle r="25" cy="-4"/><text y="4"></text></g>`);
        el = box.querySelector('.' + TEAM[t]);
      }
      const [x, y] = view.xy(s, s.pos[t]), mine = s.turn === t && s.winner < 0;
      el.style.transform = `translate(${x + CELL / 2}px, ${y + CELL / 2}px)`;
      el.classList.toggle('active', mine);
      el.querySelector('text').textContent = mine ? s.left : '';
    }
  },
};
