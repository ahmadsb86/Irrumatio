// The tick, in the game's order under ReplayDriver:
//   A. inputs, player 1 then 2 (ReplayDriver.apply_action, PlayerInput.handle);
//   B. physics, player 1 then 2: the match (player 1 only), stun and spawn
//      protection wearing off, movement, building with a held button,
//      the fall report, then that player's build ray and thrown items;
//   C. the match clock, and the physics server taking over where the bodies are;
//   D. (run_timers) the idle frame: throw charges, kept swings, cloud ages, then
//      the timers in the order they were started.
#include "irr.h"

namespace irr {

void spawn_pos(int p, float out[3]) {
  out[0] = p == 0 ? 0.0f : (float)(LINE_LENGTH - 1);
  out[1] = (float)(LINE_Y + SPAWN_HEIGHT);
  out[2] = 0.0f;
}

i64 now_ms(M m) { return m.tick() * 1000 / 165; }

static void place_bodies(M m) {
  for (int p = 0; p < 2; p++) {
    sync_basis(m, p);
    for (int k = 0; k < 3; k++) m.body_pos(p)[k] = m.pos(p)[k];
    for (int k = 0; k < 4; k++) m.body_basis(p)[k] = m.basis(p)[k];
  }
}

static void player_reset(M m, int p) {
  float sp[3];
  spawn_pos(p, sp);
  for (int i = 0; i < 3; i++) {
    m.pos(p)[i] = m.sync_pos(p)[i] = m.grid_pos(p)[i] = sp[i];
    m.vel(p)[i] = m.sync_vel(p)[i] = 0.0f;
    m.slide_dir(p)[i] = m.held_dir(p)[i] = m.wall_normal(p)[i] = m.wall_way(p)[i] = m.ja_edge(p)[i] = 0.0f;
    m.tp_seen_stock(p)[i] = m.tp_seen_owned(p)[i] = 0;
  }
  reset_yaw(m, p, (float)SPAWN_YAW[p]);
  m.pitch(p) = m.sync_yaw(p) = 0.0f;
  m.respawn_left(p) = m.kb_timer(p) = m.grounded(p) = m.fall_timer(p) = 0.0;
  m.on_floor(p) = m.knocked_back(p) = m.pending(p) = m.stun_heavy(p) = 0;
  m.points(p) = m.hits(p) = m.slams(p) = m.deaths(p) = m.falls(p) = m.builds(p) = m.breaks(p) = 0;
  m.item(p) = m.charge_item(p) = m.kept_item(p) = BAT;
  m.before_n(p) = 0;
  m.walk_offs(p) = 0;
  m.hit_off(p) = m.hit_before(p) = m.fell_low(p) = 0;
  m.stood_cell(p)[0] = NO_CELL;
  m.stun_left(p) = m.protect(p) = m.arrival(p) = 0.0;
  m.charge_time(p) = -1.0;
  m.smoke_left(p) = m.impulse_left(p) = m.slide_left(p) = 0;
  m.has_bat(p) = m.owns_bat(p) = 1;
  m.tp_hops(p) = 0;
  m.credits(p) = START_CREDITS;
  m.bricks(p) = START_BRICKS;
  m.mint_pays(p) = 0;
  for (int g = 0; g < GOODS; g++) m.buy(p)[g] = 0;
  for (int g = 0; g < 2; g++) m.gren_fly(p, g) = m.gren_fresh(p, g) = 0;
  m.bat_fly(p) = m.bat_fresh(p) = 0;
  m.bat_age(p) = 0.0;
  m.fov(p) = (float)CAMERA_START_FOV;
  m.fov_rate(p) = 0.0;
  m.health(p) = (float)MAX_HEALTH;
  m.last_build(p) = FLOOR;
  m.clicked(p) = EMPTY;
  m.sent_on(p) = 0;
  m.cap_held(p) = m.cap_on(p) = 0;
  m.cap_time(p) = 0.0;
  m.ray_kind(p) = 0;
  for (int k = 0; k < PENDING; k++) m.pend_kind(p)[k] = EMPTY;
  m.can_attack(p) = 1;
  m.swing_kept(p) = m.kept_heavy(p) = 0;
  m.cd_ends_ms(p) = 0;
  m.cooldown(p) = m.respawn_timer(p) = m.grace_timer(p) = INF;
  m.bhop_count(p) = 0;
  m.time_on_ground(p) = m.prev_h_speed(p) = 0.0;
  m.slide_on(p) = m.slide_down(p) = m.mom_on(p) = m.bat_push(p) = m.flight_broken(p) = 0;
  m.slide_time(p) = m.slide_cd(p) = m.slide_press(p) = 0.0;
  m.wall_on(p) = m.wall_spent(p) = m.wall_down(p) = 0;
  m.wall_idx(p) = 0;
  m.wall_speed(p) = m.wall_push(p) = 0.0;
  m.ja_late(p) = m.ja_down(p) = m.ja_unused(p) = 0;
  m.ja_edge_time(p) = m.ja_air(p) = m.ja_buffer(p) = 0.0;
}

// Two fresh players; then the second one's joining starts the match, except on
// the old line, where nothing does.
void match_reset(M m) {
  m.tick() = m.seq() = m.tp_last() = 0;
  m.settled() = -1;
  m.win_left() = m.match_time() = 0.0;
  m.match_on() = 0;
  for (int i = 0; i < TP_MAX; i++) m.tp_state(i) = TP_NONE;
  for (int k = 0; k < CLOUDS; k++) m.cloud_on(k) = 0;
  for (int p = 0; p < 2; p++) player_reset(m, p);
  place_bodies(m);
  start_match(m);
  if (m.b->line) {
    m.match_on() = 0;
    for (int p = 0; p < 2; p++) {  // Player._ready with free_items: the loadout is there at once
      m.pending(p) = 0;
      m.respawn_left(p) = 0.0;
      m.respawn_timer(p) = INF;
      server_equip(m, p);
    }
  }
  memory_reset(m);
}

void server_respawn(M m, int p, bool restart, double seconds) {
  if (!restart && m.pending(p)) return;
  drop_flag(m, p);
  m.pending(p) = 1;
  m.health(p) = (float)MAX_HEALTH;
  m.stun_left(p) = 0.0;
  m.respawn_left(p) = seconds;
  cancel_charge(m, p);
  m.respawn_timer(p) = seconds;
  m.resp_seq(p) = ++m.seq();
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
    server_respawn(m, p, false, m.b->respawn_delay);
  }
}

