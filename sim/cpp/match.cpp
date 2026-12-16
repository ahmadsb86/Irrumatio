// The tick, in the game's order under ReplayDriver (sim/match.py):
//   A. inputs, player 1 then 2 (match_actions.inputs);
//   B. physics, player 1 then 2: score check, stun wearing off, movement,
//      ground time, fall report, then that player's grenades in flight;
//   D. (run_timers) the idle frame: swing cooldown, respawn countdown and
//      grace, throw charges, cloud ages.
#include "irr.h"

namespace irr {

void spawn_pos(int p, float out[3]) {
  out[0] = p == 0 ? 0.0f : (float)(LINE_LENGTH - 1);
  out[1] = (float)(LINE_Y + SPAWN_HEIGHT);
  out[2] = 0.0f;
}

void match_reset(M m) {
  world_reset(m);
  for (int p = 0; p < 2; p++) {
    float sp[3];
    spawn_pos(p, sp);
    for (int i = 0; i < 3; i++) {
      m.pos(p)[i] = sp[i];
      m.vel(p)[i] = 0.0f;
      m.sync_pos(p)[i] = sp[i];
      m.sync_vel(p)[i] = 0.0f;
    }
    reset_yaw(m, p, (float)SPAWN_YAW[p]);
    m.pitch(p) = 0.0f;
    m.respawn_left(p) = m.kb_timer(p) = m.grounded(p) = m.fall_timer(p) = 0.0;
    m.on_floor(p) = m.knocked_back(p) = m.pending(p) = m.stun_heavy(p) = 0;
    m.points(p) = m.hits(p) = m.slams(p) = m.deaths(p) = m.falls(p) = 0;
    m.item(p) = m.charge_item(p) = 0;
    m.stun_left(p) = 0.0;
    m.charge_time(p) = -1.0;
    m.smoke_left(p) = SMOKE_PER_LIFE;
    m.impulse_left(p) = IMPULSE_PER_LIFE;
    for (int g = 0; g < 2; g++) m.gren_fly(p, g) = m.gren_fresh(p, g) = 0;
    m.fov(p) = (float)CAMERA_START_FOV;
    m.health(p) = (float)MAX_HEALTH;
    m.last_build(p) = FLOOR;
    m.can_attack(p) = 1;
    m.cooldown(p) = m.respawn_timer(p) = m.grace_timer(p) = INF;
    m.bhop_count(p) = 0;
    m.time_on_ground(p) = 0.0;
    m.prev_h_speed(p) = 0.0;
    bat_reset(m, p);
  }
  for (int k = 0; k < CLOUDS; k++) m.cloud_on(k) = 0;
  memory_reset(m);
}

void server_respawn(M m, int p, bool restart) {
  if (!restart && m.pending(p)) return;
  m.pending(p) = 1;
  m.health(p) = (float)MAX_HEALTH;
  refill(m, p);
  bat_regain(m, p);
  m.stun_left(p) = 0.0;
  cancel_charge(m, p);
  m.respawn_left(p) = RESPAWN_DELAY;
  m.respawn_timer(p) = RESPAWN_DELAY;
  m.grace_timer(p) = INF;
}

void stun(M m, int p, bool heavy) {
  m.stun_left(p) = STUN_TIME;
  m.stun_heavy(p) = heavy ? 1 : 0;
  if (heavy) cancel_charge(m, p);
}

void take_damage(M m, int p, double amount) {
  double h = (double)m.health(p) - amount;
  m.health(p) = (float)(h < 0.0 ? 0.0 : h);
  if (m.health(p) <= 0.0f) {
    m.deaths(p) += 1;
    server_respawn(m, p, false);
  }
}

// ReplayDriver.apply_action through PlayerInput.handle: item keys, the attack
// release, one press (floor / ramp / light / heavy), then looking.
static void inputs(M m, int p, i64 bits, double dyaw, double dpitch, double ray_max) {
  if (m.respawn_left(p) > 0.0) return;  // PlayerInput.handle ignores input while frozen
  const i64 equip_bits[4] = {EQUIP_BAT, EQUIP_BUILD, EQUIP_SMOKE, EQUIP_IMPULSE};
  for (int k = 0; k < 4; k++) {
    if (!(bits & equip_bits[k])) continue;
    m.item(p) = k;
    cancel_check(m, p);
  }
  if (bits & RELEASE) {
    cancel_check(m, p);
    release_throw(m, p);
  }
  bat_keys(m, p, bits);  // F press, then F release (ReplayDriver's order)
  bool floor_key = (bits & FLOOR_KEY) != 0;
  bool ramp_key = (bits & RAMP_KEY) != 0 && !floor_key;
  bool attack = (bits & ATTACK) != 0 && !floor_key && !ramp_key;
  bool heavy = (bits & HEAVY) != 0 && !floor_key && !ramp_key && !attack;
  if (floor_key || ramp_key || attack || heavy) cancel_check(m, p);
  i64 item = m.item(p);
  bool build = floor_key || ramp_key || (attack && item == BUILD);
  int kind = floor_key ? FLOOR : (ramp_key ? RAMP : (int)m.last_build(p));
  if (build) m.item(p) = BUILD;
  build = build && !(m.stun_left(p) > 0);  // _build_now: nothing while stunned
  if (build) m.last_build(p) = kind;
  bool grenade = item == SMOKE || item == IMPULSE;
  if (attack && grenade) start_charge(m, p);
  bool ready = m.can_attack(p) && !charging(m, p) && !heavy_stunned(m, p);
  bool light_swing = attack && item == BAT && ready;
  bool heavy_swing = heavy && item == BAT && ready;
  if (heavy && item == SMOKE && can_throw(m, p) && !charging(m, p)) drop_smoke(m, p);
  if (build) do_build(m, p, kind, ray_max);
  if (light_swing || heavy_swing) do_swing(m, p, heavy_swing);
  if (dyaw != 0.0) turn_yaw(m, p, (float)dyaw);  // ReplayDriver: player.rotate_y(yaw_change)
  double pitch = (double)m.pitch(p) + dpitch;  // clampf(rotation.x + change) in double
  m.pitch(p) = (float)(pitch < -PITCH_LIMIT ? -PITCH_LIMIT : (pitch > PITCH_LIMIT ? PITCH_LIMIT : pitch));
}

static void score_check(M m, int p) {
  float cell_x = p == 0 ? (float)(LINE_LENGTH - 1) : 0.0f;
  const float* sp = m.sync_pos(p);
  float ox = sp[0] - cell_x, oy = sp[1] - (float)LINE_Y, oz = sp[2];
  bool stands = fabsf(ox) <= 0.5f && fabsf(oz) <= 0.5f && oy >= (float)STAND_MIN && oy <= (float)STAND_MAX &&
                fabsf(m.sync_vel(p)[1]) <= (float)MAX_VERTICAL_SPEED;
  if (!stands || m.pending(p)) return;
  m.points(p) += 1;
  server_respawn(m, 0, true);  // everyone comes back together
  server_respawn(m, 1, true);
}

static void physics(M m, int p, i64 bits) {
  physics_step(m, p, bits);
  for (int i = 0; i < 3; i++) {
    m.sync_pos(p)[i] = m.pos(p)[i];
    m.sync_vel(p)[i] = m.vel(p)[i];
  }
  m.grounded(p) = m.on_floor(p) ? m.grounded(p) + DT : 0.0;
  m.fall_timer(p) -= DT;
  bool report = (double)m.pos(p)[1] < RESPAWN_Y && m.fall_timer(p) <= 0.0;
  if (report) {
    bool low = (double)m.sync_pos(p)[1] < RESPAWN_Y + FALL_SLACK;
    if (low) {
      if (!m.pending(p)) m.falls(p) += 1;
      server_respawn(m, p, false);
    }
    m.fall_timer(p) = FALL_REPORT_INTERVAL;
  }
}

void match_step(M m, const i64 bits[2], const double dyaw[2], const double dpitch[2]) {
  double ray_max[2] = {BUILD_REACH, BUILD_REACH};
  const i64 build_bits = FLOOR_KEY | RAMP_KEY | ATTACK;
  // The build ray is read at the start of the tick; only a press can use it.
  for (int p = 0; p < 2; p++)
    if (bits[p] & build_bits) ray_max[p] = build_ray_length(m, p);
  for (int p = 0; p < 2; p++) inputs(m, p, bits[p], dyaw[p], dpitch[p], ray_max[p]);
  for (int p = 0; p < 2; p++) {
    score_check(m, p);
    double s = m.stun_left(p) - DT;
    m.stun_left(p) = s < 0.0 ? 0.0 : s;
    physics(m, p, bits[p]);
    if (m.gren_fly(p, 0) || m.gren_fly(p, 1)) fly(m, p);
    bat_fly(m, p);
  }
}

void run_timers(M m) {
  for (int p = 0; p < 2; p++) {
    m.cooldown(p) -= DT;
    if (m.cooldown(p) <= 0) {
      m.can_attack(p) = 1;
      m.cooldown(p) = INF;
    }
    m.grace_timer(p) -= DT;
    if (m.grace_timer(p) <= 0) {
      m.pending(p) = 0;
      m.grace_timer(p) = INF;
    }
  }
  bool done[2];
  for (int p = 0; p < 2; p++) {
    m.respawn_timer(p) -= DT;
    done[p] = m.respawn_timer(p) <= 0;
    if (!done[p]) continue;
    m.respawn_timer(p) = INF;
    float sp[3];
    spawn_pos(p, sp);
    for (int i = 0; i < 3; i++) {
      m.pos(p)[i] = sp[i];
      m.vel(p)[i] = 0.0f;
    }
    set_yaw(m, p, (float)SPAWN_YAW[p]);  // PlayerMovement.respawn: rotation.y = yaw
    m.respawn_left(p) = 0.0;
    m.kb_timer(p) = 0.0;
    m.knocked_back(p) = 0;
    m.on_floor(p) = 0;  // PlayerMovement.respawn
    refill(m, p);
    bat_regain(m, p);
    cancel_charge(m, p);
  }
  items_idle(m);
  bat_idle(m);
  for (int p = 0; p < 2; p++)
    if (done[p]) m.grace_timer(p) = RESPAWN_SYNC_GRACE;  // starts now, ticked next frame
}

}  // namespace irr
