// PlayerMovement.physics_step (player/player_movement.gd): walking, the bunny-hop
// chain and jump assist (Batch::bhop), the bought slide (slide_move.gd), an
// impulse's kept speed (air_momentum.gd), wall running (walls.cpp), jump,
// gravity, grid movement and the speed FOV (speed_fov.gd). Drift is off in the game.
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

// Node3D.set_rotation: the scale is read from the basis first (get_scale; the body
// was always moved since the last time), then basis = from_euler(rotation) * diag(scale).
void set_yaw(M m, int p, float yaw) {
  float* b = m.basis(p);
  b[4] = sqrtf(b[0] * b[0] + 0.0f * 0.0f + b[2] * b[2]);
  b[5] = sqrtf(b[1] * b[1] + 0.0f * 0.0f + b[3] * b[3]);
  b[6] = 0.0f;  // rotation.y reads back as given until the body moves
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
  b[0] = b[3] = 1.0f;
  b[1] = b[2] = 0.0f;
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

namespace {
const double SLIDE_SPEED = 10.0, SLIDE_TIME = 2.5 / SLIDE_SPEED, SLIDE_COOLDOWN = 2.0, SLIDE_BUFFER = 0.15;
const double FLIGHT_MAX = 4.3, FLIGHT_MIN = 3.8, STRAIGHT_UP = 0.5, TURN_RATE = 7.0;
const double PUSH_CONTROL = 0.1;

// SlideMove.tick: true on the tick a slide starts.
bool slide_tick(M m, int p, bool down, bool on_floor, const float dir[3]) {
  if (m.slide_on(p)) {
    m.slide_time(p) -= DT;
    if (m.slide_time(p) <= 0.0 || !on_floor) m.slide_on(p) = 0;
  } else {
    m.slide_cd(p) = fmax(m.slide_cd(p) - DT, 0.0);
  }
  m.slide_press(p) = down && !m.slide_down(p) ? SLIDE_BUFFER : fmax(m.slide_press(p) - DT, 0.0);
  m.slide_down(p) = down;
  if (m.slide_left(p) <= 0 || !on_floor || m.slide_press(p) <= 0.0 || m.slide_on(p) || m.slide_cd(p) > 0.0 ||
      (dir[0] == 0.0f && dir[2] == 0.0f))
    return false;
  m.slide_on(p) = 1;
  m.slide_left(p) -= 1;
  m.slide_press(p) = 0.0;
  m.slide_time(p) = SLIDE_TIME;
  m.slide_cd(p) = SLIDE_COOLDOWN;
  for (int k = 0; k < 3; k++) m.slide_dir(p)[k] = dir[k];
  return true;
}

// AirMomentum.steer: the keys turn the flight, at the same speed.
void steer(float vel[3], const float wish[3], double delta) {
  float vx = vel[0], vz = vel[2], wx = wish[0], wz = wish[2];
  if ((wx == 0.0f && wz == 0.0f) || (vx == 0.0f && vz == 0.0f)) return;
  double most = TURN_RATE * delta;
  double turn = atan2f(vx * wz - vz * wx, vx * wx + vz * wz);
  float a = f32(fmin(fmax(turn, -most), most));
  float s = sinf(a), c = cosf(a);
  vel[0] = vx * c - vz * s;
  vel[2] = vx * s + vz * c;
}
}  // namespace

void start_knockback(M m, int p) {
  m.kb_timer(p) = KNOCKBACK_TIME;
  m.knocked_back(p) = 1;
  m.hit_before(p) = m.hit_off(p);  // WalkOff.pushed
  m.hit_off(p) = 1;
  m.slide_on(p) = 0;
  m.bat_push(p) = 1;
  m.flight_broken(p) = m.mom_on(p);
  m.mom_on(p) = 0;
}

void keep_momentum(M m, int p, bool underfoot) {
  m.bat_push(p) = 0;
  m.flight_broken(p) = 0;
  float* vel = m.vel(p);
  const float* held = m.held_dir(p);
  float x = vel[0], z = vel[2];
  if (underfoot && (held[0] != 0.0f || held[2] != 0.0f)) {
    x = held[0] * f32(FLIGHT_MAX);
    z = held[2] * f32(FLIGHT_MAX);
  }
  m.mom_on(p) = 1;
  float speed = vec2_len(x, z);
  if ((double)speed >= STRAIGHT_UP) {
    float to = f32(fmin(fmax((double)speed, FLIGHT_MIN), FLIGHT_MAX));
    x = x / speed * to;
    z = z / speed * to;
  }
  vel[0] = x;
  vel[2] = z;
  m.time_on_ground(p) = 0.0;
}

// player/walk_off.gd: who walks off comes back on the piece it last stood on.
static bool same(const i64* a, const i64* b) { return a[0] == b[0] && a[1] == b[1] && a[2] == b[2]; }

void stood(M m, int p, const i64 cell[3], bool settled) {
  if (settled) m.hit_off(p) = 0;
  if (cell[0] == NO_CELL || same(cell, m.stood_cell(p))) return;
  for (int k = 0; k < 3; k++) m.stood_cell(p)[k] = cell[k];
  m.swung_cell(p)[0] = NO_CELL;
}

static bool way_back(M m, int p, i64 out[3]) {
  const i64* c = m.stood_cell(p);
  if (m.hit_off(p) || c[0] == NO_CELL) return false;
  for (int k = 0; k < 3; k++) out[k] = c[k];
  if (world_find(m, c[0], c[1], c[2]) >= 0) return true;
  if (!same(c, m.swung_cell(p))) return false;
  i64 best = -1;  // _nearest
  for (int s = 0; s < m.b->P; s++) {
    if (m.kind(s) == EMPTY) continue;
    const i64* a = m.cell(s);
    i64 x = a[0] - c[0], y = a[1] - c[1], z = a[2] - c[2], d = x * x + y * y + z * z;
    bool before = a[0] != out[0] ? a[0] < out[0] : (a[2] != out[2] ? a[2] < out[2] : a[1] < out[1]);
    if (best >= 0 && (d > best || (d == best && !before))) continue;
    best = d;
    for (int k = 0; k < 3; k++) out[k] = a[k];
  }
  return best >= 0;
}

static void stand_still_at(M m, int p, const float at[3]) {
  for (int k = 0; k < 3; k++) {
    m.pos(p)[k] = at[k];
    m.vel(p)[k] = 0.0f;
  }
  m.on_floor(p) = 0;
  assist_on_jump(m, p);
  wall_land(m, p);
  m.knocked_back(p) = 0;
  m.kb_timer(p) = 0.0;
  m.mom_on(p) = 0;
}

void movement_respawn(M m, int p, const float at[3], float yaw) {
  m.respawn_left(p) = 0.0;
  sync_basis(m, p);
  set_yaw(m, p, yaw);
  m.slide_on(p) = 0;
  m.slide_cd(p) = 0.0;
  m.hit_off(p) = 0;
  m.swung_cell(p)[0] = NO_CELL;
  for (int k = 0; k < 3; k++) m.stood_cell(p)[k] = llroundf(at[k] - (k == 1 ? (float)SPAWN_HEIGHT : 0.0f));
  stand_still_at(m, p, at);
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
  float* dir = m.held_dir(p);
  dir[0] = dir[1] = dir[2] = 0.0f;
  float lsq = dx * dx + 0.0f * 0.0f + dz * dz;
  if (lsq != 0.0f) {
    float l = sqrtf(lsq);
    dir[0] = dx / l;
    dir[2] = dz / l;
  }
  const bool on_floor = m.on_floor(p) != 0, assisted = m.b->bhop;
  bool holding = dir[0] != 0.0f || dir[2] != 0.0f;
  bool jump = (bits & JUMP) != 0, just_pressed = false;
  float h_speed = vec2_len(vel[0], vel[2]);
  m.time_on_ground(p) = on_floor ? m.time_on_ground(p) + delta : 0.0;
  double chain_time = holding ? m.time_on_ground(p) : INF;
  bool pushed = m.knocked_back(p) || m.mom_on(p);
  bool early = assisted && assist_tick(m, p, jump, chain_time, pushed, &just_pressed);
  i64& hops = m.bhop_count(p);
  if (!holding || (on_floor && !jump && !early) || (hops > 0 && (double)h_speed < m.prev_h_speed(p) - 0.001) ||
      m.flight_broken(p))
    hops = 0;
  m.flight_broken(p) = 0;

  if (slide_tick(m, p, (bits & SLIDE) != 0, on_floor, dir)) {
    m.mom_on(p) = 0;
    vel[0] = f32((double)m.slide_dir(p)[0] * SLIDE_SPEED);
    vel[2] = f32((double)m.slide_dir(p)[2] * SLIDE_SPEED);
  }
  double current_speed = SPEED + (double)hops * BHOP_BOOST_PER_HOP;
  double tx = (double)dir[0] * current_speed, tz = (double)dir[2] * current_speed;
  double weight = AIR_CONTROL * delta;
  if (m.slide_on(p)) {
    tx = (double)m.slide_dir(p)[0] * SLIDE_SPEED;
    tz = (double)m.slide_dir(p)[2] * SLIDE_SPEED;
    weight = 8.0 * delta;
  } else if (on_floor) {
    weight = GROUND_CONTROL * delta;
  }
  if (m.kb_timer(p) > 0.0) {
    m.kb_timer(p) -= delta;
    weight *= KNOCKBACK_CONTROL;
  }
  weight *= m.wall_push(p) > 0.0 ? PUSH_CONTROL : 1.0;

  // _ride_wall
  if (on_floor) wall_land(m, p);
  const float look[3] = {-zx, 0.0f, -zz};
  float ride[3] = {vel[0], vel[1], vel[2]};
  bool sprung = false;
  bool on_wall = wall_tick(m, p, look, dir, w, jump, !on_floor && m.kb_timer(p) <= 0.0, ride, &sprung);
  if (on_wall) {
    m.mom_on(p) = 0;
    m.knocked_back(p) = 0;
    hops = 0;
    if (sprung) assist_on_jump(m, p);
  }

  if (m.mom_on(p) && ((double)h_speed <= current_speed || m.time_on_ground(p) > BHOP_GROUND_WINDOW)) m.mom_on(p) = 0;
  if (on_wall) {
    for (int k = 0; k < 3; k++) vel[k] = ride[k];
  } else if (m.mom_on(p)) {
    steer(vel, dir, delta * (m.kb_timer(p) > 0.0 ? KNOCKBACK_CONTROL : 1.0));
  } else {
    vel[0] = f32(lerpd(vel[0], tx, weight));
    vel[2] = f32(lerpd(vel[2], tz, weight));
  }

  bool late = !on_wall && assisted && assist_late(m, p, just_pressed);
  if (late || ((jump || early) && on_floor)) {
    double ground_time = late ? m.ja_edge_time(p) : m.time_on_ground(p);
    bool quick = assisted && holding && ground_time <= BHOP_GROUND_WINDOW;
    hops = quick ? (hops + 1 < BHOP_MAX_HOPS ? hops + 1 : BHOP_MAX_HOPS) : 0;
    vel[1] = f32(late ? JUMP_VELOCITY - GRAVITY * (m.ja_air(p) - delta) : fmax((double)vel[1], JUMP_VELOCITY));
    assist_on_jump(m, p);
    m.time_on_ground(p) = 0.0;
    m.slide_on(p) = 0;
  }
  if (!on_floor && !on_wall) vel[1] = f32((double)vel[1] - GRAVITY * delta);
  m.prev_h_speed(p) = vec2_len(vel[0], vel[2]);
  i64 under[3];
  grid_step(m, p, delta, under);
  if (bs[6] == 0.0f) {  // moving the body makes Godot read rotation.y from the basis again
    m.basis(p)[6] = 1.0f;
    m.yaw(p) = m.basis_yaw(p) = read_yaw(bs);
  }
  if (m.knocked_back(p) && m.kb_timer(p) <= 0.0 && (m.on_floor(p) || m.mom_on(p))) m.knocked_back(p) = 0;
  i64 back[3];
  if (m.on_floor(p)) {
    stood(m, p, under, m.kb_timer(p) <= 0.0);
  } else if ((double)m.pos(p)[1] < RESPAWN_Y && way_back(m, p, back)) {
    const float at[3] = {(float)back[0], (float)back[1] + f32(RETURN_HEIGHT), (float)back[2]};
    stand_still_at(m, p, at);
    m.walk_offs(p) += 1;
  }

  // SpeedFov
  if (m.knocked_back(p) && m.bat_push(p)) {
    m.fov_rate(p) = 0.0;
  } else {
    double goal = fmin(FOV_NORMAL + fmax((double)h_speed - SPEED, 0.0) * FOV_PER_SPEED, FOV_WIDEST);
    double pull = 2.0 / FOV_SMOOTH_TIME, fade = exp(-pull * delta);
    double off = (double)m.fov(p) - goal, step = (m.fov_rate(p) + pull * off) * delta;
    m.fov_rate(p) = (m.fov_rate(p) - pull * step) * fade;
    m.fov(p) = f32(goal + (off + step) * fade);
  }
}

}  // namespace irr
