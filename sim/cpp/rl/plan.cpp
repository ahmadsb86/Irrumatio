// macro.Planner.plan: the chosen option of one player row -> the plan the
// pilot carries out this decision (p_* fields).
#include "rl.h"

namespace irr {
namespace rl {

static const i64 BREAK_PRESS = EQUIP_BAT | HEAVY;

static void ramp_dip(R r, const i64* cell, float out[3]) {
  int idx[3];
  bool inside = grid_index(r, cell, idx);
  bool ramp = inside && (r.g()[gi(idx[0], idx[1], idx[2])] & G_RAMPS);
  out[0] = (float)cell[0] - 0.0f;
  out[1] = (float)cell[1] - (ramp ? 0.5f : 0.0f);
  out[2] = (float)cell[2] - 0.0f;
}

void plan(M m, R r, int p, i64 o) {
  (void)m;
  int s = sgn(p);
  int cat = category(o);
  int goal[3] = {(int)r.node()[0], (int)r.node()[1], (int)r.node()[2]};
  // Grid spots.
  i64 k = o - GOTO;
  k = k < 0 ? 0 : (k > GOTO_N - 1 ? GOTO_N - 1 : k);
  if (cat == CAT_GOTO) grid_to_window(p, (int)(k / SPOTS), goal);
  int spot = cat == CAT_GOTO ? (int)(k % SPOTS) : 0;
  static const float SX[5] = {0.0f, 1.0f, -1.0f, 0.0f, 0.0f}, SZ[5] = {0.0f, 0.0f, 0.0f, 1.0f, -1.0f};
  float* off = r.p_offset();
  off[0] = (SX[spot] * (float)SPOT_OFF) * (float)s;
  off[1] = 0.0f;
  off[2] = (SZ[spot] * (float)SPOT_OFF) * (float)s;
  for (int g = 0; g < NGOAL; g++)
    if (o == goal_option(g))
      for (int i = 0; i < 3; i++) goal[i] = (int)r.goal(g)[i];
  // CHASE with the opponent in reach is ATTACK.
  if (o == CHASE && r.chase_attack()) {
    o = ATTACK_O;
    cat = CAT_ATTACK;
    for (int i = 0; i < 3; i++) goal[i] = (int)r.goal(GS_ATTACK)[i];
  }
  bool walk = cat >= CAT_GOTO && o != SUICIDE;
  const bool walk_path = walk;  // to_goal is planned before throws stop walking (macro.py)
  i64 aim = 0;
  if (cat == CAT_WAIT) aim = 1;
  if (cat == CAT_ATTACK) aim = 3;
  if (cat == CAT_BREAK || cat == CAT_BUILD) aim = 2;
  float point[3] = {0.0f, 0.0f, 0.0f};
  i64 target[3] = {0, 0, 0};
  i64 press = 0;
  const i64* org = r.origin();
  for (int j = 0; j < 3; j++)
    if (o == BREAK_O + j) {
      const i64* c = r.break_cell(j);
      i64 cell[3] = {c[0] + org[0], c[1] + org[1], c[2] + org[2]};
      ramp_dip(r, cell, point);
      for (int i = 0; i < 3; i++) target[i] = cell[i];
      press = BREAK_PRESS;
    }
  for (int j = 0; j < 8; j++)
    if (o == BUILD_O + j) {
      for (int i = 0; i < 3; i++) {
        point[i] = r.build_point(j)[i];
        target[i] = r.build_cell(j)[i];
      }
      press = j < 4 ? FLOOR_KEY : RAMP_KEY;
    }
  const int adv[4] = {PUSH, CHASE, RETREAT, AROUND};
  for (int j = 0; j < 4; j++) {
    i64 act = r.adv_act(j);
    if (o != adv[j] || act <= 0) continue;
    const i64* cell = r.adv_cell(j);
    aim = 2;
    for (int i = 0; i < 3; i++) target[i] = cell[i];
    if (act == 1) {
      ramp_dip(r, cell, point);
      press = BREAK_PRESS;
    } else if (act == 2) {
      for (int i = 0; i < 3; i++) point[i] = (float)cell[i];
      press = FLOOR_KEY;
    }
  }
  if (cat == CAT_ATTACK) press = EQUIP_BAT | ATTACK;
  if (cat == CAT_HEAVY) {
    press = EQUIP_BAT | HEAVY;
    aim = 3;
  }
  i64 thr = o == SMOKE_O ? 1 : (o == SMOKE_AT ? 2 : (o == IMPULSE_AT ? 3 : 0));
  if (o == SMOKE_O) press = EQUIP_SMOKE | HEAVY;
  if (o == SMOKE_AT) press = EQUIP_SMOKE | ATTACK;
  if (o == IMPULSE_AT) press = EQUIP_IMPULSE | ATTACK;
  walk = walk && thr == 0;
  i64 n = o - NUDGE;
  n = n < 0 ? 0 : (n > 17 ? 17 : n);
  i64 nudge_dir = n / 2;
  float ang = (float)(nudge_dir - 1) * (float)(PI / 4);
  float* nv = r.p_nudge_vec();
  if (o == SUICIDE) {
    for (int i = 0; i < 3; i++) nv[i] = r.edge_dir()[i];
  } else {
    nv[0] = fcos(ang) * (float)s;
    nv[1] = 0.0f;
    nv[2] = fsin(ang) * (float)s;
  }
  for (int i = 0; i < 3; i++) {
    r.p_goal()[i] = goal[i];
    r.p_point()[i] = point[i];
    r.p_target()[i] = target[i];
  }
  r.p_walk() = walk;
  distances(r, gi(goal[0], goal[1], goal[2]), walk_path, false, r.p_to_goal());
  r.p_aim() = aim;
  r.p_press() = press;
  r.p_nudge() = o == SUICIDE ? 1 : (cat == CAT_NUDGE ? nudge_dir : -1);
  r.p_jump() = cat == CAT_NUDGE && n % 2 == 1;
  r.p_stop() = o == ATTACK_O || o == HEAVY_O;
  r.p_throw() = thr;
}

void pilot_start(R r) {
  int n[3] = {(int)r.node()[0], (int)r.node()[1], (int)r.node()[2]};
  centre(r, n, r.waypoint());
  r.built() = 0;
  r.pressed_at() = -1;
  r.released() = 0;
}

}  // namespace rl
}  // namespace irr
