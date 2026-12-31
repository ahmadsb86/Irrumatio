// A choice as key presses: every one lasts DECISION ticks. The look turns first, evenly over
// TURN_TICKS, then the click comes, so a swing or a build goes where the choice aimed it.
#include "bot.h"

namespace irr {

// Turns (degrees; + is left), then "face along an axis of the grid" as seen from its own end.
static const double TURNS[YAWS - 4] = {0, 1.5, -1.5, 4, -4, 8, -8, 15, -15, 25, -25, 40, -40, 60, -60, 90, -90, 130, -130, 180};
static const double AXIS_YAW[4] = {-90, 90, 180, 0};  // forward, back, +z, -z
static const double LOOKS[PITCHES] = {-85, -70, -55, -45, -37, -30, -23, -17, -11, -5, 0, 5, 11, 18, 28, 42, 65};
static const i64 WAYS[MOVES] = {0,       FORWARD,        BACK,         LEFT,       RIGHT, FORWARD | LEFT, FORWARD | RIGHT,
                                BACK | LEFT, BACK | RIGHT};

void bot_decode(M m, int p, const int32_t* a, Choice* c) {
  c->move = WAYS[a[0]];
  c->jump = a[1] != 0;
  c->take = a[2] != 0;
  c->use = a[3];
  if (a[4] < YAWS - 4)
    c->dyaw = TURNS[a[4]] * PI / 180;
  else
    c->dyaw = wrap(AXIS_YAW[a[4] - (YAWS - 4)] * PI / 180 - Side{p}.yaw(m.yaw(p)));
  c->dpitch = LOOKS[a[5]] * PI / 180 - m.pitch(p);
}

static int nearest(const double* of, int n, double v, bool around) {
  int best = 0;
  double gap = 1e9;
  for (int i = 0; i < n; i++) {
    double d = of[i] - v;
    d = fabs(around ? remainder(d, 360) : d);
    if (d < gap) gap = d, best = i;
  }
  return best;
}

void bot_encode(M m, int p, const Choice& c, int32_t* a) {
  i64 way = c.move;
  if ((way & FORWARD) && (way & BACK)) way &= ~(FORWARD | BACK);
  if ((way & LEFT) && (way & RIGHT)) way &= ~(LEFT | RIGHT);
  a[0] = 0;
  for (int i = 0; i < MOVES; i++)
    if (WAYS[i] == way) a[0] = i;
  a[1] = c.jump;
  a[2] = c.take;
  a[3] = c.use;
  const double turn = wrap(c.dyaw) * 180 / PI;
  a[4] = nearest(TURNS, YAWS - 4, turn, true);
  for (int i = 0; i < 4; i++)  // an axis, when that is what the turn ends on
    if (fabs(wrap(AXIS_YAW[i] * PI / 180 - Side{p}.yaw(m.yaw(p)) - c.dyaw)) < 0.01) a[4] = YAWS - 4 + i;
  a[5] = nearest(LOOKS, PITCHES, (m.pitch(p) + c.dpitch) * 180 / PI, false);
}

static i64 press(M m, int p, const Choice& c, int prev, int t) {
  i64 b = c.move | (c.jump ? JUMP : 0) | (c.take ? CAPTURE : 0);
  const bool first = t == 0, click = t == TURN_TICKS;
  switch (c.use) {
    case U_LIGHT: return b | (first ? EQUIP_BAT : 0) | (click ? ATTACK : 0);
    case U_HEAVY: return b | (first ? EQUIP_BAT : 0) | (click ? HEAVY : 0);
    case U_FLOOR: return b | (click ? FLOOR_KEY : 0) | (t >= TURN_TICKS || prev == U_FLOOR ? HOLD_FLOOR : 0);
    case U_RAMP: return b | (click ? RAMP_KEY : 0) | (t >= TURN_TICKS || prev == U_RAMP ? HOLD_RAMP : 0);
    case U_BAT_CHARGE: return b | (first && !charging(m, p) ? BIT_THROW : 0);
    case U_SMOKE_CHARGE: return b | (first ? EQUIP_SMOKE : 0) | (t == 1 && !charging(m, p) ? ATTACK : 0);
    case U_IMPULSE_CHARGE: return b | (first ? EQUIP_IMPULSE : 0) | (t == 1 && !charging(m, p) ? ATTACK : 0);
    case U_RELEASE: return b | (click && charging(m, p) ? (m.charge_item(p) == BAT ? BIT_THROW_RELEASE : RELEASE) : 0);
    case U_SMOKE_DROP: return b | (first ? EQUIP_SMOKE : 0) | (t == 1 ? HEAVY : 0);
    case U_CROSS: return b | (first ? EQUIP_CROSS : 0) | (t == TURN_TICKS + 1 ? ATTACK : 0);
    case U_ORTHO: return b | (first ? EQUIP_ORTHO : 0) | (t == TURN_TICKS + 1 ? ATTACK : 0);
    case U_ZONE: return b | (first ? EQUIP_ZONE : 0) | (t == TURN_TICKS + 1 ? ATTACK : 0);
    case U_LIFT:
      if (first)
        for (int k = 0; k < TP_KINDS; k++)
          if (m.tp_seen_owned(p)[k] > m.tp_seen_stock(p)[k]) b |= EQUIP_CROSS << k;
      return b | (t == TURN_TICKS + 1 && m.item(p) >= CROSS ? HEAVY : 0);
    case U_SLIDE: return b | (t < TURN_TICKS ? SLIDE : 0);
  }
  if (c.use >= U_BUY && c.use <= U_BUY_LAST && first) b |= (i64)1 << (BUY_SHIFT + c.use - U_BUY);
  return b;
}

// The same key presses for a match played elsewhere (the real game), all at once: whatever a key does
// along the way is not in m yet, so what the later keys count on is put there for the moment.
void bot_keys(M m, int p, const Choice& c, int prev, i64 bits[DECISION], double dyaw[DECISION], double dpitch[DECISION]) {
  const i64 held = m.item(p);
  for (int t = 0; t < DECISION; t++) {
    if (c.use == U_LIFT && t == 1) m.item(p) = CROSS;
    bits[t] = press(m, p, c, prev, t);
    dyaw[t] = t < TURN_TICKS ? c.dyaw / TURN_TICKS : 0;
    dpitch[t] = t < TURN_TICKS ? c.dpitch / TURN_TICKS : 0;
  }
  m.item(p) = held;
}

void bot_play(M m, const Choice c[2], int prev[2]) {
  for (int t = 0; t < DECISION; t++) {
    i64 bits[2];
    double dy[2] = {0, 0}, dp[2] = {0, 0};
    for (int p = 0; p < 2; p++) {
      bits[p] = press(m, p, c[p], prev[p], t);
      if (t < TURN_TICKS) dy[p] = c[p].dyaw / TURN_TICKS, dp[p] = c[p].dpitch / TURN_TICKS;
    }
    match_step(m, bits, dy, dp);
    run_timers(m);
  }
  for (int p = 0; p < 2; p++) prev[p] = c[p].use;
}

}  // namespace irr