// ReplayDriver.apply_action through PlayerInput.handle: buying (the shop works at
// any time), item keys and the wheel, the attack release, F, one press (floor /
// ramp / left / right button), then looking.
static void inputs(M m, int p, i64 bits, double dyaw, double dpitch) {
  for (int g = 0; g < GOODS; g++) {
    if (bits >> (BUY_SHIFT + g) & 1) buy(m, p, g);
    if (bits >> (REFUND_SHIFT + g) & 1) refund(m, p, g);
  }
  if (m.respawn_left(p) > 0.0) return;  // PlayerInput.handle ignores input while frozen
  const i64 equip_bits[ITEMS] = {EQUIP_BAT, EQUIP_BUILD, EQUIP_SMOKE, EQUIP_IMPULSE, EQUIP_CROSS, EQUIP_ORTHO, EQUIP_ZONE};
  for (int k = 0; k < ITEMS; k++) {
    if (!(bits & equip_bits[k])) continue;
    equip(m, p, k);
    cancel_check(m, p);
  }
  for (int step = 1; step >= -1; step -= 2) {
    if (!(bits & (step > 0 ? WHEEL_DOWN : WHEEL_UP))) continue;
    cycle(m, p, step);
    cancel_check(m, p);
  }
  if (bits & RELEASE) {
    cancel_check(m, p);
    release_throw(m, p);
  }
  bat_keys(m, p, bits);  // F press, then F release (ReplayDriver's order)
  if (bits & (FLOOR_KEY | RAMP_KEY | ATTACK | HEAVY)) cancel_check(m, p);
  const i64 item = m.item(p);
  if (bits & FLOOR_KEY) {
    press_build(m, p, FLOOR);
  } else if (bits & RAMP_KEY) {
    press_build(m, p, RAMP);
  } else if (bits & ATTACK) {
    m.clicked(p) = EMPTY;
    if (item == BUILD) {
      m.clicked(p) = FLOOR;
      press_build(m, p, FLOOR);
    } else if (item == SMOKE || item == IMPULSE) {
      start_charge(m, p);
    } else if (item >= CROSS) {
      place_teleport(m, p);
    } else {
      try_swing(m, p, false);
    }
  } else if (bits & HEAVY) {
    if (item == BAT) {
      try_swing(m, p, true);
    } else if (item == BUILD) {
      m.clicked(p) = RAMP;
      press_build(m, p, RAMP);
    } else if (item == SMOKE && can_throw(m, p) && !charging(m, p)) {
      drop_smoke(m, p);
    } else if (item >= CROSS) {
      lift_teleport(m, p);
    }
  }
  if (dyaw != 0.0) turn_yaw(m, p, (float)dyaw);  // ReplayDriver: player.rotate_y(yaw_change)
  double pitch = (double)m.pitch(p) + dpitch;  // clampf(rotation.x + change) in double
  m.pitch(p) = (float)(pitch < -PITCH_LIMIT ? -PITCH_LIMIT : (pitch > PITCH_LIMIT ? PITCH_LIMIT : pitch));
}

// PlayerCombatNet._server_tick_protection
static void tick_protection(M m, int p) {
  if (m.protect(p) <= 0.0) return;
  if (m.arrival(p) > 0.0) {
    m.arrival(p) -= DT;
    float sp[3];
    spawn_pos(p, sp);
    const float* at = m.sync_pos(p);
    float x = at[0] - sp[0], y = at[1] - sp[1], z = at[2] - sp[2];
    if ((double)sqrtf(x * x + y * y + z * z) > SPAWN_ARRIVAL) return;
    m.arrival(p) = 0.0;
  }
  m.protect(p) -= DT;
}

