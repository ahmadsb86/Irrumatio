// The free bot (rl/free/): no macro options and no bridge. Every decision
// (DECISION_TICKS ticks) the policy picks, all at once, from small heads:
//   move   keep going, stop, go to a new cell (dx, dz, dy heads), jump
//   look   turn the view by a yaw and a pitch step (the "mouse")
//   act    nothing, light / heavy swing, build, start a bat / smoke / impulse
//          throw (hold), drop a smoke, release the throw held
//   build  floor or ramp-up, ahead / left / right of where the body faces
// A target cell is reached by walking the walk graph (fb_nav.cpp); a build
// aims at its cell by itself (like a quick flick); every other look is the
// policy's own turning. Rewards are per-term counts (fb_env.cpp), weighted in
// Python by the training phase.
//
// Coordinates the policy sees are mirrored for player 1 (x -> LAST - x,
// z -> -z, a 180 degree turn), so both sides play "toward +x".
#pragma once
#include "../irr.h"

namespace irr {
namespace fb {

constexpr double PI = 3.14159265358979323846;
constexpr int DECISION_TICKS = 18;  // about 0.11 s
constexpr int LAST = LINE_LENGTH - 1;

// --- heads ---------------------------------------------------------------------------
constexpr int MV_KEEP = 0, MV_STOP = 1, MV_GOTO = 2, MV_JUMP = 3, N_MOVE = 4;
constexpr int TDX0 = -4, N_TDX = 13, TDZ0 = -5, N_TDZ = 11, TDY0 = -2, N_TDY = 6;
constexpr int N_YAW = 11, N_PITCH = 9;
constexpr float YAW_DEG[N_YAW] = {0, 5, -5, 10, -10, 20, -20, 45, -45, 90, -90};
constexpr float PITCH_DEG[N_PITCH] = {0, 5, -5, 10, -10, 20, -20, 40, -40};
enum { A_NONE, A_LIGHT, A_HEAVY, A_BUILD, A_BAT, A_SMOKE, A_DROP, A_IMPULSE, A_RELEASE, N_ACT };
constexpr int N_BUILD = 6;  // kind * 3 + side (0 ahead, 1 left, 2 right); kind 0 floor, 1 ramp up
constexpr int N_HEADS = 8;
constexpr int HEAD_N[N_HEADS] = {N_MOVE, N_TDX, N_TDZ, N_TDY, N_YAW, N_PITCH, N_ACT, N_BUILD};
constexpr int MASK_SIZE = N_MOVE + N_TDX + N_TDZ + N_TDY + N_YAW + N_PITCH + N_ACT + N_BUILD;  // 69
constexpr int H_MOVE = 0, H_DX = 1, H_DZ = 2, H_DY = 3, H_YAW = 4, H_PITCH = 5, H_ACT = 6, H_BUILD = 7;

// --- walk graph window (fb_nav.cpp) ----------------------------------------------------
constexpr int WX = 9, WY = 4, WZ = 6;  // half sizes around the cell under the feet
constexpr int NX = 2 * WX + 1, NY = 2 * WY + 1, NZ = 2 * WZ + 1;
constexpr int NW = NX * NY * NZ;  // 2223
constexpr int FAR = 255, STEPS = 40;
constexpr u8 G_FLOOR = 1, G_RAMP0 = 2, G_RAMPS = 2 | 4 | 8 | 16, G_ANY = G_FLOOR | G_RAMPS, G_NODE = 32;

// --- observation (fb_obs.cpp) ----------------------------------------------------------
constexpr int FLAT = 72;
// Local grid around the cell under my feet, mirrored: x -4..+8, y -3..+3, z -5..+5.
constexpr int LX0 = -4, LXN = 13, LY0 = -3, LYN = 7, LZ0 = -5, LZN = 11;
constexpr int LCELLS = LXN * LYN * LZN;  // 1001
// floor, ramp toward +x/-x/+z/-z (mirrored), mine, theirs, damaged, smoke, reachable, opponent
constexpr int LCH = 11, LOCAL = LCH * LCELLS;
// Whole-arena columns, mirrored: x -2..25, z -6..+6.
constexpr int AX0 = -2, AXN = 28, AZ0 = -6, AZN = 13, ACELLS = AXN * AZN;
// my top height, their top height, has mine, has theirs, me, opponent
constexpr int ACH = 6, ARENA = ACH * ACELLS;

// --- reward terms (fb_env.cpp); Python weights them by phase ----------------------------
enum {
  T_ADVANCE, T_PUSH, T_BUILT_USED, T_UTILITY, T_SMOKE_SIGHT,  // shaping
  T_HIT, T_STUN, T_KO, T_SUICIDE, T_BAT_HIT,                    // combat
  T_POINT,                                                      // score
  T_WIN,                                                        // win
  S_BUILDS, S_RAMPS, S_BREAKS, S_ABS_Z, S_HEIGHT,               // stats only
  N_TERMS
};
constexpr int REWARD_TERMS = T_WIN + 1;

// Per-row state (row = e * 2 + p).
struct Row {
  // the plan of this decision
  i64 tgt[3] = {0, 0, 0};   // target cell (world), when has_tgt
  u8 has_tgt = 0;
  u8 jump = 0;
  int act = A_NONE, build = 0;
  float yaw_left = 0, pitch_left = 0;  // turning still to do this decision
  u8 built = 0;
  float build_pt[3] = {0, 0, 0};
  i64 build_cell[3] = {0, 0, 0};
  // the walk graph of this decision
  i64 origin[3] = {0, 0, 0};
  u8 g[NW];
  u8 to_goal[NW];  // steps to the goal node (FAR: none)
  u8 from_me[NW];  // steps from my node
  int goal = -1;   // window index of the node walked to (the target or the nearest to it)
  u8 goal_is_tgt = 0;
  float waypoint[3] = {0, 0, 0};
  // rewards
  float phi = 0;               // advance potential at the decision start
  u8 utility_used[3] = {0, 0, 0};  // smoke, impulse, bat throw: tried this life
  int built_used = 0;          // built-piece bonuses this point
  u8 stood[MAX_SLOTS];         // stood on this piece (by slot) already
  i64 seen_seq[MAX_SLOTS];
  double smoke_until = -1;     // my smoke may be hiding me until this time
  u8 smoke_paid = 0;
  i64 last_hit_tick = -1000000;  // when the opponent last hit me
};

struct Env {
  i64 ticks = 0;        // ticks into the current game
  i64 clock = 0;        // ticks since the batch started
  uint64_t rng = 1;
};

struct Config {
  int target_points = 1;       // first to N wins the game
  double max_seconds = 30.0;   // then a draw
  double random_start = 0.3;   // share of games starting with random pieces
};

struct FB {
  int E = 0;
  Config cfg;
  Row* rows = nullptr;  // E * 2
  Env* envs = nullptr;  // E
};

// --- fb_nav.cpp ----------------------------------------------------------------------
inline int wi(int x, int y, int z) { return (x * NY + y) * NZ + z; }
void feet_cell(const float* pos, i64 out[3]);
void nav_build(M m, Row& r, int p);
bool nav_index(const Row& r, const i64* cell, int idx[3]);
bool nav_node_of(const Row& r, const float* pos, int idx[3]);
void nav_dist(const Row& r, int start, bool forward, u8* dist);
int nav_neighbours(const Row& r, int u, int* out);
void nav_centre(const Row& r, int u, float out[3]);
void nav_plan(M m, Row& r, int p);  // to_goal / from_me / goal for r.tgt

// --- fb_pilot.cpp --------------------------------------------------------------------
void pilot_begin(M m, Row& r, int p, const int* a);
void pilot_tick(M m, Row& r, int p, int k, i64* bits, double* dyaw, double* dpitch);
void build_target(M m, int p, int build, i64 cell[3], float pt[3]);

// --- fb_obs.cpp ----------------------------------------------------------------------
void observe(M m, FB& fb, int e, int p, float* flat, u8* local, u8* arena, u8* mask);

// --- fb_env.cpp ----------------------------------------------------------------------
void env_reset(M m, FB& fb, int e);
// One decision for match e: actions (2, N_HEADS); terms (2, N_TERMS) added to.
// Returns 0 (going on), 1 (game over), 2 (draw); winner 0/1 or -1.
int env_step(M m, FB& fb, int e, const int* actions, float* terms, int* winner);

inline float mirror_x(float x, int p) { return p == 0 ? x : (float)LAST - x; }
inline int sgn(int p) { return p == 0 ? 1 : -1; }
inline float wrapf(float a) {
  const float pi = (float)PI, tau = (float)(2 * PI);
  float m = std::fmod(a + pi, tau);
  if (m < 0) m += tau;
  return m - pi;
}

}  // namespace fb
}  // namespace irr
