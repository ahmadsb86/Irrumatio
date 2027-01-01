// The learning bot's side of a match: what it sees (bot_obs.cpp), what its choices press
// (bot_act.cpp), the scripted sparring partners (bot_script.cpp), where a practice match starts
// (bot_start.cpp) and the batch step with its rewards (bot_env.cpp). It only reads the sim's
// state and presses the keys a player has, except bot_start, which sets up positions.
#pragma once
#include "../irr.h"

namespace irr {

i64 tp_count(M m, int p, int kind, int state);  // hand.cpp

constexpr int DECISION = 11;    // ticks one choice lasts (15 a second)
constexpr int TURN_TICKS = 5;   // the look turns this long, then the click comes
constexpr double FEET = 0.3760095;
constexpr double PI = 3.14159265358979323846;

// The heads of a choice.
constexpr int HEADS = 6;  // move, jump, capture, use, yaw, pitch
constexpr int MOVES = 9, JUMPS = 2, USES = 22, YAWS = 24, PITCHES = 17;
enum Use {
  U_NONE, U_LIGHT, U_HEAVY, U_FLOOR, U_RAMP, U_BAT_CHARGE, U_SMOKE_CHARGE, U_IMPULSE_CHARGE, U_RELEASE, U_SMOKE_DROP,
  U_CROSS, U_ORTHO, U_ZONE, U_LIFT, U_SLIDE, U_BUY, U_BUY_LAST = U_BUY + GOODS - 1
};

// The world around the player: 9 x 9 cells on every level, one code a cell; and the whole
// arena in blocks 3 along and 2 across: own pieces, others, the top level.
constexpr int NEAR = 9, LEVELS = 5, GRID = NEAR * NEAR * LEVELS, CODES = 32;
constexpr int FAR_X = 16, FAR_Z = 12, FAR = FAR_X * FAR_Z * 3, FAR_X0 = -4, FAR_Z0 = -12, FAR_ALONG = 3;
constexpr double HALF_WAY = (LINE_LENGTH - 1) * 0.5;
constexpr int VEC_MAX = 420, AUX = 4, REWARDS = 3;

struct Choice {  // decoded
  i64 move = 0;
  bool jump = false, take = false;  // take: hold the key that captures a teleporter
  int use = U_NONE;
  double dyaw = 0, dpitch = 0;
};

struct Rng {
  uint64_t s;
  uint64_t next() {
    s ^= s << 13;
    s ^= s >> 7;
    s ^= s << 17;
    return s * 0x2545F4914F6CDD1DULL;
  }
  double u() { return (double)(next() >> 11) * (1.0 / 9007199254740992.0); }
  int n(int k) { return (int)(u() * k); }
  bool p(double chance) { return u() < chance; }
};

struct Script {  // a sparring partner's memory
  int style = 0, step = 0, stuck = 0;
  double lane = 0, last_x = 0, last_z = 0;
};

// Seen from player p's end: both ends look like the left one.
struct Side {
  int p;
  double x(double v) const { return p ? LINE_LENGTH - 1 - v : v; }
  double z(double v) const { return p ? -v : v; }
  double yaw(double v) const { return p ? v + PI : v; }
  int rdir(int r) const { return p ? r ^ 1 : r; }
};

// The capture of teleporters came later; until the sim has it, there is nothing to take.
#ifdef BOT_CAPTURE
bool can_take(M m, int p);
#else
inline bool can_take(M, int) { return false; }
constexpr i64 CAPTURE = 0;
#endif

inline int twin(int mint) { return mint == MINTS - 1 ? mint : mint ^ 1; }  // the same mint seen from the other end
double wrap(double a);
bool tp_linked(M m, int a, int b);                               // two placed teleporters of one side that connect
bool tp_has_link(M m, int i);
void flag_spot(M m, int f, const float* by, float out[3]);       // where flag f can be touched, nearest to `by`: at home, its row
int bot_vec(M m, int p, bool practice, int delay, float* out);   // returns how many numbers
void bot_grid(M m, int p, u8* near_, u8* far_);
void bot_mask(M m, int p, u8* out);                              // USES flags, then whether a teleporter is there to capture
void bot_decode(M m, int p, const int32_t* a, Choice* c);
void bot_encode(M m, int p, const Choice& c, int32_t* a);           // the nearest choice the heads can make
void bot_play(M m, const Choice c[2], int prev_use[2]);          // DECISION ticks
void bot_keys(M m, int p, const Choice& c, int prev, i64 bits[DECISION], double dyaw[DECISION], double dpitch[DECISION]);
void bot_script(M m, int p, Script* s, Rng* r, Choice* c);
constexpr int STYLES = 13;
void bot_start(M m, Rng* r, double near_home);

}  // namespace irr
