// rl/bots.py: the old-style scripted players (idle, runner, chaser, breaker),
// 5-part actions (spaces.HEADS), and spaces.Decoder's per-tick inputs.
#include "rl.h"

namespace irr {
namespace rl {

enum { B_MOVE, B_JUMP, B_ACTION, B_TURN, B_PITCH };
static const double TURN_DEG[11] = {0.0, 1.0, -1.0, 3.0, -3.0, 8.0, -8.0, 20.0, -20.0, 45.0, -45.0};
static const double PITCH_DEG[7] = {0.0, 2.0, -2.0, 8.0, -8.0, 25.0, -25.0};
static const i64 MOVE_BITS[9] = {0, FORWARD, FORWARD | LEFT, LEFT, BACK | LEFT, BACK, BACK | RIGHT, RIGHT, FORWARD | RIGHT};
static const i64 ACTION_BITS[4] = {0, EQUIP_BAT | ATTACK, FLOOR_KEY, RAMP_KEY};
static const float SWING_REACH_B = 1.4f, SWING_AIM = 0.3f, BREAK_X = 9.0f, BREAK_PITCH = -0.6f, CLOSE = 3.0f;

static inline float rad(double d) { return (float)(d * (PI / 180.0)); }

static i64 nearest_bin(float v, const double* deg, int n) {
  int best = 0;
  float bd = 0;
  for (int i = 0; i < n; i++) {
    float d = std::fabs(v - rad(deg[i]));
    if (i == 0 || d < bd) {
      bd = d;
      best = i;
    }
  }
  return best;
}

static float steer(i64 a[5], float yaw, float want_yaw, float pitch, float want_pitch) {
  float turn = fwrap(want_yaw - yaw);
  a[B_TURN] = nearest_bin(turn, TURN_DEG, 11);
  a[B_PITCH] = nearest_bin(want_pitch - pitch, PITCH_DEG, 7);
  return turn;
}

static float chase(M m, int p, i64 a[5]) {
  int q = 1 - p;
  const float* pp = m.pos(p);
  const float* pq = m.pos(q);
  float d[3] = {pq[0] - pp[0], pq[1] - pp[1], pq[2] - pp[2]};
  float horiz = std::sqrt(d[0] * d[0] + d[2] * d[2]);
  float want_yaw = fatan2(-d[0], -d[2]);
  float want_pitch = fatan2(d[1] - 0.1f, horiz < 1e-3f ? 1e-3f : horiz);
  float turn = steer(a, m.yaw(p), want_yaw, m.pitch(p), want_pitch);
  a[B_MOVE] = horiz > 0.8f ? 1 : 0;
  float dist = fnorm3(d);
  bool swing = dist < SWING_REACH_B && std::fabs(turn) < SWING_AIM && m.can_attack(p) && !m.pending(q);
  a[B_ACTION] = swing ? 1 : 0;
  return dist;
}

void bot_act(M m, int kind, int p, i64 a[5]) {
  for (int i = 0; i < 5; i++) a[i] = 0;
  if (kind == 0) return;
  if (kind == 2) {
    chase(m, p, a);
    return;
  }
  float yaw = m.yaw(p), pitch = m.pitch(p);
  float goal = (float)SPAWN_YAW[p];
  if (kind == 1) {
    steer(a, yaw, goal, pitch, 0.0f);
    a[B_MOVE] = 1;
    return;
  }
  float x = p == 0 ? m.pos(p)[0] : (float)(LINE_LENGTH - 1.0) - m.pos(p)[0];
  bool walking = x < BREAK_X;
  steer(a, yaw, goal, pitch, walking ? 0.0f : BREAK_PITCH);
  a[B_MOVE] = walking ? 1 : 0;
  a[B_ACTION] = (!walking && m.can_attack(p)) ? 1 : 0;
  i64 fight[5] = {0, 0, 0, 0, 0};
  float dist = chase(m, p, fight);
  if (dist < CLOSE)
    for (int i = 0; i < 5; i++) a[i] = fight[i];
}

void decode(const i64 a[5], bool first, i64* bits, float* dyaw, float* dpitch) {
  i64 held = MOVE_BITS[a[B_MOVE]] | (a[B_JUMP] == 1 ? JUMP : 0);
  *bits = first ? (held | ACTION_BITS[a[B_ACTION]]) : held;
  *dyaw = (float)(TURN_DEG[a[B_TURN]] * (PI / 180.0) / REPEAT);
  *dpitch = (float)(PITCH_DEG[a[B_PITCH]] * (PI / 180.0) / REPEAT);
}

}  // namespace rl
}  // namespace irr
