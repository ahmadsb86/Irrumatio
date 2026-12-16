// rl/pilot.py: carries out one player row's plan for one tick: keys to hold,
// how far to turn (capped at 900 deg/s) and when to press.
#include "rl.h"

namespace irr {
namespace rl {

static const float TURN_RATE = (float)((900.0 * (PI / 180.0)) * DT);
static const float ARRIVE = 0.15f, OPP_STOP = 0.9f, GUARD_AHEAD = 0.4f;
static const float SWING_REACH = (float)(HIT_RANGE - 0.1), SWING_YAW = 0.2f, SWING_PITCH = 0.35f, AIM_TOL = 0.06f;
static const float FLANK_RANGE = 2.2f, FLANK_GAP = 1.0f, FLANK_OFF = 0.3f, FLANK_DY = 0.6f;
// spaces.MOVE_BITS[KEY_OF_K[k]] for k = -4..4.
static const i64 KEY_TABLE[9] = {BACK, BACK | LEFT, LEFT, FORWARD | LEFT, FORWARD, FORWARD | RIGHT, RIGHT, BACK | RIGHT, BACK};

static i64 keys_for(const float v[3], float yaw) {
  float sn = fsin(yaw), cs = fcos(yaw);
  float fx = -sn, fz = -cs, rx = cs, rz = -sn;
  float vf = v[0] * fx + v[2] * fz, vr = v[0] * rx + v[2] * rz;
  i64 k = rint64(fatan2(vr, vf) / (float)(PI / 4));
  k = k < -4 ? -4 : (k > 4 ? 4 : k);
  return fnorm2(v[0], v[2]) > 1e-3f ? KEY_TABLE[k + 4] : 0;
}

static bool ground_ahead(R r, const float* pos, const float v[3]) {
  float fl[3] = {v[0], 0.0f, v[2]};
  float n = fnorm3(fl);
  if (n < 1e-6f) n = 1e-6f;
  float ahead[3];
  for (int i = 0; i < 3; i++) ahead[i] = pos[i] + (fl[i] / n) * GUARD_AHEAD;
  i64 bc[3];
  base_cell(ahead, bc);
  int idx[3];
  bool inside = grid_index(r, bc, idx);
  int by = idx[1] - 1 < 0 ? 0 : idx[1] - 1;
  const u8* g = r.g();
  return inside && ((g[gi(idx[0], idx[1], idx[2])] & G_ANY) || (g[gi(idx[0], by, idx[2])] & G_ANY));
}

static void look_at(const float eye[3], const float pt[3], float* yaw, float* pitch, float* dist) {
  float d[3] = {pt[0] - eye[0], pt[1] - eye[1], pt[2] - eye[2]};
  *yaw = fatan2(-d[0], -d[2]);
  float h = std::sqrt(d[0] * d[0] + d[2] * d[2]);
  *pitch = fatan2(d[1], h < 1e-4f ? 1e-4f : h);
  *dist = fnorm3(d);
}

static bool filled(M m, const i64* c) {
  for (int s = 0; s < m.b->P; s++) {
    const i64* w = m.cell(s);
    if (m.kind(s) != EMPTY && w[0] == c[0] && w[1] == c[1] && w[2] == c[2]) return true;
  }
  return false;
}

void pilot_tick(M m, R r, int p, int k, i64* bits_out, float* dyaw_out, float* dpitch_out) {
  int q = 1 - p;
  const float* pos = m.pos(p);
  float yaw = m.yaw(p), pitch = m.pitch(p);
  bool seen = r.opp_seen();
  const float* opp = seen ? m.pos(q) : r.opp_pos();
  float opp_yaw = seen ? m.yaw(q) : r.opp_yaw();
  int node[3];
  bool on = node_of(r, pos, node);
  const u8* tg = r.p_to_goal();
  int left = tg[gi(node[0], node[1], node[2])];
  bool on_path = on && left < FAR;
  bool has_next = false;
  int best = NG;
  if (on_path && left > 0) {
    int nb[32];
    int n = neighbours(r, gi(node[0], node[1], node[2]), nb);
    for (int j = 0; j < n; j++)
      if (tg[nb[j]] == left - 1 && nb[j] < best) best = nb[j];
    has_next = best < NG;
  }
  bool at_goal = on && left == 0;
  float tgt[3];
  if (has_next) {
    int ni[3] = {best / (NY * NZ), (best / NZ) % NY, best % NZ};
    centre(r, ni, tgt);
  } else {
    int gl[3] = {(int)r.p_goal()[0], (int)r.p_goal()[1], (int)r.p_goal()[2]};
    centre(r, gl, tgt);
    for (int i = 0; i < 3; i++) tgt[i] = tgt[i] + r.p_offset()[i];
  }
  float* wp = r.waypoint();
  if (on)
    for (int i = 0; i < 3; i++) wp[i] = tgt[i];
  float v[3] = {wp[0] - pos[0], 0.0f, wp[2] - pos[2]};
  bool here = at_goal && fnorm3(v) < ARRIVE;
  if (!(r.p_walk() && !here)) v[0] = v[1] = v[2] = 0.0f;
  float to_opp[3] = {opp[0] - pos[0], 0.0f, opp[2] - pos[2]};
  bool stop = r.p_stop();
  bool direct = stop && !on_path;
  if (direct)
    for (int i = 0; i < 3; i++) v[i] = to_opp[i];
  float tn = fnorm3(to_opp);
  if (stop && tn < OPP_STOP) v[0] = v[1] = v[2] = 0.0f;
  bool flank = stop && on && tn < FLANK_RANGE && std::fabs(opp[1] - pos[1]) < FLANK_DY;
  if (flank) {
    float side = pos[2] >= opp[2] ? 1.0f : -1.0f;
    float toward = opp[0] >= pos[0] ? 1.0f : -1.0f;
    float c[3];
    centre(r, node, c);
    float fv[3] = {(opp[0] - toward * FLANK_GAP) - pos[0], 0.0f, (c[2] + side * FLANK_OFF) - pos[2]};
    if (!(fnorm3(fv) > (float)(0.15 / 3))) fv[0] = fv[1] = fv[2] = 0.0f;
    for (int i = 0; i < 3; i++) v[i] = fv[i];
  }
  bool guard = direct || flank || !(on_path && has_next);
  if (guard && !ground_ahead(r, pos, v)) v[0] = v[1] = v[2] = 0.0f;
  if (r.p_nudge() >= 0)
    for (int i = 0; i < 3; i++) v[i] = r.p_nudge() > 0 ? r.p_nudge_vec()[i] : 0.0f;
  i64 bits = keys_for(v, yaw) | (r.p_jump() ? JUMP : 0);
  // Where to look.
  float eye[3], opp_c[3];
  py_camera_pos(pos, yaw, eye);
  py_target_center(opp, opp_yaw, opp_c);
  float o_yaw, o_pitch, o_dist, pt_yaw, pt_pitch, pt_dist;
  look_at(eye, opp_c, &o_yaw, &o_pitch, &o_dist);
  look_at(eye, r.p_point(), &pt_yaw, &pt_pitch, &pt_dist);
  bool moving = fnorm3(v) > 1e-3f;
  float want_yaw = moving ? fatan2(-v[0], -v[2]) : yaw;
  float want_pitch = moving ? 0.0f : pitch;
  i64 aim = r.p_aim();
  if (aim == 1 || aim == 3) {
    want_yaw = o_yaw;
    want_pitch = o_pitch;
  }
  if (aim == 2 && at_goal) {
    want_yaw = pt_yaw;
    want_pitch = pt_pitch;
  }
  i64 thr = r.p_throw();
  if (thr >= 2) {
    float ty, tp, td;
    look_at(eye, r.throw_at(), &ty, &tp, &td);
    want_yaw = ty;
    want_pitch = r.throw_pitch();
  }
  float ey = fwrap(want_yaw - yaw), ep = want_pitch - pitch;
  *dyaw_out = fclamp(ey, -TURN_RATE, TURN_RATE);
  *dpitch_out = fclamp(ep, -TURN_RATE, TURN_RATE);
  // Presses: swing at them, break, build (once per decision).
  i64 press = r.p_press();
  bool can = m.can_attack(p);
  bool swing = aim == 3 && can && !m.pending(q) && o_dist < SWING_REACH && thr == 0 && std::fabs(ey) < SWING_YAW &&
               std::fabs(ep) < SWING_PITCH;
  bool aimed = aim == 2 && at_goal && std::fabs(ey) < AIM_TOL && std::fabs(ep) < AIM_TOL;
  bool breaking = false, building = false;
  if (aimed) {
    bool fill = filled(m, r.p_target());
    bool is_break = (press & (ATTACK | HEAVY)) != 0;
    breaking = is_break && fill && can && pt_dist < (float)(BREAK_RANGE - 0.05);
    building = !is_break && !fill && m.grounded(p) >= GROUND_TIME_TO_BUILD && pt_dist < (float)(BUILD_REACH - 0.05) &&
               !r.built();
    if (building) r.built() = 1;
  }
  if (swing || breaking || building) bits |= press;
  // Throws: drop a smoke on the first tick; or aim, press, hold, let go.
  i64 hold = r.throw_hold();
  bool drop = thr == 1 && k == 0;
  bool throwing = thr >= 2;
  bool t_aimed = std::fabs(ey) < AIM_TOL && std::fabs(ep) < AIM_TOL;
  bool late = k >= DECISION_TICKS - 1 - hold;
  bool tpress = throwing && r.pressed_at() < 0 && (t_aimed || late) && k < DECISION_TICKS - 1;
  if (tpress) r.pressed_at() = k;
  bool held = r.pressed_at() >= 0;
  bool let_go = throwing && held && !tpress && !r.released() &&
                ((k - r.pressed_at() >= hold) || k == DECISION_TICKS - 1);
  if (let_go) r.released() = 1;
  if (drop || tpress) bits |= press;
  if (let_go) bits |= RELEASE;
  *bits_out = bits;
}

}  // namespace rl
}  // namespace irr
