// PlayerMovement.physics_step (player/player_movement.gd): walking, the
// bunny-hop chain (Batch::bhop; replays turn it off), jump, gravity, the
// knockback control window, grid movement and the speed FOV. Slide and drift
// are off in the game (SLIDE_ENABLED / DRIFT_ENABLED false).
#include "irr.h"

namespace irr {

static inline double lerpd(double a, double b, double w) { return a + (b - a) * w; }

static inline float vec2_len(float x, float z) { return sqrtf(x * x + z * z); }

static inline void normalize3(float& x, float& y, float& z) {
  float l = x * x + y * y + z * z;
  if (l == 0.0f) {
    x = y = z = 0.0f;
    return;
  }
  l = sqrtf(l);
  x /= l;
  y /= l;
  z /= l;
}

// rotation.y read back: Basis.get_euler_normalized (YXZ) of the orthonormalized basis.
static float read_yaw(const float* b) {
  float x0 = b[0], x1 = 0.0f, x2 = b[2];
  normalize3(x0, x1, x2);
  float d = x0 * b[1] + x1 * 0.0f + x2 * b[3];
  float z0 = b[1] - x0 * d, z1 = 0.0f - x1 * d, z2 = b[3] - x2 * d;
  normalize3(z0, z1, z2);
  return atan2f(z0, z2);
}

// Node3D.set_rotation: the scale is read from the basis first when it changed
// since (get_scale), then basis = from_euler(rotation) * diag(scale).
void set_yaw(M m, int p, float yaw) {
  float* b = m.basis(p);
  if (b[6] != 0.0f) {
    b[4] = sqrtf(b[0] * b[0] + 0.0f * 0.0f + b[2] * b[2]);
    b[5] = sqrtf(b[1] * b[1] + 0.0f * 0.0f + b[3] * b[3]);
    b[6] = 0.0f;
  }
  float c = cosf(yaw), s = sinf(yaw);
  b[0] = b[4] * c;
  b[1] = b[5] * s;
  b[2] = b[4] * -s;
  b[3] = b[5] * c;
  m.yaw(p) = yaw;
  m.basis_yaw(p) = yaw;
}

void reset_yaw(M m, int p, float yaw) {
  float* b = m.basis(p);
  b[4] = b[5] = 1.0f;
  b[6] = 0.0f;
  set_yaw(m, p, yaw);
}

void turn_yaw(M m, int p, float angle) {
  sync_basis(m, p);
  float c = cosf(angle), s = sinf(angle);
  float* b = m.basis(p);
  float b00 = b[0] * c + b[2] * s;
  float b02 = b[1] * c + b[3] * s;
  float b20 = b[0] * -s + b[2] * c;
  float b22 = b[1] * -s + b[3] * c;
  b[0] = b00;
  b[1] = b02;
  b[2] = b20;
  b[3] = b22;
  b[6] = 1.0f;
  m.yaw(p) = read_yaw(b);
  m.basis_yaw(p) = m.yaw(p);
}

void sync_basis(M m, int p) {
  const float* b = m.basis(p);
  if (b[4] == 0.0f)
    reset_yaw(m, p, m.yaw(p));  // never set (fresh arrays)
  else if (m.yaw(p) != m.basis_yaw(p))
    set_yaw(m, p, m.yaw(p));  // changed from Python: like `rotation.y = yaw`
}

void start_knockback(M m, int p) {
  m.kb_timer(p) = KNOCKBACK_TIME;
  m.knocked_back(p) = 1;
}

void physics_step(M m, int p, i64 bits) {
  const double delta = DT;
  float* vel = m.vel(p);
  if (m.respawn_left(p) > 0.0) {
    m.respawn_left(p) -= delta;
    vel[0] = vel[1] = vel[2] = 0.0f;
    return;
  }
  sync_basis(m, p);
  const float* bs = m.basis(p);
  // basis.z = (b02, 0, b22), basis.x = (b00, 0, b20)
  float zx = bs[1], zz = bs[3], xx = bs[0], xz = bs[2];
  float dx = 0.0f, dz = 0.0f;
  bool w = (bits & FORWARD) != 0, sk = (bits & BACK) != 0, a = (bits & LEFT) != 0, d = (bits & RIGHT) != 0;
  if (w) {
    dx -= zx;
    dz -= zz;
  } else if (sk) {
    dx += zx;
    dz += zz;
  }
  if (a) {
    dx -= xx;
    dz -= xz;
  } else if (d) {
    dx += xx;
    dz += xz;
  }
  float mdx = 0.0f, mdz = 0.0f;
  float lsq = dx * dx + 0.0f * 0.0f + dz * dz;
  if (lsq != 0.0f) {
    float l = sqrtf(lsq);
    mdx = dx / l;
    mdz = dz / l;
  }
  bool on_floor = m.on_floor(p) != 0;
  bool holding = w || sk || a || d;
  bool jump = (bits & JUMP) != 0;
  float h_speed = vec2_len(vel[0], vel[2]);
  i64& hops = m.bhop_count(p);
  if (!holding || (on_floor && !jump) || (hops > 0 && (double)h_speed < m.prev_h_speed(p) - 0.001)) hops = 0;
  if (on_floor)
    m.time_on_ground(p) += delta;
  else
    m.time_on_ground(p) = 0.0;
  double current_speed = SPEED + (double)hops * BHOP_BOOST_PER_HOP;
  double tx = (double)mdx * current_speed, tz = (double)mdz * current_speed;
  double weight = on_floor ? GROUND_WEIGHT * delta : AIR_WEIGHT * delta;
  if (m.kb_timer(p) > 0.0) {
    m.kb_timer(p) -= delta;
    weight *= KNOCKBACK_CONTROL;
  }
  vel[0] = f32(lerpd(vel[0], tx, weight));
  vel[2] = f32(lerpd(vel[2], tz, weight));
  if (jump && on_floor) {
    if (m.b->bhop && holding && m.time_on_ground(p) <= BHOP_GROUND_WINDOW)
      hops = hops + 1 < BHOP_MAX_HOPS ? hops + 1 : BHOP_MAX_HOPS;
    else
      hops = 0;
    vel[1] = (float)JUMP_VELOCITY;
    m.time_on_ground(p) = 0.0;
  }
  if (!on_floor) vel[1] = f32((double)vel[1] - GRAVITY * delta);
  m.prev_h_speed(p) = vec2_len(vel[0], vel[2]);
  GridResult r;
  grid_step(m, p, delta, &r);
  // (The slam report is retired: the server scores slams at the hit.)
  if (m.knocked_back(p) && m.kb_timer(p) <= 0.0 && m.on_floor(p)) m.knocked_back(p) = 0;
  if (!m.knocked_back(p)) {
    double t = ((double)h_speed - SPEED) / (SLIDE_SPEED - SPEED);
    t = t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t);
    double target = lerpd(FOV_NORMAL, FOV_MAX, t);
    m.fov(p) = f32(lerpd(m.fov(p), target, FOV_LERP_SPEED * delta));
  }
}

}  // namespace irr
