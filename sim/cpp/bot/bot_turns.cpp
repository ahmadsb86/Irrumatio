// The bridge to the turn-based game (bot/turns): a real match as a board of it, and one of its
// moves as the keys that carry it out here. Its X is this game's z + 6, its Z this game's x.
#include <cmath>
#include <cstdint>
#include <cstring>

#include "bot.h"

#pragma GCC diagnostic ignored "-Wmisleading-indentation"
#pragma GCC diagnostic ignored "-Wunused-function"
namespace turns {
#include "../../../bot/turns/core/rules.h"
}  // namespace turns

namespace irr {

constexpr double TURN_PAIR = 0.36;  // seconds both players' turns last

static i64 world_x(int Z) { return Z; }
static i64 world_z(int X) { return X - CX; }

// Where a body stands on the board: the piece under it, or next to it while it is in the air.
static bool stands(M m, int p, const turns::S& s, int* X, int* Z) {
  if (m.respawn_left(p) > 0 || m.pending(p)) {
    *X = CX, *Z = turns::homeZ(p);
    return true;
  }
  const float* at = m.pos(p);
  const double x = at[2] + CX, z = at[0], high = 2 * (at[1] - FEET - LINE_Y);  // half levels
  const int cx = (int)lround(x), cz = (int)lround(z);
  double best = 1e9;
  for (int i = -1; i <= 1; i++)
    for (int k = -1; k <= 1; k++) {
      const int c = turns::at(s, cx + i, cz + k);
      if (!c || turns::mid(c) > high + 1.3) continue;
      const double ax = x + 0.12 * m.vel(p)[2], az = z + 0.12 * m.vel(p)[0];
      const double d = hypot(ax - (cx + i), az - (cz + k)) + (i || k ? 0.35 : 0) + 0.1 * fabs(turns::mid(c) - high);
      if (d < best) best = d, *X = cx + i, *Z = cz + k;
    }
  return best < 1.7;
}

// The match as a board with `turn` to move; false when it has none (someone far out over the void).
static bool board(M m, int turn, turns::S* out) {
  turns::S& s = *out;
  memset(&s, 0, sizeof(s));
  s.set[turns::V_BUILDS] = 2, s.set[turns::V_FLY] = 3, s.set[turns::V_UP] = 2, s.set[turns::V_LEVELS] = 4;  // the base game
  for (int i = 0; i < m.b->P; i++) {
    if (m.kind(i) == EMPTY) continue;
    const i64* c = m.cell(i);
    const int X = (int)c[2] + CX, Z = (int)c[0], y = (int)c[1] - LINE_Y;
    if (!turns::in(X, Z) || y < 0 || y > BUILD_LEVELS) continue;
    static const int way[4] = {2, 3, 0, 1};  // +x -x +z -z of this game on the board
    if (m.kind(i) == RAMP && y < 1) continue;
    s.c[Z * W + X] = (u8)(m.kind(i) == FLOOR ? FL(y) : RA(y, way[m.rdir(i)]));
    s.own[Z * W + X] = (u8)m.owner(i);
  }
  for (int p = 0; p < 2; p++) {
    int X = CX, Z = turns::homeZ(p);
    if (!stands(m, p, s, &X, &Z)) return false;
    s.x[p] = (u8)X, s.z[p] = (u8)Z;
    const bool dead = m.respawn_left(p) > 0 || m.pending(p);
    // What counts is how many hits are left: here 3 kill, there 5, and the teacher (three.pt) begins every life at 2.
    const int left = dead ? 3 : (int)ceil(m.health(p) / HIT_DAMAGE - 1e-6);
    s.hurt[p] = (u8)(HITS - (left < 1 ? 1 : (left > 3 ? 3 : left)));
    s.stun[p] = !dead && m.stun_left(p) > 0.1;
    const int rest = dead || m.can_attack(p) ? 0 : (int)ceil(m.cooldown(p) / TURN_PAIR);
    s.rest[p] = (u8)(rest > REST ? REST : (rest < 0 ? 0 : rest));
    s.safe[p] = dead || m.protect(p) > 0;
    s.face[p] = p ? 3 : 2;
    s.score[p] = (u8)(m.points(p) > CAPTURES_TO_WIN - 3 ? m.points(p) - (CAPTURES_TO_WIN - 3) : 0);  // first to 3 there
    const int f = (int)m.flag_state(p);
    s.fs[p] = (u8)f;
    s.fx[p] = CX, s.fz[p] = (u8)turns::homeZ(p);
    if (f == FLAG_DROPPED) {
      const int fx = (int)lround(m.flag_pos(p * 3 + 2)) + CX, fz = (int)lround(m.flag_pos(p * 3));
      if (!turns::in(fx, fz)) return false;
      s.fx[p] = (u8)fx, s.fz[p] = (u8)fz;
      const double left = m.flag_left(p) * 2 / TURN_PAIR;
      s.ft[p] = (u8)(left < 1 ? 1 : (left > FLAG_BACK ? FLAG_BACK : left));
    }
  }
  s.turn = (u8)turn;
  s.win = 2;
  const int minute = (int)(m.match_time() / BUILD_PRICE_STEP);
  const i64 can = m.bricks(turn) / BUILD_PRICES[minute > 11 ? 11 : minute];
  s.builds = (u8)(can > 2 ? 2 : can);
  const double t = m.match_time() * 2 / TURN_PAIR;
  s.t = (turns::u16)(t > 60000 ? 60000 : t);
  for (int p = 0; p < 2; p++)
    for (int i = 0; i < 2; i++) s.px[p][i] = s.pz[p][i] = 255;
  return true;
}

struct Spot3 {
  double x, y, z;
};

static void look_at(M m, int p, const Spot3& t, Choice* c) {
  double eye[3];
  cam_pos(m, p, eye);
  const double dx = t.x - eye[0], dy = t.y - eye[1], dz = t.z - eye[2];
  c->dyaw = wrap(atan2(-dx, -dz) - m.yaw(p));
  c->dpitch = atan2(dy, hypot(dx, dz)) - m.pitch(p);
}

// Looks straight along the grid, which is easier to learn from than a slightly different angle every time.
static void look_along(M m, int p, double dx, double dz, Choice* c) {
  const double yaw = fabs(dx) >= fabs(dz) ? (dx > 0 ? -PI / 2 : PI / 2) : (dz > 0 ? PI : 0);
  c->dyaw = wrap(yaw - m.yaw(p));
}

// The step keys that bring it toward (x, z) while it looks along yaw.
static void step_to(M m, int p, double x, double z, double yaw, Choice* c) {
  // Where it will be when it has stopped, so it doesn't swing around the place.
  const double dx = x - m.pos(p)[0] - 0.05 * m.vel(p)[0], dz = z - m.pos(p)[2] - 0.05 * m.vel(p)[2];
  if (hypot(dx, dz) < 0.12) return;
  const double a = wrap(atan2(-dx, -dz) - yaw);  // + is left
  const int k = (int)lround(a / (PI / 4)) & 7;
  static const i64 ways[8] = {FORWARD, FORWARD | LEFT, LEFT, BACK | LEFT, BACK, BACK | RIGHT, RIGHT, FORWARD | RIGHT};
  c->move = ways[k];
}

// The keys for move `a` of the turn-based game (in p's own view) right now. Asked again at every
// choice, it walks on, turns further or builds the next piece.
static bool carry_out(M m, int p, const turns::S& s, int a, int32_t* out) {
  Choice c;
  const int q = 1 - p;
  const Spot3 foe{m.pos(q)[0], m.pos(q)[1] - 0.05, m.pos(q)[2]};
  const double hx = world_x(s.z[p]), hz = world_z(s.x[p]);  // the middle of its square
  a = turns::turned(a, p);
  double tx = hx, tz = hz;
  bool exact = false;
  if (a < 8) {
    const int X = s.x[p] + turns::DX(a), Z = s.z[p] + turns::DZ(a);
    tx = world_x(Z), tz = world_z(X);
    const int to = turns::at(s, X, Z), from = s.c[s.z[p] * W + s.x[p]];
    look_at(m, p, {tx, m.pos(p)[1] - 0.25, tz}, &c);
    look_along(m, p, turns::DZ(a), turns::DX(a), &c);
    c.jump = to && turns::edge(to, turns::opp(a)) > turns::edge(from, a);
  } else if (a == STAY) {
    look_at(m, p, foe, &c);
  } else if (a == HIT) {
    look_at(m, p, foe, &c);
    c.use = m.can_attack(p) ? U_HEAVY : U_NONE;
    exact = true;
    const int fx = (int)lround(foe.z) + CX, fz = (int)lround(foe.x);
    if (turns::at(s, fx, fz) && hypot(foe.x - m.pos(p)[0], foe.z - m.pos(p)[2]) > 0.7) tx = foe.x, tz = foe.z;
  } else if (a < FLOORS) {
    const int d = a - BREAK, X = s.x[p] + turns::DX(d), Z = s.z[p] + turns::DZ(d);
    look_at(m, p, {(double)world_x(Z), LINE_Y + 0.5 * turns::mid(turns::at(s, X, Z)), (double)world_z(X)}, &c);
    c.use = m.can_attack(p) ? U_HEAVY : U_NONE;
    exact = true;
  } else if (a < GO) {
    int X, Z;
    const int piece = turns::pieceOf(s, p, a, X, Z);
    if (!piece) return false;
    const double px = world_x(Z), pz = world_z(X), top = LINE_Y + turns::lev(piece);
    double eye[3];
    cam_pos(m, p, eye);
    const bool ramp = !turns::isFloor(piece);
    const int f = ramp ? turns::rdir(piece) : 0;
    const double fx = ramp ? turns::DZ(f) : 0, fz = ramp ? turns::DX(f) : 0;  // the way it rises
    // A place on the new piece it can aim at: in reach, near the middle and, for a ramp, looking the way it rises.
    double best = 1e9;
    Spot3 aim{px, top, pz};
    for (int i = -2; i <= 2; i++)
      for (int k = -2; k <= 2; k++) {
        const double ax = px + 0.2 * i, az = pz + 0.2 * k;
        const double ay = ramp ? top - 0.5 + (ax - px) * fx + (az - pz) * fz : top;
        const double dx = ax - eye[0], dz = az - eye[2];
        double v = 0.15 * (abs(i) + abs(k));
        if (ramp) {
          const double along = dx * fx + dz * fz, side = fabs(dx * fz) + fabs(dz * fx);
          if (along < side * 1.15 + 0.02) v += 5 + side - along;
        }
        const double far_ = sqrt(dx * dx + dz * dz + (ay - eye[1]) * (ay - eye[1]));
        if (far_ > BUILD_REACH - 0.06) v += 4 * (far_ - BUILD_REACH + 0.06) + 0.5;
        if (v < best) best = v, aim = {ax, ay, az};
      }
    look_at(m, p, aim, &c);
    if ((ramp ? fx == px - hx && fz == pz - hz : fabs(px - hx) + fabs(pz - hz) < 1.5) &&
        (px != hx ? fabs(m.pos(p)[2] - hz) : fabs(m.pos(p)[0] - hx)) < 0.3)
      look_along(m, p, px - hx, pz - hz, &c);
    c.use = ramp ? U_RAMP : U_FLOOR;
    exact = true;
    const double gx = px - hx, gz = pz - hz, g = hypot(gx, gz);
    tx += 0.33 * gx / g, tz += 0.33 * gz / g;  // on toward it meanwhile, but not over the edge
  } else {
    return false;
  }
  const double want_yaw = c.dyaw;
  bot_encode(m, p, c, out);
  Choice did;
  bot_decode(m, p, out, &did);
  if (exact && fabs(wrap(did.dyaw - want_yaw)) > 0.16) out[3] = U_NONE;  // turn first
  c.move = 0;
  step_to(m, p, tx, tz, m.yaw(p) + did.dyaw, &c);
  c.dyaw = did.dyaw, c.dpitch = did.dpitch;
  const int use = out[3];
  bot_encode(m, p, c, out);
  out[3] = use;
  return true;
}

}  // namespace irr