// WalkOffWatch.came_back with _server_equip_more.
static void watch_fall(M m, int p) {
  const bool was_low = m.fell_low(p);
  m.fell_low(p) = (double)m.sync_pos(p)[1] < BELOW_ALL && !m.pending(p);
  if (!was_low || m.fell_low(p) || m.pending(p)) return;
  bool any = !m.has_bat(p);
  for (int g = 0; g < GOODS; g++) any = any || m.buy(p)[g] > 0;
  if (any) server_equip(m, p, true);
}

// Player._physics_process for its owner on the server.
static void physics(M m, int p, i64 bits) {
  physics_step(m, p, bits);
  m.cap_held(p) = m.respawn_left(p) <= 0.0 && (bits & CAPTURE) != 0;
  for (int i = 0; i < 3; i++) {
    m.sync_pos(p)[i] = m.pos(p)[i];
    m.sync_vel(p)[i] = m.vel(p)[i];
  }
  m.sync_yaw(p) = m.yaw(p);
  m.grounded(p) = m.on_floor(p) ? m.grounded(p) + DT : 0.0;
  drag_build(m, p, bits);
  m.fall_timer(p) -= DT;
  if ((double)m.pos(p)[1] < RESPAWN_Y && m.fall_timer(p) <= 0.0) {
    if (!m.pending(p)) m.falls(p) += 1;
    server_respawn(m, p, false, m.b->respawn_delay);
    m.fall_timer(p) = FALL_REPORT_INTERVAL;
  }
}

// The player's thrown items fly in the order they were thrown (child order).
static void throws(M m, int p) {
  const i64 seq[3] = {m.gren_seq(p)[SMOKE_G], m.gren_seq(p)[IMPULSE_G], m.bat_seq(p)};
  int order[3] = {0, 1, 2};
  for (int i = 1; i < 3; i++)
    for (int j = i; j > 0 && seq[order[j]] < seq[order[j - 1]]; j--) {
      int t = order[j];
      order[j] = order[j - 1];
      order[j - 1] = t;
    }
  for (int i = 0; i < 3; i++) {
    if (order[i] == 2)
      bat_fly(m, p);
    else
      fly(m, p, order[i]);
  }
}

void match_step(M m, const i64 bits[2], const double dyaw[2], const double dpitch[2]) {
  m.tick() += 1;
  for (int p = 0; p < 2; p++) inputs(m, p, bits[p], dyaw[p], dpitch[p]);
  for (int p = 0; p < 2; p++) {
    if (p == 0) match_tick(m);
    m.stun_left(p) = fmax(m.stun_left(p) - DT, 0.0);
    tick_protection(m, p);
    watch_fall(m, p);
    capture_tick(m, p);
    physics(m, p, bits[p]);
    update_build_ray(m, p);
    throws(m, p);
  }
  match_clock(m);
  place_bodies(m);
}

// The end of _server_respawn's countdown.
static void spawn(M m, int p) {
  server_equip(m, p);
  m.protect(p) = SPAWN_PROTECTION;
  m.arrival(p) = SPAWN_ARRIVAL_WAIT;
  float at[3];
  spawn_pos(p, at);
  movement_respawn(m, p, at, (float)SPAWN_YAW[p]);
  cancel_charge(m, p);
  m.grace_timer(p) = RESPAWN_SYNC_GRACE;
  m.grace_seq(p) = ++m.seq();
}

void run_timers(M m) {
  items_idle(m);
  bat_idle(m);
  // SceneTree's timers: the ones due fire in the order they were started; one
  // started meanwhile waits for the next frame.
  double* left[6];
  i64* seq[6];
  i64 due[6];
  for (int p = 0; p < 2; p++) {
    left[p * 3] = &m.cooldown(p);
    seq[p * 3] = &m.cool_seq(p);
    left[p * 3 + 1] = &m.respawn_timer(p);
    seq[p * 3 + 1] = &m.resp_seq(p);
    left[p * 3 + 2] = &m.grace_timer(p);
    seq[p * 3 + 2] = &m.grace_seq(p);
  }
  for (int i = 0; i < 6; i++) {
    *left[i] -= DT;
    due[i] = *left[i] <= 0.0 ? *seq[i] : 0;
  }
  while (true) {
    int next = -1;
    for (int i = 0; i < 6; i++)
      if (due[i] > 0 && (next < 0 || due[i] < due[next])) next = i;
    if (next < 0) return;
    bool stale = *seq[next] != due[next] || *left[next] > 0.0;  // restarted by an earlier one
    due[next] = 0;
    if (stale) continue;
    *left[next] = INF;
    int p = next / 3;
    if (next % 3 == 0) {
      m.can_attack(p) = 1;
      if (may_swing_kept(m, p)) do_swing(m, p, m.kept_heavy(p));
      m.swing_kept(p) = 0;
    } else if (next % 3 == 1) {
      spawn(m, p);
    } else {
      m.pending(p) = 0;
    }
  }
}

}  // namespace irr
