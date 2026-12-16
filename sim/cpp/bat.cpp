// Throwing the bat (key F): hold to charge, release to throw. Ports
// player/player_input.gd (the F key), player.gd (_throw_bat, request_throw,
// spawn_thrown_bat, the thrown bat's hits), player/bat_throw.gd (launch and
// server checks) and player/thrown_bat.gd (the flight). The charge shares
// charge_time / charge_item with the grenades (PlayerInput has one charge).
// Until the thrower respawns the bat slot is fists (has_bat): weaker swings
// and no throw. A thrown bat first flies the tick after the throw (it joins
// the scene tree while that tick's physics runs), like the grenades.
#include "irr.h"

namespace irr {

void bat_reset(M m, int p) {
  m.has_bat(p) = 1;
  m.bat_fly(p) = 0;
  m.bat_fresh(p) = 0;
  m.bat_age(p) = 0.0;
}

void bat_regain(M m, int p) { m.has_bat(p) = 1; }

void bat_idle(M m) {
  m.bat_fresh(0) = 0;
  m.bat_fresh(1) = 0;
}

// BatThrow.server_direction_ok: roughly the way the thrower faces (straight up
// or down has no facing and is allowed).
static bool direction_ok(const float d[3], float yaw) {
  float len = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
  if (!std::isfinite(len) || len < 0.01f) return false;
  float flat = sqrtf(d[0] * d[0] + d[2] * d[2]);
  if (flat < 0.01f) return true;
  float fx = -sinf(yaw), fz = -cosf(yaw);  // Vector3.FORWARD.rotated(UP, yaw)
  // Vector3.angle_to: atan2(|a x b|, a . b).
  float cx = 0.0f * 0.0f - fz * 0.0f, cy = fz * d[0] - fx * d[2], cz = fx * 0.0f - 0.0f * d[0];
  float cross = sqrtf(cx * cx + cy * cy + cz * cz);
  float dot = fx * d[0] + fz * d[2];
  return atan2f(cross, dot) <= (float)SERVER_MAX_HIT_ANGLE;
}

// _release_throw for the bat, then the server's request_throw and
// spawn_thrown_bat (a new throw replaces a bat still flying).
static void release(M m, int p) {
  if (!charging(m, p)) return;
  double pw = m.charge_time(p) / MAX_CHARGE_TIME;
  double power = pw < 0.0 ? 0.0 : (pw > 1.0 ? 1.0 : pw);
  cancel_charge(m, p);
  if (!m.has_bat(p) || heavy_stunned(m, p)) return;
  double eye[3], look[3];
  cam_pos(m, p, eye);
  cam_look(m, p, look);
  float d[3] = {(float)look[0], (float)look[1], (float)look[2]};
  if (!direction_ok(d, m.yaw(p))) return;
  // The client's launch point is 0.3 m from the camera, inside ORIGIN_SLACK: kept.
  float* bp = m.bat_pos(p);
  for (int i = 0; i < 3; i++) bp[i] = (float)eye[i] + d[i] * (float)FORWARD_OFFSET;
  // BatThrow.launch_velocity: direction.normalized() * lerpf(MIN, MAX, charge).
  float speed = (float)(BAT_MIN_SPEED + (BAT_MAX_SPEED - BAT_MIN_SPEED) * power);
  float l = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
  float* bv = m.bat_vel(p);
  for (int i = 0; i < 3; i++) bv[i] = d[i] / l * speed;
  m.has_bat(p) = 0;
  m.bat_fly(p) = 1;
  m.bat_fresh(p) = 1;
  m.bat_age(p) = 0.0;
}

// PlayerInput.handle for the F key: each event first drops a charge that can't
// go on, then a press takes the bat out and charges, a release throws.
void bat_keys(M m, int p, i64 bits) {
  if (bits & BIT_THROW) {
    cancel_check(m, p);
    if (m.has_bat(p) && !charging(m, p)) {
      m.item(p) = BAT;
      start_charge(m, p);  // charge_item = BAT
    }
  }
  if (bits & BIT_THROW_RELEASE) {
    cancel_check(m, p);
    if (m.charge_item(p) == BAT) release(m, p);
  }
}

// Geometry3D.get_closest_points_between_segments (Eberly), float32.
void closest_points_between_segments(const float p0[3], const float p1[3], const float q0[3], const float q1[3],
                                     float ps[3], float qt[3]) {
  float P[3], Q[3], R[3];
  for (int i = 0; i < 3; i++) {
    P[i] = p1[i] - p0[i];
    Q[i] = q1[i] - q0[i];
    R[i] = p0[i] - q0[i];
  }
  auto dot = [](const float* a, const float* b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; };
  float a = dot(P, P), b = dot(P, Q), c = dot(Q, Q), d = dot(P, R), e = dot(Q, R);
  float s = 0.0f, t = 0.0f, det = a * c - b * b;
  if (det > 0.00001f) {
    float bte = b * e, ctd = c * d;
    if (bte <= ctd) {
      if (e <= 0.0f) {
        s = -d >= a ? 1.0f : (-d > 0.0f ? -d / a : 0.0f);
      } else if (e < c) {
        t = e / c;
      } else {
        s = b - d >= a ? 1.0f : (b - d > 0.0f ? (b - d) / a : 0.0f);
        t = 1.0f;
      }
    } else {
      s = bte - ctd;
      if (s >= det) {
        if (b + e <= 0.0f) {
          s = -d <= 0.0f ? 0.0f : (-d < a ? -d / a : 1.0f);
          t = 0.0f;
        } else if (b + e < c) {
          s = 1.0f;
          t = (b + e) / c;
        } else {
          s = b - d <= 0.0f ? 0.0f : (b - d < a ? (b - d) / a : 1.0f);
          t = 1.0f;
        }
      } else {
        float ate = a * e, btd = b * d;
        if (ate <= btd) {
          s = -d <= 0.0f ? 0.0f : (-d >= a ? 1.0f : -d / a);
          t = 0.0f;
        } else {
          t = ate - btd;
          if (t >= det) {
            s = b - d <= 0.0f ? 0.0f : (b - d >= a ? 1.0f : (b - d) / a);
            t = 1.0f;
          } else {
            s /= det;
            t /= det;
          }
        }
      }
    }
  } else if (e <= 0.0f) {
    s = -d <= 0.0f ? 0.0f : (-d >= a ? 1.0f : -d / a);
  } else if (e >= c) {
    s = b - d <= 0.0f ? 0.0f : (b - d >= a ? 1.0f : (b - d) / a);
    t = 1.0f;
  } else {
    t = e / c;
  }
  for (int i = 0; i < 3; i++) {
    ps[i] = (1.0f - s) * p0[i] + s * p1[i];
    qt[i] = (1.0f - t) * q0[i] + t * q1[i];
  }
}

// ThrownBat.first_player_hit for the one opponent: the segment passes within
// HIT_RADIUS of its body axis.
static bool reaches(M m, int q, const float from[3], const float to[3]) {
  const float* tp = m.pos(q);
  float bottom[3] = {tp[0], tp[1] + (float)BAT_BODY_BOTTOM, tp[2]};
  float top[3] = {tp[0], tp[1] + (float)BAT_BODY_TOP, tp[2]};
  float a[3], b[3];
  closest_points_between_segments(from, to, bottom, top, a, b);
  float dx = a[0] - b[0], dy = a[1] - b[1], dz = a[2] - b[2];
  return !(sqrtf(dx * dx + dy * dy + dz * dz) > (float)BAT_HIT_RADIUS);
}

// BatThrow.knockback_for: the way the bat flew, lifted like a swing.
static void bat_knockback(const float v[3], float out[3]) {
  float a[3] = {v[0], 0.0f, v[2]};
  float l = sqrtf(a[0] * a[0] + a[2] * a[2]);
  if (l < 0.01f) {
    a[0] = 0.0f;
    a[2] = -1.0f;
    l = 1.0f;
  }
  float w[3] = {a[0] / l, a[1] / l + (float)KNOCKBACK_LIFT, a[2] / l};
  float wl = sqrtf(w[0] * w[0] + w[1] * w[1] + w[2] * w[2]);
  for (int i = 0; i < 3; i++) out[i] = w[i] / wl * (float)KNOCKBACK_STRENGTH;
}

// ThrownBat._physics_process (the server's copy) and what player.gd does with
// its signals: a player hit is a light hit (HIT_DAMAGE), a piece hit a light
// hit on that piece (never a spawn floor), anything else just lands.
void bat_fly(M m, int p) {
  if (!m.bat_fly(p) || m.bat_fresh(p)) return;
  m.bat_age(p) += DT;
  float* bp = m.bat_pos(p);
  float* bv = m.bat_vel(p);
  bv[1] = f32((double)bv[1] - BAT_GRAVITY * DT);
  float step[3] = {bv[0] * (float)DT, bv[1] * (float)DT, bv[2] * (float)DT};
  float from[3] = {bp[0], bp[1], bp[2]};
  double o[3] = {from[0], from[1], from[2]}, d[3] = {step[0], step[1], step[2]}, t;
  int s = ray_first_piece(m, o, d, 1.0, false, &t);
  float k = s >= 0 ? (float)t : 1.0f;
  float end[3] = {from[0] + step[0] * k, from[1] + step[1] * k, from[2] + step[2] * k};
  int q = 1 - p;
  if (reaches(m, q, from, end)) {
    m.bat_fly(p) = 0;
    float kb[3];
    bat_knockback(bv, kb);
    apply_hit(m, p, q, kb, HIT_DAMAGE, false);
    return;
  }
  bp[0] = end[0];
  bp[1] = end[1];
  bp[2] = end[2];
  if (s < 0 && !((double)end[1] < RESPAWN_Y) && !(m.bat_age(p) > BAT_MAX_FLIGHT_TIME)) return;
  m.bat_fly(p) = 0;
  if (s < 0) return;
  const i64* c = m.cell(s);
  i64 x = c[0], y = c[1], z = c[2];
  bool spawn = y == LINE_Y && z == 0 && (x == 0 || x == LINE_LENGTH - 1);
  if (!spawn) world_hit(m, x, y, z, false, p + 1);
}

}  // namespace irr
