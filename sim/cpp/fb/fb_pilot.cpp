// The free bot's pilot: turns one decision's head choices into a tick's keys,
// turn and presses. Swings, throw starts, drops and releases press on the
// decision's first tick (with the aim the last decision left); turning is
// spread over the decision at a human-ish 900 deg/s; a build turns onto its
// cell by itself and presses once it is aimed.
#include <cmath>

#include "fb.h"

namespace irr {
namespace fb {

static const float TURN_RATE = (float)((900.0 * (PI / 180.0)) * DT);
static const float ARRIVE = 0.15f, GUARD_AHEAD = 0.4f, AIM_TOL = 0.06f;
static const int JUMP_TICKS = 3;
static const i64 KEY_TABLE[9] = {BACK, BACK | LEFT, LEFT, FORWARD | LEFT, FORWARD, FORWARD | RIGHT, RIGHT, BACK | RIGHT, BACK};

static i64 keys_for(const float v[3], float yaw) {
  float sn = std::sin(yaw), cs = std::cos(yaw);
  float fx = -sn, fz = -cs, rx = cs, rz = -sn;
  float vf = v[0] * fx + v[2] * fz, vr = v[0] * rx + v[2] * rz;
  if (std::sqrt(v[0] * v[0] + v[2] * v[2]) <= 1e-3f) return 0;
  long k = std::lround(std::atan2(vr, vf) / (float)(PI / 4));
  k = k < -4 ? -4 : (k > 4 ? 4 : k);
  return KEY_TABLE[k + 4];
}

static void eye_of(M m, int p, float out[3]) {
  double c[3];
  cam_pos(m, p, c);
  for (int i = 0; i < 3; i++) out[i] = (float)c[i];
}

static void look_at(const float eye[3], const float pt[3], float* yaw, float* pitch, float* dist) {
  float d[3] = {pt[0] - eye[0], pt[1] - eye[1], pt[2] - eye[2]};
  *yaw = std::atan2(-d[0], -d[2]);
  float h = std::sqrt(d[0] * d[0] + d[2] * d[2]);
  *pitch = std::atan2(d[1], h < 1e-4f ? 1e-4f : h);
  *dist = std::sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
}

static void snap_axis(float x, float z, int* dx, int* dz) {
  if (std::fabs(x) >= std::fabs(z)) {
    *dx = x >= 0 ? 1 : -1;
    *dz = 0;
  } else {
    *dx = 0;
    *dz = z >= 0 ? 1 : -1;
  }
}

// The cell a build choice fills and the point to aim at (like goals_build).
void build_target(M m, int p, int build, i64 cell[3], float pt[3]) {
  float yaw = m.yaw(p);
  float fx = -std::sin(yaw), fz = -std::cos(yaw), rx = std::cos(yaw), rz = -std::sin(yaw);
  int side = build % 3, kind = build / 3;
  float vx = side == 0 ? fx : (side == 1 ? -rx : rx), vz = side == 0 ? fz : (side == 1 ? -rz : rz);
  int dx, dz;
  snap_axis(vx, vz, &dx, &dz);
  i64 c[3];
  feet_cell(m.pos(p), c);
  cell[0] = c[0] + dx;
  cell[1] = c[1] + (kind == 1 ? 1 : 0);
  cell[2] = c[2] + dz;
  pt[0] = (float)cell[0];
  pt[1] = (float)cell[1] - (kind == 1 ? 0.5f : 0.0f);
  pt[2] = (float)cell[2];
}

void pilot_begin(M m, Row& r, int p, const int* a) {
  int mv = a[H_MOVE];
  r.jump = mv == MV_JUMP;
  if (mv == MV_STOP) r.has_tgt = 0;
  if (mv == MV_GOTO) {
    i64 c[3];
    feet_cell(m.pos(p), c);
    int s = sgn(p);
    r.tgt[0] = c[0] + s * (TDX0 + a[H_DX]);
    r.tgt[1] = c[1] + (TDY0 + a[H_DY]);
    r.tgt[2] = c[2] + s * (TDZ0 + a[H_DZ]);
    r.has_tgt = 1;
  }
  r.yaw_left = YAW_DEG[a[H_YAW]] * (float)(PI / 180.0);
  r.pitch_left = PITCH_DEG[a[H_PITCH]] * (float)(PI / 180.0);
  r.act = a[H_ACT];
  r.build = a[H_BUILD];
  r.built = 0;
  if (r.act == A_BUILD) build_target(m, p, r.build, r.build_cell, r.build_pt);
  nav_plan(m, r, p);
  const float* pos = m.pos(p);
  for (int i = 0; i < 3; i++) r.waypoint[i] = pos[i];
}

static bool ground_ahead(const Row& r, const float* pos, const float v[3]) {
  float n = std::sqrt(v[0] * v[0] + v[2] * v[2]);
  if (n < 1e-6f) return true;
  float ahead[3] = {pos[0] + v[0] / n * GUARD_AHEAD, pos[1], pos[2] + v[2] / n * GUARD_AHEAD};
  i64 bc[3];
  feet_cell(ahead, bc);
  int idx[3];
  if (!nav_index(r, bc, idx)) return false;
  int by = idx[1] - 1 < 0 ? 0 : idx[1] - 1;
  return (r.g[wi(idx[0], idx[1], idx[2])] & G_ANY) || (r.g[wi(idx[0], by, idx[2])] & G_ANY);
}

static i64 move_keys(M m, Row& r, int p, int k) {
  const float* pos = m.pos(p);
  int node[3];
  bool on = nav_node_of(r, pos, node);
  int u = wi(node[0], node[1], node[2]);
  int left = on ? r.to_goal[u] : FAR;
  bool beyond = false;  // walking off the graph toward the target (a jump)
  if (on && left < FAR) {
    float tgt[3];
    if (left > 0) {
      int nb[32], best = NW;
      int n = nav_neighbours(r, u, nb);
      for (int j = 0; j < n; j++)
        if (r.to_goal[nb[j]] == left - 1 && nb[j] < best) best = nb[j];
      nav_centre(r, best < NW ? best : r.goal, tgt);
    } else if (!r.goal_is_tgt && r.jump) {
      tgt[0] = (float)r.tgt[0];
      tgt[1] = (float)r.tgt[1];
      tgt[2] = (float)r.tgt[2];
      beyond = true;
    } else {
      nav_centre(r, r.goal, tgt);
    }
    for (int i = 0; i < 3; i++) r.waypoint[i] = tgt[i];
  }
  float v[3] = {r.waypoint[0] - pos[0], 0.0f, r.waypoint[2] - pos[2]};
  bool here = on && left == 0 && !beyond && std::sqrt(v[0] * v[0] + v[2] * v[2]) < ARRIVE;
  if (!r.has_tgt || here || r.goal < 0) v[0] = v[2] = 0.0f;
  if (!r.jump && !ground_ahead(r, pos, v)) v[0] = v[2] = 0.0f;
  i64 bits = keys_for(v, m.yaw(p));
  if (r.jump && k < JUMP_TICKS) bits |= JUMP;
  return bits;
}

void pilot_tick(M m, Row& r, int p, int k, i64* bits_out, double* dyaw, double* dpitch) {
  i64 bits = move_keys(m, r, p, k);
  float ty = 0, tp = 0;
  if (r.act == A_BUILD && !r.built) {
    float eye[3], wy, wp, dist;
    eye_of(m, p, eye);
    look_at(eye, r.build_pt, &wy, &wp, &dist);
    float ey = wrapf(wy - m.yaw(p)), ep = wp - m.pitch(p);
    ty = ey < -TURN_RATE ? -TURN_RATE : (ey > TURN_RATE ? TURN_RATE : ey);
    tp = ep < -TURN_RATE ? -TURN_RATE : (ep > TURN_RATE ? TURN_RATE : ep);
    bool aimed = std::fabs(ey) < AIM_TOL && std::fabs(ep) < AIM_TOL;
    if (aimed && m.grounded(p) >= GROUND_TIME_TO_BUILD && dist < (float)(BUILD_REACH - 0.05)) {
      bits |= r.build / 3 == 1 ? RAMP_KEY : FLOOR_KEY;
      r.built = 1;
    }
  } else {
    ty = r.yaw_left < -TURN_RATE ? -TURN_RATE : (r.yaw_left > TURN_RATE ? TURN_RATE : r.yaw_left);
    tp = r.pitch_left < -TURN_RATE ? -TURN_RATE : (r.pitch_left > TURN_RATE ? TURN_RATE : r.pitch_left);
    r.yaw_left -= ty;
    r.pitch_left -= tp;
  }
  if (k == 0) {
    switch (r.act) {
      case A_LIGHT: bits |= EQUIP_BAT | ATTACK; break;
      case A_HEAVY: bits |= EQUIP_BAT | HEAVY; break;
      case A_BAT: bits |= BIT_THROW; break;
      case A_SMOKE: bits |= EQUIP_SMOKE | ATTACK; break;
      case A_DROP: bits |= EQUIP_SMOKE | HEAVY; break;
      case A_IMPULSE: bits |= EQUIP_IMPULSE | ATTACK; break;
      case A_RELEASE: bits |= RELEASE | BIT_THROW_RELEASE; break;
      default: break;
    }
  }
  *bits_out = bits;
  *dyaw = (double)ty;
  *dpitch = (double)tp;
}

}  // namespace fb
}  // namespace irr
