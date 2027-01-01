// Smoke and impulse grenades: charging, throwing, flight,
// smoke clouds and the impulse blast. One grenade slot per type and player; a
// grenade thrown this tick first flies next tick.
#include "irr.h"

namespace irr {

bool can_throw(M m, int p) {
  i64 item = m.item(p);
  return (item == BAT && m.has_bat(p)) || (item == SMOKE && m.smoke_left(p) > 0) || (item == IMPULSE && m.impulse_left(p) > 0);
}

bool heavy_stunned(M m, int p) { return m.stun_left(p) > 0 && m.stun_heavy(p); }

bool charging(M m, int p) { return m.charge_time(p) >= 0; }

void cancel_charge(M m, int p) {
  m.charge_time(p) = -1.0;
  m.swing_kept(p) = 0;
}

void cancel_check(M m, int p) {
  if (m.item(p) != m.charge_item(p) || !can_throw(m, p) || heavy_stunned(m, p)) m.charge_time(p) = -1.0;
}

void start_charge(M m, int p) {
  if (charging(m, p) || heavy_stunned(m, p) || !can_throw(m, p)) return;
  m.charge_item(p) = m.item(p);
  m.charge_time(p) = 0.0;
  m.swing_kept(p) = 0;
}

static void landing_cell(const float pos[3], const float vel[3], i64 out[3]) {
  float n = sqrtf(vel[0] * vel[0] + vel[1] * vel[1] + vel[2] * vel[2]);
  float back[3] = {pos[0], pos[1], pos[2]};
  if (n > 0.01f) {
    float nn = n > 1e-12f ? n : 1e-12f;
    for (int i = 0; i < 3; i++) back[i] = pos[i] - vel[i] / nn * (float)LAND_BACKOFF;
  }
  out[0] = (i64)roundf(back[0]);
  out[1] = (i64)floorf(back[1] + (float)FLOOR_EPSILON);
  out[2] = (i64)roundf(back[2]);
}

static void add_cloud(M m, const i64 cell[3]) {
  // A free slot, else the oldest (argmax of age, free slots counting as INF).
  int slot = 0;
  double best = -1.0;
  for (int k = 0; k < CLOUDS; k++) {
    double score = m.cloud_on(k) ? m.cloud_age(k) : INF;
    if (score > best) {
      best = score;
      slot = k;
    }
  }
  i64* b = m.cloud_base(slot);
  b[0] = cell[0];
  b[1] = cell[1];
  b[2] = cell[2];
  m.cloud_age(slot) = 0.0;
  m.cloud_on(slot) = 1;
}

void release_throw(M m, int p) {
  if (m.charge_item(p) == BAT || !charging(m, p)) return;
  double pw = m.charge_time(p) / MAX_CHARGE_TIME;
  double power = pw < 0.0 ? 0.0 : (pw > 1.0 ? 1.0 : pw);
  cancel_charge(m, p);
  bool server = !heavy_stunned(m, p) && !m.pending(p);
  bool smoke = server && m.charge_item(p) == SMOKE && m.smoke_left(p) > 0;
  bool impulse = server && m.charge_item(p) == IMPULSE && m.impulse_left(p) > 0;
  if (!smoke && !impulse) return;
  double eye[3], d[3];
  cam_pos(m, p, eye);
  cam_look(m, p, d);
  // launch_velocity: direction.normalized() * lerpf(MIN, MAX, charge).
  float speed = (float)(GRENADE_MIN_SPEED + (GRENADE_MAX_SPEED - GRENADE_MIN_SPEED) * power);
  float way[3] = {(float)d[0], (float)d[1], (float)d[2]};
  float len = sqrtf(way[0] * way[0] + way[1] * way[1] + way[2] * way[2]);
  if (!direction_ok(way, m.sync_yaw(p))) return;
  int g = smoke ? SMOKE_G : IMPULSE_G;
  if (smoke) set_smoke_left(m, p, m.smoke_left(p) - 1);
  if (impulse) set_impulse_left(m, p, m.impulse_left(p) - 1);
  m.gren_seq(p)[g] = ++m.seq();
  float* gp = m.gren_pos(p, g);
  float* gv = m.gren_vel(p, g);
  for (int i = 0; i < 3; i++) {
    gp[i] = (float)((float)eye[i] + (float)d[i] * (float)FORWARD_OFFSET);
    gv[i] = way[i] / len * speed;
  }
  m.gren_age(p, g) = 0.0;
  m.gren_fly(p, g) = 1;
  m.gren_fresh(p, g) = 1;
}

void drop_smoke(M m, int p) {
  if (m.smoke_left(p) <= 0 || heavy_stunned(m, p) || m.pending(p)) return;
  const float* sp = m.sync_pos(p);
  float at[3] = {sp[0], sp[1] - (float)FEET_BELOW_ORIGIN_ITEMS, sp[2]};
  float zero[3] = {0, 0, 0};
  i64 cell[3];
  landing_cell(at, zero, cell);
  if ((double)cell[1] < RESPAWN_Y) return;
  set_smoke_left(m, p, m.smoke_left(p) - 1);
  add_cloud(m, cell);
}

// _on_impulse_landed: every push first, then who keeps that speed (_on_impulse_blast).
static void blast(M m, int thrower, const float at[3]) {
  for (int q = 0; q < 2; q++) {
    float* pos = m.pos(q);
    float off[3] = {pos[0] - at[0], pos[1] - at[1], pos[2] - at[2]};
    float dist = sqrtf(off[0] * off[0] + off[1] * off[1] + off[2] * off[2]);
    if (m.pending(q) || (q != thrower && m.protect(q) > 0.0) || dist > (float)IMPULSE_RADIUS) continue;
    float away[3] = {off[0], 0.0f, off[2]};
    float n = sqrtf(away[0] * away[0] + away[2] * away[2]);
    if (n < 0.05f) {
      away[0] = away[2] = 0.0f;
    } else {
      away[0] /= n;
      away[2] /= n;
    }
    float v[3] = {away[0], away[1] + (float)IMPULSE_LIFT, away[2]};
    float vn = sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    float* vel = m.vel(q);
    for (int i = 0; i < 3; i++) vel[i] += v[i] / vn * (float)IMPULSE_STRENGTH;
    start_knockback(m, q);
  }
  for (int q = 0; q < 2; q++) {
    const float* pos = m.pos(q);
    float x = pos[0] - at[0], y = pos[1] - at[1], z = pos[2] - at[2];
    bool just_blasted = KNOCKBACK_TIME - m.kb_timer(q) < BLAST_PUSH_WINDOW &&
                        (double)sqrtf(x * x + y * y + z * z) < IMPULSE_RADIUS * 3.0;
    if (just_blasted && q == thrower) m.hit_off(q) = m.hit_before(q);  // WalkOff.pushed_itself
    if (just_blasted) keep_momentum(m, q, q == thrower && (double)sqrtf(x * x + z * z) <= IMPULSE_UNDERFOOT);
  }
}

void fly(M m, int p, int g) {
  if (!m.gren_fly(p, g) || m.gren_fresh(p, g)) return;
  m.gren_age(p, g) += DT;
  float* gv = m.gren_vel(p, g);
  float* gp = m.gren_pos(p, g);
  gv[1] = f32((double)gv[1] - THROW_GRAVITY * DT);
  float step[3] = {gv[0] * (float)DT, gv[1] * (float)DT, gv[2] * (float)DT};
  double o[3] = {gp[0], gp[1], gp[2]}, d[3] = {step[0], step[1], step[2]};
  double t = INF;  // intersect_ray(from, to): a piece around `from` is skipped
  int s = ray_first_piece(m, o, d, 1.0, false, &t);
  bool wall = s != -1;
  float end[3] = {gp[0] + step[0], gp[1] + step[1], gp[2] + step[2]};
  if (wall) {
    const float to[3] = {end[0], end[1], end[2]};
    ray_point(m, s, gp, to, t, end);
  }
  gp[0] = end[0];
  gp[1] = end[1];
  gp[2] = end[2];
  bool landed = wall || (double)end[1] < RESPAWN_Y || m.gren_age(p, g) > MAX_FLIGHT_TIME;
  if (!landed) return;
  m.gren_fly(p, g) = 0;
  if ((double)end[1] < RESPAWN_Y) return;
  if (g == SMOKE_G) {
    i64 cell[3];
    landing_cell(end, gv, cell);
    add_cloud(m, cell);
  } else {
    blast(m, p, end);
  }
}

void items_idle(M m) {
  for (int p = 0; p < 2; p++) {  // PlayerInput.tick
    if (!may_swing_kept(m, p)) m.swing_kept(p) = 0;
    if (m.charge_time(p) >= 0) m.charge_time(p) += DT;
  }
  for (int k = 0; k < CLOUDS; k++) {
    if (m.cloud_on(k)) m.cloud_age(k) += DT;
    if (m.cloud_age(k) >= CLOUD_TIME) m.cloud_on(k) = 0;
  }
  for (int i = 0; i < 4; i++) m.b->gren_fresh[m.e * 4 + i] = 0;
}

}  // namespace irr
