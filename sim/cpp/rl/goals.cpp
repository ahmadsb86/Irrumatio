// Goals of the break, build and advance options (rl/macro_goals.py): which
// node to stand on, which cell to break or build, and whether that's possible.
#include "rl.h"

namespace irr {
namespace rl {

static inline int flat(const int i[3]) { return gi(i[0], i[1], i[2]); }
static inline void unflat(int f, int out[3]) {
  out[0] = f / (NY * NZ);
  out[1] = (f / NZ) % NY;
  out[2] = f % NZ;
}

// GoalsMixin._near: the reachable node beside a piece, fewest moves away.
static bool near_node(R r, const int c[3], bool ok, int out[3]) {
  const u8* fm = r.from_me();
  const u8* g = r.g();
  int best = 0, bestd = 256;
  if (ok) {
    for (int dx = -1; dx <= 1; dx++)
      for (int dz = -1; dz <= 1; dz++)
        for (int dy = -1; dy <= 1; dy++) {
          if (!dx && !dz) continue;
          int x = c[0] + dx, y = c[1] + dy, z = c[2] + dz;
          if (x < 0 || x >= NX || y < 0 || y >= NY || z < 0 || z >= NZ) continue;
          int f = gi(x, y, z);
          if (!(g[f] & G_ANY)) continue;
          if (fm[f] < bestd || (fm[f] == bestd && f < best)) {
            bestd = fm[f];
            best = f;
          }
        }
  }
  unflat(best, out);
  return ok && bestd < FAR;
}

static bool breakable(R r, const int idx[3], bool ok) {
  const i64* o = r.origin();
  i64 c[3] = {idx[0] + o[0], idx[1] + o[1], idx[2] + o[2]};
  return ok && (r.g()[flat(idx)] & G_ANY) && !spawn_cell(c);
}

void goals_break(M m, R r, int p) {
  int s = sgn(p);
  const i64* o = r.origin();
  int tidx[3][3];
  bool tok[3];
  for (int i = 0; i < 3; i++) tidx[0][i] = (int)r.opp_node()[i];
  tok[0] = breakable(r, tidx[0], r.opp_on());
  // The first bridge floor ahead of me within a few cells.
  const i64* my = r.node();
  int found_idx[3] = {(int)my[0], (int)my[1], (int)my[2]};
  bool found = false;
  for (int k = BREAK_SEARCH; k >= 1; k--) {
    i64 w[3] = {my[0] + k * s + o[0], (i64)LINE_Y, 0};
    int ci[3];
    bool cin = grid_index(r, w, ci);
    bool ok = cin && breakable(r, ci, cin) && (r.g()[flat(ci)] & G_NODE);
    if (ok) {
      for (int i = 0; i < 3; i++) found_idx[i] = ci[i];
      found = true;
    }
  }
  for (int i = 0; i < 3; i++) tidx[1][i] = found_idx[i];
  tok[1] = found && r.on();
  // Their nearest build.
  i64 who = p == 0 ? 2 : 1;
  const float* mp = m.pos(p);
  int j = 0;
  float best = 1e9f;
  for (int sl = 0; sl < m.b->P; sl++) {
    float d = 1e9f;
    if (m.owner(sl) == who && m.kind(sl) != EMPTY) {
      const i64* c = m.cell(sl);
      float v[3] = {(float)c[0] - mp[0], (float)c[1] - mp[1], (float)c[2] - mp[2]};
      d = fnorm3(v);
    }
    if (sl == 0 || d < best) {
      best = d;
      j = sl;
    }
  }
  bool cin = grid_index(r, m.cell(j), tidx[2]);
  tok[2] = cin && best < 1e8f;
  for (int k = 0; k < 3; k++) {
    bool ok = breakable(r, tidx[k], tok[k]);
    int goal[3];
    bool gok = near_node(r, tidx[k], ok, goal);
    for (int i = 0; i < 3; i++) {
      r.goal(GS_BREAK + k)[i] = goal[i];
      r.break_cell(k)[i] = tidx[k][i];
    }
    r.goal_ok(GS_BREAK + k) = gok;
  }
}

void goals_build(M m, R r, int p) {
  int s = sgn(p);
  const i64* my = r.node();
  const i64* o = r.origin();
  const u8* g = r.g();
  int myi[3] = {(int)my[0], (int)my[1], (int)my[2]};
  u8 f = g[flat(myi)];
  bool on = r.on();
  bool on_ramp = (f & G_RAMPS) && on;
  int rdir = 0;
  for (int k = 0; k < 4; k++)
    if (f & (G_RAMP0 << k)) rdir = k;
  int ex = AXES[rdir][0], ez = AXES[rdir][1];
  i64 quota = m.w_quota(p);
  for (int kind = 0; kind < 2; kind++)
    for (int k = 0; k < 4; k++) {
      int dx = DIRS[k][0] * s, dz = DIRS[k][1] * s;
      bool along = on_ramp && dx == ex && dz == ez;
      bool back = on_ramp && dx == -ex && dz == -ez;
      i64 cell[3] = {my[0] + dx, my[1], my[2] + dz};
      bool ok;
      float py;
      if (kind == 0) {
        if (back) cell[1] -= 1;
        ok = !on_ramp || along || back;
        py = 0.0f;
      } else {
        cell[1] += 1;
        ok = !on_ramp || along;
        py = -0.5f;
      }
      i64 w[3] = {cell[0] + o[0], cell[1] + o[1], cell[2] + o[2]};
      int ci[3];
      bool cin = grid_index(r, w, ci);
      ok = ok && on && cin && !(g[flat(ci)] & G_ANY) && cost_of(w[1]) <= quota;
      int idx = kind * 4 + k;
      for (int i = 0; i < 3; i++) {
        r.goal(GS_BUILD + idx)[i] = my[i];
        r.build_cell(idx)[i] = w[i];
      }
      r.goal_ok(GS_BUILD + idx) = ok;
      float* pt = r.build_point(idx);
      pt[0] = (float)w[0] + 0.0f;
      pt[1] = (float)w[1] + py;
      pt[2] = (float)w[2] + 0.0f;
    }
}

// GoalsMixin._front_act: on the frontier, what to do with the cell one step on.
static void front_act(R r, const int front[3], const int step[3], i64 quota, int my_rdir, i64* act_out, i64* cell_out,
                      bool* at_front_out) {
  const i64* n = r.node();
  const i64* o = r.origin();
  const u8* g = r.g();
  bool at_front = front[0] == n[0] && front[1] == n[1] && front[2] == n[2] && r.on() &&
                  (step[0] || step[1] || step[2]);
  i64 a[3] = {n[0] + o[0] + step[0], n[1] + o[1] + step[1], n[2] + o[2] + step[2]};
  i64 au[3] = {a[0], a[1] + 1, a[2]};
  int ai[3], ui[3];
  bool a_in = grid_index(r, a, ai), u_in = grid_index(r, au, ui);
  bool in_arena = a[0] >= 0 && a[0] < LINE_LENGTH;
  int rd = my_rdir < 0 ? 0 : my_rdir;
  bool ramp_ok = my_rdir < 0 || (AXES[rd][0] == step[0] && AXES[rd][1] == step[2]);
  bool wall = u_in && (g[flat(ui)] & G_RAMPS) && !spawn_cell(au);
  bool block = a_in && (g[flat(ai)] & G_ANY) && !spawn_cell(a) && !wall;
  bool line = a[1] == LINE_Y && a[2] == 0 && in_arena;
  bool gap = a_in && !(g[flat(ai)] & G_ANY) && !wall && (line || cost_of(a[1]) <= quota);
  i64 act = (wall || block) ? 1 : (gap ? 2 : 0);
  if (!(at_front && in_arena && ramp_ok)) act = 0;
  *act_out = act;
  for (int i = 0; i < 3; i++) cell_out[i] = wall ? au[i] : a[i];
  *at_front_out = at_front;
}

// Best score's cell (first in window order); `lane` < 99 limits to world z == lane.
static int argmax_front(R r, int d, int lane, bool* has) {
  const u8* fm = r.from_me();
  const i64 oz = r.origin()[2];
  i64 best = -(i64)1e18;
  int bi = 0;
  for (int f = 0; f < NG; f++) {
    int x = f / (NY * NZ), z = f % NZ;
    bool ok = fm[f] < FAR && (lane == 99 || z + oz == lane);
    i64 sc = ok ? (i64)d * x * 64 - fm[f] : -(i64)1000000;
    if (sc > best) {
      best = sc;
      bi = f;
    }
  }
  if (has) *has = best > -100000;
  return bi;
}

void goals_advance(M m, R r, int p) {
  int s = sgn(p);
  const float* mp = m.pos(p);
  const float* op = r.opp_pos();
  float to_opp = op[0] - mp[0];
  int chase_dir = to_opp > 0.5f ? 1 : (to_opp < -0.5f ? -1 : 0);
  i64 quota = m.w_quota(p);
  const i64* n = r.node();
  int ni[3] = {(int)n[0], (int)n[1], (int)n[2]};
  u8 f = r.g()[flat(ni)];
  int my_rdir = -1;
  for (int k = 0; k < 4; k++)
    if (f & (G_RAMP0 << k)) my_rdir = k;
  bool attack_ok = r.goal_ok(GS_ATTACK);
  r.chase_attack() = attack_ok;
  bool on = r.on();
  const int ds[3] = {s, chase_dir, -s};
  for (int j = 0; j < 3; j++) {
    int d = ds[j];
    int front[3];
    unflat(argmax_front(r, d, 99, nullptr), front);
    int step[3] = {d, 0, 0};
    bool at_front;
    front_act(r, front, step, quota, my_rdir, &r.adv_act(j), r.adv_cell(j), &at_front);
    bool ok = on && d != 0 && (!at_front || r.adv_act(j) > 0);
    if (j == 1) ok = ok || attack_ok;
    for (int i = 0; i < 3; i++) r.goal(GS_PUSH + j)[i] = front[i];
    r.goal_ok(GS_PUSH + j) = ok;
  }
  // AROUND: PUSH along a side lane.
  int away = mp[2] < op[2] - 0.05f ? -1 : 1;
  bool has0, has1;
  int f0 = argmax_front(r, s, away, &has0);
  int f1 = argmax_front(r, s, -away, &has1);
  bool other = has1 && !has0;
  int lane = other ? -away : away;
  bool found = has0 || has1;
  int front[3];
  if (found)
    unflat(other ? f1 : f0, front);
  else
    for (int i = 0; i < 3; i++) front[i] = ni[i];
  int step[3] = {found ? s : 0, 0, found ? 0 : lane};
  bool at_front;
  front_act(r, front, step, quota, my_rdir, &r.adv_act(3), r.adv_cell(3), &at_front);
  for (int i = 0; i < 3; i++) r.goal(GS_PUSH + 3)[i] = front[i];
  r.goal_ok(GS_PUSH + 3) = on && (!at_front || r.adv_act(3) > 0);
}

}  // namespace rl
}  // namespace irr
