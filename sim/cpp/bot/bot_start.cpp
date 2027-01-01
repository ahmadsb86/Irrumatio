// Where a practice match starts: somewhere in the middle of one, so that carrying a flag,
// fighting on a bridge, late prices or a tool in hand are met from the first minute.
#include "bot.h"

namespace irr {

struct Cells {
  i64 at[1024][3];
  int n = 0;
};

// One piece a square, whatever its height.
static bool put(M m, i64 x, i64 y, i64 z, int kind, int dir, int owner) {
  return !column_taken(m, 0, x, z) && world_add(m, x, y, z, kind, dir, owner);
}

// A path of floors and ramps from one floor toward a goal, with bends, climbs and gaps.
static void path(M m, Rng* r, int owner, const i64 from[3], i64 gx, i64 gz, double gap, double climb, int most) {
  i64 x = from[0], y = from[1], z = from[2];
  for (int i = 0; i < most && (x != gx || z != gz); i++) {
    const bool along = z == gz || (x != gx && r->p(0.75));
    int a = along ? (gx > x ? 0 : 1) : (gz > z ? 2 : 3);
    if (r->p(0.06)) a = r->n(4);
    const i64 dx = AXES[a][0], dz = AXES[a][1];
    const bool room = !column_taken(m, 0, x + dx, z + dz) && !column_taken(m, 0, x + 2 * dx, z + 2 * dz);
    if (room && r->p(climb) && y < LINE_Y + BUILD_LEVELS) {
      put(m, x + dx, y + 1, z + dz, RAMP, a, owner);
      put(m, x + 2 * dx, y + 1, z + 2 * dz, FLOOR, 0, owner);
      x += 2 * dx, z += 2 * dz, y += 1;
    } else if (room && y > LINE_Y && r->p(climb * 1.5)) {
      put(m, x + dx, y, z + dz, RAMP, a ^ 1, owner);
      put(m, x + 2 * dx, y - 1, z + 2 * dz, FLOOR, 0, owner);
      x += 2 * dx, z += 2 * dz, y -= 1;
    } else {
      x += dx, z += dz;
      if (!r->p(gap)) put(m, x, y, z, FLOOR, 0, owner);
    }
  }
}

// Some of a player's teleporters already stand on anyone's floors, where the rules let them, mostly
// where they connect.
static void set_out(M m, Rng* r, int p, const Cells& free) {
  for (int i = 0; i < TP_MAX; i++) {
    if (m.tp_state(i) != TP_STOCK || m.tp_owner(i) != p + 1 || !r->p(0.6)) continue;
    bool alone = true;
    for (int k = 0; k < TP_MAX; k++) alone = alone && !(m.tp_state(k) == TP_PLACED && m.tp_owner(k) == p + 1);
    const bool picky = !alone && r->p(0.8);
    for (int tries = 0; tries < 40; tries++) {
      const i64* c = free.at[r->n(free.n)];
      if (!tp_can_place(m, c)) continue;
      bool links = false;
      for (int k = 0; picky && k < TP_MAX; k++)
        links = links || (m.tp_state(k) == TP_PLACED && m.tp_owner(k) == p + 1 &&
                          (tp_reaches(m.tp_kind(i), c, &m.tp_cell(k * 3)) || tp_reaches(m.tp_kind(k), &m.tp_cell(k * 3), c)));
      if (picky && !links) continue;
      m.tp_state(i) = TP_PLACED;
      for (int k = 0; k < 3; k++) m.tp_cell(i * 3 + k) = c[k];
      break;
    }
  }
  share_teleports(m, p);
}

static void stand(M m, Rng* r, int p, const i64* c, double yaw) {
  float at[3] = {(float)(c[0] + r->u() * 0.5 - 0.25), (float)(c[1] + FEET + 0.02), (float)(c[2] + r->u() * 0.5 - 0.25)};
  for (int k = 0; k < 3; k++) {
    m.pos(p)[k] = m.grid_pos(p)[k] = m.body_pos(p)[k] = m.sync_pos(p)[k] = at[k];
    m.vel(p)[k] = m.sync_vel(p)[k] = 0;
  }
  reset_yaw(m, p, (float)wrap(yaw));
  m.sync_yaw(p) = m.yaw(p);
  m.pitch(p) = (float)(-0.6 * r->u());
}

void bot_start(M m, Rng* r, double near_home) {
  const i64 none[2] = {0, 0};
  const double still[2] = {0, 0};
  for (int t = 0; t < 3; t++) {  // the first spawn
    match_step(m, none, still, still);
    run_timers(m);
  }
  m.match_time() = r->p(0.55) ? r->u() * 150 : r->u() * 800;
  const int minute = (int)(m.match_time() / 60);
  // The board.
  const i64 spawn[2][3] = {{0, LINE_Y, 0}, {LINE_LENGTH - 1, LINE_Y, 0}};
  auto from = [&](int p, i64 out[3]) {  // mostly the spawn, else another floor of its flag row
    for (int k = 0; k < 3; k++) out[k] = spawn[p][k];
    if (r->p(0.35)) out[2] = (r->n(FLAG_FLOORS) - FLAG_FLOORS / 2) * FLAG_STEP;
  };
  i64 at[3];
  const double gap = r->p(0.5) ? 0 : 0.12 * r->u(), climb = r->p(0.4) ? 0 : 0.2 * r->u();
  for (int p = 0; p < 2; p++) {
    from(p, at);
    if (r->p(0.85)) path(m, r, p + 1, at, spawn[1 - p][0], r->p(0.6) ? 0 : r->n(9) - 4, gap, climb, r->p(0.5) ? 60 : 4 + r->n(20));
    for (int i = 0; i < MINTS - 1; i++)
      if (from(p, at), r->p(0.25)) path(m, r, p + 1, at, MINT[i][0], MINT[i][2], gap * 0.5, 0, 40);
    if (from(p, at), r->p(0.25)) {  // the centre one is a level up: a ramp leads onto it
      const i64* c = MINT[MINTS - 1];
      const int way = p ? -1 : 1;
      path(m, r, p + 1, at, c[0] - 2 * way, c[2], gap * 0.5, 0, 40);
      if (!column_taken(m, 0, c[0] - way, c[2])) put(m, c[0] - way, c[1], c[2], RAMP, p, p + 1);
    }
    from(p, at);
    if (r->p(0.3)) path(m, r, p + 1, at, r->n(LINE_LENGTH), r->n(15) - 7, gap, climb, 30);
  }
  Cells free;
  for (int s = 0; s < m.b->P; s++) {
    if (m.kind(s) == RAMP && r->p(0.04)) m.damaged(s) = 1;
    if (m.kind(s) != FLOOR) continue;
    if (r->p(0.04) && !fixed_cell(m, m.cell(s)[0], m.cell(s)[1], m.cell(s)[2])) m.damaged(s) = 1;
    for (int k = 0; k < 3; k++) free.at[free.n][k] = m.cell(s)[k];
    free.n++;
  }
  // Purses and tools.
  const bool late = r->p(0.3);
  for (int p = 0; p < 2; p++) {
    m.credits(p) = r->n(late ? 90 : 60);
    m.bricks(p) = r->p(0.15) ? r->n(4) : r->n(40 + 40 * (minute > 8 ? 8 : minute));
    m.points(p) = r->n(CAPTURES_TO_WIN);
    m.has_bat(p) = !r->p(0.07);  // thrown away
    set_smoke_left(m, p, r->p(0.35) ? 1 + r->n(2) : 0);
    set_impulse_left(m, p, r->p(0.4) ? 1 + r->n(2) : 0);
    m.slide_left(p) = r->p(0.35) ? 1 + r->n(3) : 0;
    m.health(p) = r->p(0.6) ? 100.0f : (float)(100 - HIT_DAMAGE * (1 + r->n(2)));
    for (int k = 0; k < TP_KINDS; k++) {
      if (!r->p(0.25)) continue;
      m.buy(p)[BUY_CROSS + k] = 1 + r->n(2);
    }
    const i64 slides = m.slide_left(p), smokes = m.smoke_left(p), pushes = m.impulse_left(p);
    const u8 bat = m.has_bat(p);
    server_equip(m, p);  // the teleporters into stock
    set_out(m, r, p, free);
    m.has_bat(p) = bat;
    m.slide_left(p) = slides;
    set_smoke_left(m, p, smokes);
    set_impulse_left(m, p, pushes);
    m.item(p) = r->p(0.5) ? BAT : BUILD;
  }
  if (r->p(0.1)) {
    const i64* c = free.at[r->n(free.n)];
    for (int k = 0; k < 3; k++) m.cloud_base(0)[k] = c[k];
    m.cloud_on(0) = 1;
    m.cloud_age(0) = r->u() * 8;
  }
  // The players, often close to each other, sometimes one step from scoring.
  int carrier = r->p(0.4) ? r->n(2) : -1;
  int a = r->n(free.n);
  const int first = carrier >= 0 ? carrier : r->n(2);
  if (carrier >= 0 && r->p(near_home)) {
    double reach = 2 + 10 * r->u();
    for (int tries = 0; tries < 30; tries++) {
      a = r->n(free.n);
      if (fabs((double)(free.at[a][0] - spawn[first][0])) + fabs((double)free.at[a][2]) <= reach) break;
    }
  }
  int b = r->n(free.n);
  if (r->p(0.6))
    for (int tries = 0; tries < 40; tries++) {
      b = r->n(free.n);
      double dx = (double)(free.at[a][0] - free.at[b][0]), dz = (double)(free.at[a][2] - free.at[b][2]);
      if (dx * dx + dz * dz <= 16 && dx * dx + dz * dz >= 1) break;
    }
  const double dx = (double)(free.at[b][0] - free.at[a][0]), dz = (double)(free.at[b][2] - free.at[a][2]);
  const double toward = atan2(-dx, -dz);
  for (int i = 0; i < TP_MAX && r->p(0.35); i++) {  // on a teleporter that leads somewhere
    if (m.tp_owner(i) != first + 1 || !tp_has_link(m, i)) continue;
    for (int k = 0; k < free.n; k++)
      if (free.at[k][0] == m.tp_cell(i * 3) && free.at[k][2] == m.tp_cell(i * 3 + 2)) a = k;
    break;
  }
  stand(m, r, first, free.at[a], r->p(0.7) ? toward : r->u() * 2 * PI);
  stand(m, r, 1 - first, free.at[b], r->p(0.7) ? toward + PI : r->u() * 2 * PI);
  for (int p = 0; p < 2; p++) {
    m.pending(p) = 0;
    m.grace_timer(p) = INF;
    m.protect(p) = m.arrival(p) = 0;
    m.on_floor(p) = 0;
    const int f = 1 - p;  // the flag p takes
    if (p == carrier || r->p(0.1)) {
      m.flag_state(f) = FLAG_CARRIED;
      m.flag_carrier(f) = p + 1;
      for (int k = 0; k < 3; k++) m.flag_pos(f * 3 + k) = m.pos(p)[k];
    } else if (r->p(0.08)) {
      const i64* c = free.at[r->n(free.n)];
      m.flag_state(f) = FLAG_DROPPED;
      m.flag_carrier(f) = 0;
      m.flag_left(f) = 3 + 12 * r->u();
      for (int k = 0; k < 3; k++) m.flag_pos(f * 3 + k) = (float)c[k];
    }
  }
  memory_reset(m);
}

}  // namespace irr
