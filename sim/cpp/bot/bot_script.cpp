// Scripted sparring partners: each plays one idea all the way, so the learning bot meets every
// idea from the start and can be tested against them. It never copies them. They work from the
// true state (no memory) and press the same keys as everyone.
#include "bot.h"

namespace irr {

enum Style { IDLE = 1, RUSH, CAMP, HUNT, MINER, THROWER, IMPULSE_RUN, TELEPORT, BREAKER, SMOKER, GATE, LANE, NOISE };

struct Body {  // one script's view, from its own end
  M m;
  int p;
  Side s;
  Script* k;
  Rng* r;
  Choice* c;
  double x, z, feet;

  int cell_x() const { return (int)lround(x); }
  int cell_z() const { return (int)lround(z); }
  int kind(int cx, int cy, int cz) const { return world_kind_at(m, (i64)s.x(cx), cy, (i64)s.z(cz)); }
  int slot(int cx, int cy, int cz) const { return world_find(m, (i64)s.x(cx), cy, (i64)s.z(cz)); }
  void look(double yaw, double pitch) {
    c->dyaw = wrap(yaw - s.yaw(m.yaw(p)));
    c->dpitch = pitch - m.pitch(p);
  }
  void aim(double tx, double ty, double tz, double wobble) {
    double dx = tx - x, dz = tz - z, dy = ty - (m.pos(p)[1] + 0.11);
    look(atan2(-dx, -dz) + wobble * (r->u() - 0.5), atan2(dy, sqrt(dx * dx + dz * dz)) + wobble * 0.5 * (r->u() - 0.5));
  }
  // Any piece on the square at another height keeps a floor from being built: its level, or -9.
  int blocked(int cx, int y, int cz) const {
    for (int l = LINE_Y; l <= LINE_Y + BUILD_LEVELS; l++)
      if (l != y && kind(cx, l, cz) != EMPTY) return l;
    return -9;
  }
  void buy_or(int good) {
    if (m.credits(p) >= PRICES[good] && c->use == U_NONE) c->use = U_BUY + good;
  }

