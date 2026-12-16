// macro.Planner.observe: the walk graph, reach, goals and the option mask of
// one player row, from the match and that player's memory of the opponent.
#include "rl.h"

namespace irr {
namespace rl {

static const int GOAL_OPTION[NGOAL] = {ATTACK_O, ATTACK_O + 1, ATTACK_O + 2, HEAVY_O,
                                       BREAK_O, BREAK_O + 1, BREAK_O + 2,
                                       BUILD_O, BUILD_O + 1, BUILD_O + 2, BUILD_O + 3,
                                       BUILD_O + 4, BUILD_O + 5, BUILD_O + 6, BUILD_O + 7,
                                       PUSH, CHASE, RETREAT, AROUND};

int goal_option(int slot) { return GOAL_OPTION[slot]; }

void grid_to_window(int p, int k, int out[3]) {
  int s = sgn(p);
  int ix = k / (GY * GZ), iy = (k / GZ) % GY, iz = k % GZ;
  out[0] = s * (ix + GX0) + HX;
  out[1] = iy + GY0 + HY;
  out[2] = s * (iz + GZ0) + HZ;
}

static void attack_goals(M m, R r, int p) {
  int s = sgn(p), q = 1 - p;
  int on_idx[3];
  bool oon = node_of(r, r.opp_pos(), on_idx);
  const u8* fm = r.from_me();
  const u8* g = r.g();
  bool opp_live = !m.pending(q);
  bool reach_opp = oon && fm[gi(on_idx[0], on_idx[1], on_idx[2])] < FAR;
  const float* op = r.opp_pos();
  const float* mp = m.pos(p);
  float d[3] = {op[0] - mp[0], op[1] - mp[1], op[2] - mp[2]};
  float gap = fnorm3(d);
  for (int i = 0; i < 3; i++) {
    r.goal(GS_ATTACK)[i] = on_idx[i];
    r.goal(GS_HEAVY)[i] = on_idx[i];
    r.opp_node()[i] = on_idx[i];
  }
  r.opp_on() = oon;
  bool ok = opp_live && (reach_opp || gap < (float)OPP_NEAR);
  r.goal_ok(GS_ATTACK) = ok;
  r.goal_ok(GS_HEAVY) = ok;
  for (int k = 1; k <= 2; k++) {
    int dz = k == 1 ? 1 : -1;
    i64 side[3] = {on_idx[0] + r.origin()[0], on_idx[1] + r.origin()[1], on_idx[2] + dz * s + r.origin()[2]};
    int si[3];
    bool sin = grid_index(r, side, si);
    int f = gi(si[0], si[1], si[2]);
    r.goal_ok(GS_ATTACK + k) = sin && oon && (g[f] & G_NODE) && fm[f] < FAR && opp_live;
    for (int i = 0; i < 3; i++) r.goal(GS_ATTACK + k)[i] = si[i];
  }
}

static void open_edge(R r, bool* found_out) {
  const int dirs[4][2] = {{0, 1}, {0, -1}, {1, 0}, {-1, 0}};
  const u8* g = r.g();
  const i64* o = r.origin();
  const i64* n = r.node();
  float* edge = r.edge_dir();
  edge[0] = edge[1] = edge[2] = 0.0f;
  bool found = false;
  for (int k = 0; k < 4 && !found; k++) {
    int dx = dirs[k][0], dz = dirs[k][1];
    i64 side[3] = {n[0] + dx + o[0], n[1] + o[1], n[2] + dz + o[2]};
    i64 below[3] = {side[0], side[1] - 1, side[2]};
    int si[3], bi[3];
    bool sin = grid_index(r, side, si), bin = grid_index(r, below, bi);
    bool empty = !(sin && (g[gi(si[0], si[1], si[2])] & G_ANY)) && !(bin && (g[gi(bi[0], bi[1], bi[2])] & G_ANY));
    if (empty) {
      edge[0] = (float)dx;
      edge[2] = (float)dz;
      found = true;
    }
  }
  *found_out = found;
}

// macro.throw_solution in float32.
static void throw_solution(const float eye[3], const float t[3], i64* hold_out, float* pitch_out, bool* ok_out) {
  const float g = (float)THROW_GRAVITY;
  float d[3] = {t[0] - eye[0], t[1] - eye[1], t[2] - eye[2]};
  float dist = std::sqrt(d[0] * d[0] + d[2] * d[2]);
  if (dist < 1e-3f) dist = 1e-3f;
  float dy = d[1];
  const double th = THROW_PITCH;
  float c2 = (float)(2 * std::cos(th) * std::cos(th));
  float denom = c2 * (dist * (float)std::tan(th) - dy);
  float den = denom < 1e-6f ? 1e-6f : denom;
  float v_need = std::sqrt(g * (dist * dist) / den);
  const float span = (float)(GRENADE_MAX_SPEED - GRENADE_MIN_SPEED);
  float h = std::ceil((v_need - (float)GRENADE_MIN_SPEED) / span / (float)DT);
  h = fclamp(h, 1.0f, (float)MAX_HOLD);
  i64 hold = (i64)h;
  float v = (float)GRENADE_MIN_SPEED + span * ((float)hold * (float)DT);
  float v2 = v * v;
  float v4 = (float)std::pow((double)v, 4.0);
  float disc = v4 - g * (g * (dist * dist) + (2.0f * dy) * v2);
  float tan_low = (v2 - std::sqrt(disc < 0 ? 0.0f : disc)) / (g * dist);
  *hold_out = hold;
  *pitch_out = fatan(tan_low);
  *ok_out = disc >= 0 && dist >= (float)THROW_MIN && dist <= (float)THROW_MAX;
}

static void grenades(M m, R r, int p) {
  int q = 1 - p;
  bool live = r.live();
  bool smoke = m.smoke_left(p) > 0, impulse = m.impulse_left(p) > 0;
  bool calm = !(m.stun_left(p) > 0) || !m.stun_heavy(p);
  bool opp_live = !m.pending(q);
  float* at = r.throw_at();
  const float* op = r.opp_pos();
  at[0] = op[0] - 0.0f;
  at[1] = op[1] - (float)THROW_DROP;
  at[2] = op[2] - 0.0f;
  float eye[3];
  py_camera_pos(m.pos(p), m.yaw(p), eye);
  bool ok;
  throw_solution(eye, at, &r.throw_hold(), &r.throw_pitch(), &ok);
  u8* mask = r.mask();
  mask[SMOKE_O] = live && calm && smoke;
  mask[SMOKE_AT] = live && calm && smoke && opp_live && ok;
  mask[IMPULSE_AT] = live && calm && impulse && opp_live && ok;
}

void planner_observe(M m, R r, int p) {
  grid_build(m, r, p);
  int n[3];
  bool on = node_of(r, m.pos(p), n);
  for (int i = 0; i < 3; i++) r.node()[i] = n[i];
  r.on() = on;
  u8* fm = r.from_me();
  distances(r, gi(n[0], n[1], n[2]), on, true, fm);
  bool live = !m.pending(p) && m.respawn_left(p) <= 0;
  r.live() = live;
  for (int i = 0; i < 3; i++) r.opp_pos()[i] = m.mem_pos(p)[i];
  r.opp_yaw() = m.mem_yaw(p);
  r.opp_seen() = m.mem_seen(p);
  u8* mask = r.mask();
  for (int i = 0; i < COUNT; i++) mask[i] = 0;
  mask[WAIT] = 1;
  for (int i = 0; i < 18; i++) mask[NUDGE + i] = live;
  for (int k = 0; k < CELLS; k++) {
    int w[3];
    grid_to_window(p, k, w);
    bool rk = fm[gi(w[0], w[1], w[2])] < FAR;
    r.reach()[k] = rk;
    for (int j = 0; j < SPOTS; j++) mask[GOTO + k * SPOTS + j] = rk && live;
  }
  attack_goals(m, r, p);
  goals_break(m, r, p);
  goals_build(m, r, p);
  goals_advance(m, r, p);
  for (int k = 0; k < NGOAL; k++) mask[GOAL_OPTION[k]] = r.goal_ok(k) && live;
  bool open;
  open_edge(r, &open);
  mask[SUICIDE] = open && on && live;
  grenades(m, r, p);
}

}  // namespace rl
}  // namespace irr