using namespace irr;
#define API extern "C" __declspec(dllexport)

API int turns_size() { return (int)sizeof(turns::S); }

// Every match as a board for each player, as if it were that one's turn: out (E, 2, size), ok (E, 2).
API void turns_boards(Batch* b, u8* out, u8* ok) {
#pragma omp parallel for schedule(static, 32)
  for (int e = 0; e < b->E; e++) {
    turns::S* s = (turns::S*)(out + (size_t)e * 2 * sizeof(turns::S));
    ok[e * 2] = ok[e * 2 + 1] = board(M{b, e}, 0, s);
    if (ok[e * 2]) {
      board(M{b, e}, 1, s + 1);
    } else {  // any board at all, so nothing downstream trips
      M m{b, e};
      for (int p = 0; p < 2; p++) {
        memset(s + p, 0, sizeof(turns::S));
        s[p].set[turns::V_BUILDS] = 2, s[p].set[turns::V_FLY] = 3, s[p].set[turns::V_UP] = 2, s[p].set[turns::V_LEVELS] = 4;
        turns::init(s[p], 0);
        s[p].turn = (u8)p;
      }
      (void)m;
    }
  }
}

// The keys for the moves the turn-based bot chose: act (E, 2), out (E, 2, HEADS), ok is cleared where there is nothing to press.
API void turns_keys(Batch* b, const u8* boards, const int32_t* act, int32_t* out, u8* ok) {
#pragma omp parallel for schedule(static, 32)
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) {
      M m{b, e};
      int32_t* o = out + ((size_t)e * 2 + p) * HEADS;
      const int32_t none[HEADS] = {0, 0, 0, 0, 0, 9};
      const bool can = ok[e * 2 + p] && act[e * 2 + p] >= 0 && m.respawn_left(p) <= 0 &&
                       carry_out(m, p, ((const turns::S*)boards)[e * 2 + p], act[e * 2 + p], o);
      if (!can) memcpy(o, none, sizeof(none)), ok[e * 2 + p] = 0;
    }
}