  // Walks along the grid to a place, laying floors over the void and hitting ramps in the way.
  bool go(double gx, double gz, bool hop) {
    double dx = gx - x, dz = gz - z;
    if (fabs(dx) < 0.25 && fabs(dz) < 0.25) return true;
    const bool along = k->stuck > 0 ? fabs(dz) < 0.3 : (fabs(dx) >= 0.4 && (fabs(z - round(z)) < 0.3));
    const double yaw = along ? (dx > 0 ? -PI / 2 : PI / 2) : (dz > 0 ? PI : 0);
    const int sx = along ? (dx > 0 ? 1 : -1) : 0, sz = along ? 0 : (dz > 0 ? 1 : -1);
    const int y = (int)lround(feet), cx = cell_x(), cz = cell_z();
    look(yaw, -0.6);
    c->move = FORWARD;
    const double off = along ? z - round(z) : x - round(x);
    if (fabs(off) > 0.12) {  // stay on the middle of the path
      const bool right = along ? (sx > 0) == (off < 0) : (sz > 0) == (off > 0);
      c->move |= right ? RIGHT : LEFT;
    }
    const int ahead = kind(cx + sx, y + 1, cz + sz);
    if (ahead == RAMP) {
      int at = slot(cx + sx, y + 1, cz + sz), up = s.rdir((int)m.rdir(at));
      if (AXES[up][0] != sx || AXES[up][1] != sz) {
        look(yaw, 0.05);
        c->use = U_HEAVY;
        return false;
      }
    }
    if (kind(cx + sx, y, cz + sz) == EMPTY && kind(cx, y + 1, cz) == EMPTY) {
      const int other = blocked(cx + sx, y, cz + sz);
      if (other > y) {
        look(yaw, 0.35);
        c->use = U_HEAVY;  // nothing goes under it: away with it
      } else if (other == -9 && m.bricks(p) > 0) {
        const double edge = along ? sx * (x - cx) : sz * (z - cz);
        if (edge > -0.15) c->use = U_FLOOR;  // sooner, the same press also builds beside it
        // Nobody builds in mid-air: it waits near the edge, and after a fall until it has landed.
        if (!m.on_floor(p) || edge > 0.25) c->move &= ~(i64)FORWARD;
      } else if (other == -9) {
        c->move &= ~(i64)FORWARD;  // nothing left to build with
      }  // else down onto it
    } else {
      c->jump = hop && kind(cx + 2 * sx, y, cz + 2 * sz) != EMPTY;
    }
    return false;
  }
};

void bot_script(M m, int p, Script* k, Rng* r, Choice* c) {
  const int q = 1 - p;
  Side s{p};
  Body b{m, p, s, k, r, c, s.x(m.pos(p)[0]), s.z(m.pos(p)[2]), m.pos(p)[1] - FEET};
  *c = Choice();
  const int style = k->style;
  if (style == IDLE || m.respawn_left(p) > 0) return;
  if (style == NOISE) {
    c->move = (i64)r->n(16);
    c->jump = r->p(0.3);
    c->use = r->n(U_SLIDE + 1);
    c->dyaw = (r->u() - 0.5) * 1.5;
    c->dpitch = -r->u() - m.pitch(p);
    return;
  }
  c->take = can_take(m, p);  // costs nothing on the way past
  // Shopping: mints first for the money, then a jump into the void to get both at once.
  bool saves = false, waits = false;
  const int want = style == IMPULSE_RUN ? BUY_IMPULSE : (style == SMOKER ? BUY_SMOKE : (style == TELEPORT ? BUY_ORTHO : -1));
  if (want >= 0) {
    const i64 has = style == IMPULSE_RUN ? m.impulse_left(p)
                                         : (style == SMOKER ? m.smoke_left(p) : tp_count(m, p, 1, TP_STOCK) + tp_count(m, p, 1, TP_PLACED));
    const bool needs = has < (style == TELEPORT ? 2 : 1), all = has + m.buy(p)[want] >= 2;
    if (needs && !all) b.buy_or(want);
    waits = needs && all;
    saves = needs && !all;
  }
  const bool carries = m.flag_state(q) == FLAG_CARRIED && m.flag_carrier(q) == p + 1;
  const bool robbed = m.flag_state(p) == FLAG_CARRIED;
  if (waits && c->use == U_NONE && !carries) {
    b.look(PI, -0.3);
    c->move = FORWARD;
    return;
  }
  // How far the other one is, and hitting it.
  const double ox = s.x(m.pos(q)[0]), oz = s.z(m.pos(q)[2]), oy = m.pos(q)[1];
  const double far_ = hypot(ox - b.x, oz - b.z), high = fabs(oy - m.pos(p)[1]);
  const bool sees = m.mem_seen(p) && m.respawn_left(q) <= 0;
  if (sees && far_ < 1.45 && high < 0.9 && c->use == U_NONE) {
    if (style == BREAKER && !r->p(0.3)) {  // the floor under it, not the player
      b.aim(round(ox), round(oy - FEET), round(oz), 0.05);
      c->use = U_HEAVY;
    } else {
      b.aim(ox, oy - 0.05, oz, 0.12);
      c->use = style == HUNT || r->p(0.35) ? U_HEAVY : U_LIGHT;
    }
    c->move = far_ > 0.8 && b.kind((int)lround(ox), (int)lround(b.feet), (int)lround(oz)) != EMPTY ? FORWARD : (r->p(0.5) ? LEFT : RIGHT);
    return;
  }
  if (style == THROWER && m.has_bat(p) && sees && far_ < 9) {
    const double t = far_ / 20;
    b.aim(ox + (p ? -1 : 1) * m.vel(q)[0] * t, oy + 7.5 * t * t, oz + (p ? -1 : 1) * m.vel(q)[2] * t, 0.05);
    c->use = m.charge_time(p) > 0.6 ? U_RELEASE : U_BAT_CHARGE;
    return;
  }
  if (style == THROWER && !m.has_bat(p) && !carries) {  // the void brings it back
    b.look(PI, -0.3);
    c->move = FORWARD;
    return;
  }
  // The other side's teleporter: these stay and take it.
  if (c->take && !carries && !robbed && (style == HUNT || style == MINER || style == CAMP || style == BREAKER || style == GATE)) {
    b.aim(ox, oy, oz, 0.3);
    return;
  }
  // Stuck: step aside for a moment.
  if (hypot(b.x - k->last_x, b.z - k->last_z) < 0.03) k->stuck += k->stuck < 0 ? 0 : 1;
  k->last_x = b.x, k->last_z = b.z;
  if (k->stuck > 20) k->stuck = -12;
  if (k->stuck < 0) {
    k->stuck++;
    b.look(-PI / 2, -0.4);
    c->move = r->p(0.5) ? LEFT : RIGHT;
    c->jump = true;
    if (r->p(0.3)) c->use = U_HEAVY;
    return;
  }
  // Where to.
  double gx = LINE_LENGTH - 1, gz = 0;
  bool hop = style == RUSH || style == IMPULSE_RUN || style == LANE;
  if (carries) {
    gx = 0;
  } else if (m.flag_state(q) == FLAG_DROPPED) {
    gx = s.x(m.flag_pos(q * 3)), gz = s.z(m.flag_pos(q * 3 + 2));
  } else if (style != RUSH && style != LANE) {  // any floor of the row does
    float spot[3];
    flag_spot(m, q, m.pos(p), spot);
    gz = s.z(spot[2]);
  }
  if (!carries && (style == CAMP || style == HUNT || (robbed && style != RUSH && style != TELEPORT))) {
    gx = ox, gz = oz;
    if (style == CAMP && !robbed && far_ > 6) gx = 1, gz = 0;
  }
  if ((style == MINER || saves) && !carries) {
    for (int i = 0; i < MINTS; i++) {
      const int n = p ? twin(i) : i;
      if (i % 2 == 0 && i < MINTS - 1 && m.mint_owner(n) != p) {
        gx = s.x((double)MINT[n][0]), gz = s.z((double)MINT[n][2]);
        break;
      }
    }
  }
  const double end_x = gx;
  if (style == LANE || style == RUSH) {  // to one end of the flag row, not down the middle; some rushes too
    if (k->lane == 0) k->lane = style == LANE ? (r->p(0.5) ? 4 : -4) : (r->p(0.5) ? 0.01 : (r->p(0.5) ? 2 : -2));
    const double lane = round(k->lane);
    const bool home = m.flag_state(q) == FLAG_HOME;
    if (home) gz = lane;
    if (b.x > 1.5 && fabs(gx - b.x) > 2 && (home || b.x < LINE_LENGTH - 3)) {
      if (fabs(b.z - lane) > 0.3) gx = b.x;
      gz = lane;
    }
  }
  if (style == TELEPORT && tp_count(m, p, 1, TP_PLACED) >= 2 && m.has_bat(p)) {  // through them, there and back
    const int spot = carries ? LINE_LENGTH - 1 - 6 : 6;
    const i64 at = placed_at(m, (i64)s.x(spot), LINE_Y, 0);
    if (at >= 0 && m.tp_owner((int)at) == p + 1 && hypot(b.x - spot, b.z) < 1.1 && fabs(b.feet - LINE_Y) < 1) {
      b.aim(spot, LINE_Y, 0, 0);
      c->use = U_HEAVY;
      return;
    }
  }
  if (style == TELEPORT && !carries && !saves && m.tp_seen_stock(p)[1] > 0) {
    const double spot = tp_count(m, p, 1, TP_PLACED) ? LINE_LENGTH - 1 - 6 : 6;
    if (b.x > spot - 1.3 && b.x < spot + 0.4 && b.kind((int)spot, LINE_Y, 0) == FLOOR) {
      b.aim(spot, LINE_Y, 0, 0);
      c->use = U_ORTHO;
      c->move = r->p(0.3) ? FORWARD : 0;
      return;
    }
    gx = fmax(gx, spot);
  }
  if (style == GATE && !carries && b.x < 2.4 && b.x > 1.6 && b.kind(1, LINE_Y, 0) != EMPTY && r->p(0.5)) {
    b.aim(1, LINE_Y, 0, 0);  // the bridge behind itself, the way to its flag
    c->use = U_HEAVY;
    return;
  }
  // Around the mint over the very middle, which nothing can be built under.
  if (fabs(b.z) < 1.5 && fabs(gz) < 1.5 && fabs(b.x - HALF_WAY) < 5 && (b.x - HALF_WAY) * (end_x > b.x ? 1 : -1) < 1.5) {
    gx = fabs(b.z) < 0.7 ? b.x : end_x;
    gz = b.z < 0 ? -1 : 1;
  }
  const bool free_hand = c->use == U_NONE;
  const int bought = c->use;
  b.go(gx, gz, hop);
  if (!free_hand) c->use = bought;
  if (style == IMPULSE_RUN && m.impulse_left(p) > 0 && m.on_floor(p) && free_hand && c->use == U_NONE && !m.mom_on(p)) {
    c->dpitch = -1.45 - m.pitch(p);  // under its own feet, on the run
    c->use = m.charge_time(p) >= 0 ? U_RELEASE : U_IMPULSE_CHARGE;
  }
  if (style == SMOKER && m.smoke_left(p) > 0 && (carries || (sees && far_ < 5)) && c->use != U_FLOOR && r->p(0.2)) c->use = U_SMOKE_DROP;
}

}  // namespace irr
