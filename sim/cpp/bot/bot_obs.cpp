// What a bot sees: only what a player in its place could know. The opponent is where it was
// last seen unless in sight, or carrying a flag (carriers show through everything).
#include "bot.h"

namespace irr {

#ifdef BOT_CAPTURE
bool can_take(M m, int p) {
  if (m.pending(p)) return false;
  for (int i = 0; i < TP_MAX; i++) {
    if (m.tp_state(i) != TP_PLACED || m.tp_owner(i) == p + 1) continue;
    const float dx = m.pos(p)[0] - m.tp_cell(i * 3), dy = m.pos(p)[1] - m.tp_cell(i * 3 + 1), dz = m.pos(p)[2] - m.tp_cell(i * 3 + 2);
    if (dx * dx + dy * dy + dz * dz <= CAPTURE_REACH * CAPTURE_REACH) return true;
  }
  return false;
}
#endif

double wrap(double a) {
  a = fmod(a + PI, 2 * PI);
  return a < 0 ? a + PI : a - PI;
}

bool tp_linked(M m, int a, int b) {
  if (a == b || m.tp_state(a) != TP_PLACED || m.tp_state(b) != TP_PLACED || m.tp_owner(a) != m.tp_owner(b)) return false;
  const i64 *x = &m.tp_cell(a * 3), *y = &m.tp_cell(b * 3);
  return tp_reaches(m.tp_kind(a), x, y) || tp_reaches(m.tp_kind(b), y, x);
}

bool tp_has_link(M m, int i) {
  for (int k = 0; k < TP_MAX; k++)
    if (tp_linked(m, i, k)) return true;
  return false;
}

void flag_spot(M m, int f, const float* by, float out[3]) {
  for (int k = 0; k < 3; k++) out[k] = m.flag_pos(f * 3 + k);
  if (m.flag_state(f) != FLAG_HOME) return;
  const int most = FLAG_FLOORS / 2, n = (int)lround(by[2] / FLAG_STEP);
  out[2] = (float)((n < -most ? -most : (n > most ? most : n)) * FLAG_STEP);
}

struct Out {
  float* o;
  int n = 0;
  void add(double v) { o[n++] = (float)(v > 8 ? 8 : (v < -8 ? -8 : v)); }
  void hot(i64 at, int k) {
    for (int i = 0; i < k; i++) add(at == i);
  }
};

struct Eye {
  Side s;
  double x, y, z, sy, cy, pitch;
};

// Teleporting: the nearest own one that leads somewhere and where it would take it now, and
// what putting one down here would do. Last in the list, so older brains can go on from it.
static void teleporting(Out& o, M m, const Eye& e, int p, double x, double z, double feet);

// A place relative to the eye: right, up, forward, how far and where to turn for it.
static void place(Out& o, const Eye& e, const float at[3], bool there) {
  if (!there) {
    for (int i = 0; i < 8; i++) o.add(0);
    return;
  }
  double dx = e.s.x(at[0]) - e.x, dy = at[1] - e.y, dz = e.s.z(at[2]) - e.z;
  double fw = -dx * e.sy - dz * e.cy, rt = dx * e.cy - dz * e.sy;
  double flat = sqrt(dx * dx + dz * dz);
  o.add(rt / 3);
  o.add(dy);
  o.add(fw / 3);
  o.add(flat / 12);
  o.add(1 / (0.5 + flat));
  o.add(flat > 1e-6 ? rt / flat : 0);
  o.add(flat > 1e-6 ? fw / flat : 0);
  o.add(atan2(dy, flat) - e.pitch);
}

static void motion(Out& o, const Eye& e, const float v[3], bool there) {
  double dx = there ? (e.s.p ? -v[0] : v[0]) : 0, dz = there ? (e.s.p ? -v[2] : v[2]) : 0;
  o.add((dx * e.cy - dz * e.sy) / 4);
  o.add(there ? v[1] / 4 : 0);
  o.add((-dx * e.sy - dz * e.cy) / 4);
}

int bot_vec(M m, int p, bool practice, int delay, float* out) {
  Out o{out};
  const int q = 1 - p;
  Side s{p};
  double eye[3];
  cam_pos(m, p, eye);
  const double yaw = s.yaw(m.yaw(p));
  Eye e{s, s.x(eye[0]), eye[1], s.z(eye[2]), sin(yaw), cos(yaw), m.pitch(p)};
  const float* at = m.pos(p);
  // Itself.
  const double x = s.x(at[0]), z = s.z(at[2]), feet = at[1] - FEET;
  o.add(x / HALF_WAY - 1);
  o.add(z / 6);
  o.add(feet / 2);
  o.add(x - round(x));
  o.add(z - round(z));
  o.add(feet - floor(feet + 0.01));
  o.add(e.sy);
  o.add(e.cy);
  o.add(m.pitch(p));
  for (int k = 1; k <= 2; k++) {
    o.add(sin(2 * k * yaw));
    o.add(cos(2 * k * yaw));
  }
  motion(o, e, m.vel(p), true);
  o.add(m.on_floor(p));
  o.add(m.health(p) / 100);
  o.add(m.stun_left(p) * 2);
  o.add(m.stun_left(p) > 0 && m.stun_heavy(p));
  o.add(m.can_attack(p) ? 0 : fmin(m.cooldown(p), 1.0));
  o.add(m.kb_timer(p) * 3);
  o.hot(m.item(p), ITEMS);
  o.add(m.has_bat(p));
  o.add(m.owns_bat(p));
  o.add(m.credits(p) / 50.0);
  o.add(log1p((double)m.bricks(p)) / 3);
  int minute = (int)(m.match_time() / BUILD_PRICE_STEP);
  double price = BUILD_PRICES[minute > 11 ? 11 : minute];
  o.add(log1p(price) / 2);
  o.add(fmin(m.bricks(p) / price, 20.0) / 10);
  o.add(m.match_time() / 300);
  o.add(m.slide_left(p));
  o.add(m.slide_cd(p) / 2);
  o.add(m.slide_on(p));
  o.add(m.impulse_left(p));
  o.add(m.smoke_left(p));
  o.add(charging(m, p) ? 1 : 0);
  o.add(charging(m, p) ? fmin(m.charge_time(p), 1.5) : 0);
  for (int g = 0; g < GOODS; g++) o.add(m.buy(p)[g]);
  for (int k = 0; k < TP_KINDS; k++) o.add(m.tp_seen_stock(p)[k]);
  o.add(m.bhop_count(p) / 5.0);
  o.add(fmin(m.time_on_ground(p), 0.5) * 2);
  o.add(m.mom_on(p));
  o.add(m.wall_on(p));
  o.add(m.wall_spent(p));
  o.add(m.protect(p) * 2);
  o.add(m.respawn_left(p));
  o.add(m.pending(p));
  double cam[3], look[3], dist;
  cam_pos(m, p, cam);
  look_dir(m.yaw(p), m.pitch(p), look);
  const int hit = m.has_bat(p) ? ray_first_piece(m, cam, look, BREAK_RANGE, false, &dist) : -1;
  o.add(hit >= 0 && tp_from(m, p, m.cell(hit)) >= 0);  // the bat would teleport it now
  // What the crosshair is on.
  o.hot(m.ray_kind(p), 3);
  if (m.ray_kind(p) == 1) {
    const i64* c = m.ray_cell(p);
    int slot = world_find(m, c[0], c[1], c[2]);
    o.add(s.x(c[0]) - x);
    o.add(c[1] - feet);
    o.add(s.z(c[2]) - z);
    o.add(slot >= 0 && m.kind(slot) == RAMP);
    o.add(slot >= 0 && m.owner(slot) == p + 1);
    o.add(slot >= 0 && m.damaged(slot));
  } else {
    for (int i = 0; i < 6; i++) o.add(0);
  }
  // The opponent.
  const bool carries = m.flag_state(p) == FLAG_CARRIED;  // it has this side's flag
  const bool seen = m.mem_seen(p) || carries;
  const float* there = carries ? m.pos(q) : m.mem_pos(p);
  o.add(m.mem_seen(p));
  o.add(carries);
  o.add(seen ? 0 : fmin(m.mem_age(p) / 5, 4.0));
  place(o, e, there, true);
  motion(o, e, carries ? m.vel(q) : m.mem_vel(p), true);
  double their = wrap((carries ? m.yaw(q) : m.mem_yaw(p)) - m.yaw(p));
  o.add(sin(their));
  o.add(cos(their));
  o.add(s.x(there[0]) / HALF_WAY - 1);
  o.add(s.z(there[2]) / 6);
  o.add((there[1] - FEET) / 2);
  for (int k = 0; k < ITEMS; k++) o.add(m.mem_seen(p) && m.item(q) == k);
  o.add(m.mem_seen(p) && m.item(q) == BAT && !m.has_bat(q));  // bare fists
  o.add(m.mem_seen(p) ? m.stun_left(q) * 2 : 0);
  o.add(m.mem_seen(p) && charging(m, q));
  // Flags: its own first, then the one to take.
  for (int i = 0; i < 2; i++) {
    int f = i ? q : p;
    o.hot(m.flag_state(f), 3);
    bool carried = m.flag_state(f) == FLAG_CARRIED;
    float spot[3];
    flag_spot(m, f, i ? at : there, spot);
    place(o, e, carried ? m.pos(1 - f) : spot, true);
    o.add(m.flag_state(f) == FLAG_DROPPED ? m.flag_left(f) / 15 : 0);
  }
  const float home[3] = {p ? (float)(LINE_LENGTH - 1) : 0.0f, (float)LINE_Y, 0.0f};
  place(o, e, home, true);
  o.add(m.points(p) / 2.0);
  o.add(m.points(q) / 2.0);
  // Mints, nearest its own end first (MINT lists a mint and then its twin). The centre one comes last of all.
  auto mint = [&](int i) {
    int k = p ? twin(i) : i;
    const float c[3] = {(float)MINT[k][0], (float)MINT[k][1], (float)MINT[k][2]};
    place(o, e, c, true);
    o.add(m.mint_owner(k) == p);
    o.add(m.mint_owner(k) == q);
  };
  for (int i = 0; i < MINTS - 1; i++) mint(i);
  // Teleporters on the board: its own, then theirs, six each.
  for (int side = 0; side < 2; side++) {
    int n = 0;
    for (int i = 0; i < TP_MAX && n < 6; i++) {
      if (m.tp_state(i) != TP_PLACED || m.tp_owner(i) != (side ? q : p) + 1) continue;
      const float c[3] = {(float)m.tp_cell(i * 3), (float)m.tp_cell(i * 3 + 1), (float)m.tp_cell(i * 3 + 2)};
      o.add(1);
      o.hot(m.tp_kind(i), 3);
      o.add((s.x(c[0]) - x) / 6);
      o.add((s.z(c[2]) - z) / 6);
      o.add(c[1] - feet);
      n++;
    }
    for (; n < 6; n++)
      for (int k = 0; k < 7; k++) o.add(0);
  }
#ifdef BOT_CAPTURE
  for (int i = 0; i < 2; i++) {
    int w = i ? q : p;
    o.add(m.cap_on(w));
    o.add(m.cap_on(w) ? m.cap_time(w) / 3 : 0);
  }
  o.add(can_take(m, p));
#endif
  // Things in the air, and smoke.
  for (int i = 0; i < 2; i++) {
    int w = i ? q : p;
    o.add(m.bat_fly(w));
    place(o, e, m.bat_pos(w), m.bat_fly(w));
    motion(o, e, m.bat_vel(w), m.bat_fly(w));
    for (int g = 0; g < 2; g++) {
      o.add(m.gren_fly(w, g));
      place(o, e, m.gren_pos(w, g), m.gren_fly(w, g));
    }
  }
  bool used[CLOUDS] = {};
  for (int n = 0; n < 3; n++) {
    int best = -1;
    double near_ = 1e9;
    for (int k = 0; k < CLOUDS; k++) {
      if (!m.cloud_on(k) || used[k]) continue;
      const i64* c = m.cloud_base(k);
      double d = fabs(s.x(c[0]) - x) + fabs(s.z(c[2]) - z) + fabs(c[1] - feet);
      if (d < near_) near_ = d, best = k;
    }
    o.add(best >= 0);
    if (best >= 0) {
      used[best] = true;
      const i64* c = m.cloud_base(best);
      o.add((s.x(c[0]) - x) / 4);
      o.add((s.z(c[2]) - z) / 4);
      o.add(c[1] - feet);
      o.add(m.cloud_age(best) / 12);
    } else {
      for (int i = 0; i < 4; i++) o.add(0);
    }
  }
  o.add(practice);
  o.add(delay);
  teleporting(o, m, e, p, x, z, feet);
  mint(MINTS - 1);
  return o.n;
}

static void teleporting(Out& o, M m, const Eye& e, int p, double x, double z, double feet) {
  int best = -1, linked = 0;
  double near_ = 1e9;
  for (int i = 0; i < TP_MAX; i++) {
    if (m.tp_state(i) != TP_PLACED || m.tp_owner(i) != p + 1 || !tp_has_link(m, i)) continue;
    linked++;
    const double d = hypot(e.s.x((double)m.tp_cell(i * 3)) - x, e.s.z((double)m.tp_cell(i * 3 + 2)) - z);
    if (d < near_) near_ = d, best = i;
  }
  auto offset = [&](const i64* c) {
    o.add((e.s.x((double)c[0]) - x) / 6);
    o.add((e.s.z((double)c[2]) - z) / 6);
    o.add((double)c[1] - feet);
  };
  o.add(best >= 0);
  float at[3] = {0, 0, 0};
  int to = -1;
  if (best >= 0) {
    for (int k = 0; k < 3; k++) at[k] = (float)m.tp_cell(best * 3 + k);
    to = tp_from(m, p, &m.tp_cell(best * 3));
  }
  place(o, e, at, best >= 0);
  if (to >= 0) {
    offset(&m.tp_cell(to * 3));
  } else {
    for (int i = 0; i < 3; i++) o.add(0);
  }
  o.add(linked / 4.0);
  i64 c[3];
  const bool aimed = tp_aim(m, p, c), fits = aimed && tp_can_place(m, c);
  o.add(aimed);
  if (aimed) {
    offset(c);
  } else {
    for (int i = 0; i < 3; i++) o.add(0);
  }
  o.add(fits);
  for (int kind = 0; kind < TP_KINDS; kind++) {
    bool links = false;
    for (int i = 0; fits && !links && i < TP_MAX; i++)
      links = m.tp_state(i) == TP_PLACED && m.tp_owner(i) == p + 1 &&
              (tp_reaches(kind, c, &m.tp_cell(i * 3)) || tp_reaches(m.tp_kind(i), &m.tp_cell(i * 3), c));
    o.add(links);
  }
}

void bot_grid(M m, int p, u8* near_, u8* far_) {
  for (int i = 0; i < GRID; i++) near_[i] = 0;
  for (int i = 0; i < FAR; i++) far_[i] = 0;
  Side s{p};
  const int cx = (int)lround(s.x(m.pos(p)[0])), cz = (int)lround(s.z(m.pos(p)[2]));
  for (int i = 0; i < m.b->P; i++) {
    if (m.kind(i) == EMPTY) continue;
    const i64* c = m.cell(i);
    int x = (int)s.x((double)c[0]), z = (int)s.z((double)c[2]), y = (int)c[1] - LINE_Y;
    if (y < 0 || y >= LEVELS) continue;
    int owner = m.owner(i) == 0 ? 0 : (m.owner(i) == p + 1 ? 1 : 2);
    int gx = x - cx + NEAR / 2, gz = z - cz + NEAR / 2;
    if (gx >= 0 && gx < NEAR && gz >= 0 && gz < NEAR) {
      int kind = m.kind(i) == FLOOR ? 0 : 1 + s.rdir((int)m.rdir(i));
      near_[(y * NEAR + gz) * NEAR + gx] = (u8)(1 + kind + 5 * owner + (m.damaged(i) ? 15 : 0));
    }
    int fx = (int)floor((double)(x - FAR_X0) / FAR_ALONG), fz = (z - FAR_Z0) >> 1;
    if (fx >= 0 && fx < FAR_X && fz >= 0 && fz < FAR_Z) {
      u8* f = far_ + (fz * FAR_X + fx) * 3;
      if (owner == 1) f[0]++;
      else f[1]++;
      if (y + 1 > f[2]) f[2] = (u8)(y + 1);
    }
  }
}

void bot_mask(M m, int p, u8* o) {
  for (int i = 0; i <= USES; i++) o[i] = 0;
  o[U_NONE] = 1;
  o[USES] = m.respawn_left(p) <= 0 && can_take(m, p);
  if (m.respawn_left(p) <= 0) {
    const bool heavy = m.stun_left(p) > 0 && m.stun_heavy(p), stunned = m.stun_left(p) > 0;
    int minute = (int)(m.match_time() / BUILD_PRICE_STEP);
    const bool pays = m.bricks(p) >= BUILD_PRICES[minute > 11 ? 11 : minute] && !stunned;
    o[U_LIGHT] = o[U_HEAVY] = !heavy;
    o[U_FLOOR] = o[U_RAMP] = pays && m.on_floor(p);  // nobody builds in mid-air
    o[U_BAT_CHARGE] = m.has_bat(p) && !heavy;
    o[U_SMOKE_CHARGE] = o[U_SMOKE_DROP] = m.smoke_left(p) > 0 && !heavy;
    o[U_IMPULSE_CHARGE] = m.impulse_left(p) > 0 && !heavy;
    o[U_RELEASE] = charging(m, p);
    bool placed = false;
    for (int k = 0; k < TP_KINDS; k++) {
      o[U_CROSS + k] = m.tp_seen_stock(p)[k] > 0 && !stunned;
      placed = placed || m.tp_seen_owned(p)[k] > m.tp_seen_stock(p)[k];
    }
    o[U_LIFT] = placed && !stunned;
    o[U_SLIDE] = m.slide_left(p) > 0;
  }
  for (int g = 0; g < GOODS; g++) {
    i64 have = m.buy(p)[g];
    if (g >= BUY_CROSS) have += tp_count(m, p, g - BUY_CROSS, TP_STOCK) + tp_count(m, p, g - BUY_CROSS, TP_PLACED);
    o[U_BUY + g] = m.credits(p) >= PRICES[g] && have < MOST[g];
  }
}

}  // namespace irr
