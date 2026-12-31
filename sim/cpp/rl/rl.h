// The macro bot in C++ (rl/macro.py, macro_goals.py, nav.py, pilot.py, mobs.py,
// bots.py): per-row state (row b = e * 2 + p) in numpy buffers the Python side
// allocates (rl/nmenv.py), described by RL_FIELDS like irr.h's IRR_FIELDS.
//
// Floats follow the Python (torch float32): every value the Python keeps in a
// float32 tensor is a float here, each operation rounded to float; constants
// mixed into float32 ops are rounded to float first, as torch does.
// Transcendentals are computed in double and rounded (torch's SLEEF can differ
// by one ulp, see rl/test_native_macro.py).
#pragma once
#include "../irr.h"

namespace irr {
namespace rl {

// --- nav.py ---------------------------------------------------------------------
constexpr double PI = 3.14159265358979323846;
constexpr int HX = 6, HY = 3, HZ = 3;
constexpr int NX = 2 * HX + 1, NY = 2 * HY + 1, NZ = 2 * HZ + 1;
constexpr int NG = NX * NY * NZ;  // 637 window cells
constexpr int STEPS = 24;
constexpr int FAR = 255;
// Grid cell flags.
constexpr u8 G_FLOOR = 1;                 // a floor piece
constexpr u8 G_RAMP0 = 2;                 // ramp toward AXES[r]: G_RAMP0 << r
constexpr u8 G_RAMPS = 2 | 4 | 8 | 16;
constexpr u8 G_ANY = G_FLOOR | G_RAMPS;
constexpr u8 G_NODE = 32;                 // a floor a body can stand on (no ramp above)

// --- obs.py / options.py ----------------------------------------------------------
constexpr int GX = 9, GY = 5, GZ = 5, GX0 = -3, GY0 = -2, GZ0 = -2;
constexpr int CELLS = GX * GY * GZ;  // 225
constexpr int DECISION_TICKS = 18, REPEAT = 6;
constexpr int WAIT = 0, NUDGE = 1, GOTO = 19, SPOTS = 5, GOTO_N = CELLS * SPOTS;
constexpr int PUSH = GOTO + GOTO_N, CHASE = PUSH + 1, RETREAT = CHASE + 1, AROUND = RETREAT + 1;
constexpr int ATTACK_O = AROUND + 1, BREAK_O = ATTACK_O + 3, BUILD_O = BREAK_O + 3, SUICIDE = BUILD_O + 8;
constexpr int HEAVY_O = SUICIDE + 1, SMOKE_O = HEAVY_O + 1, SMOKE_AT = SMOKE_O + 1, IMPULSE_AT = SMOKE_AT + 1;
constexpr int COUNT = IMPULSE_AT + 1;
constexpr int NCAT = 15;
constexpr int CAT_WAIT = 0, CAT_NUDGE = 1, CAT_GOTO = 2, CAT_PUSH = 3, CAT_CHASE = 4, CAT_RETREAT = 5, CAT_AROUND = 6,
              CAT_ATTACK = 7, CAT_BREAK = 8, CAT_BUILD = 9, CAT_SUICIDE = 10, CAT_HEAVY = 11, CAT_SMOKE = 12,
              CAT_SMOKE_AT = 13, CAT_IMPULSE_AT = 14;
constexpr double SPOT_OFF = 0.3, OPP_NEAR = 2.5, THROW_PITCH = 0.5, THROW_MIN = 1.0, THROW_MAX = 3.2, THROW_DROP = 0.4;
constexpr int BREAK_SEARCH = 3;
constexpr int MAX_HOLD = DECISION_TICKS - 4;
constexpr int DIRS[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
// Goal slots: options with a fixed goal node (macro.Planner._goals).
constexpr int NGOAL = 19;
constexpr int GS_ATTACK = 0, GS_HEAVY = 3, GS_BREAK = 4, GS_BUILD = 7, GS_PUSH = 15;  // +k

// --- mobs.py ----------------------------------------------------------------------
constexpr int SELF_SIZE = 22, SELF_EXTRA = 9, OPP_SIZE = 21, BRIDGE_SIZE = 2 * LINE_LENGTH;
constexpr int FLAT_SIZE = SELF_SIZE + SELF_EXTRA + OPP_SIZE + 1 + BRIDGE_SIZE + NCAT;
constexpr int GRID_CH = 7, GRID_SIZE = GRID_CH * CELLS;
constexpr int AX0 = -2, AXN = 28, AZ0 = -4, AZN = 9, AY0 = -3, AYN = 8;
constexpr int ARENA_CELLS = AXN * AZN * AYN, ARENA_SIZE = ARENA_CELLS + AXN * AZN;
constexpr int OBS_SIZE = FLAT_SIZE + GRID_SIZE + ARENA_SIZE + COUNT;
constexpr int CLOUD_HALF_CELLS = 0, CLOUD_LAYERS = 1;

// Per row (shape after the (E, 2) axes). "b1" fields read as bool tensors.
#define RL_FIELDS(X)                                                            \
  X(gflags, u8, "u1", "637") X(origin, i64, "i8", "3") X(node, i64, "i8", "3") \
  X(on, u8, "b1", "") X(from_me, u8, "u1", "637") X(live, u8, "b1", "")        \
  X(opp_pos, float, "f4", "3") X(opp_yaw, float, "f4", "") X(opp_seen, u8, "b1", "") \
  X(opp_node, i64, "i8", "3") X(opp_on, u8, "b1", "")                           \
  X(goal, i64, "i8", "19,3") X(goal_ok, u8, "b1", "19")                         \
  X(break_cells, i64, "i8", "3,3") X(build_cells, i64, "i8", "8,3")             \
  X(build_points, float, "f4", "8,3") X(adv_act, i64, "i8", "4")                \
  X(adv_cell, i64, "i8", "4,3") X(chase_attack, u8, "b1", "")                   \
  X(edge_dir, float, "f4", "3") X(throw_hold, i64, "i8", "")                    \
  X(throw_pitch, float, "f4", "") X(throw_at, float, "f4", "3")                 \
  X(mask, u8, "b1", "1167") X(reach, u8, "b1", "225")                           \
  X(p_goal, i64, "i8", "3") X(p_offset, float, "f4", "3") X(p_walk, u8, "b1", "") \
  X(p_to_goal, u8, "u1", "637") X(p_aim, i64, "i8", "") X(p_point, float, "f4", "3") \
  X(p_press, i64, "i8", "") X(p_target, i64, "i8", "3") X(p_nudge, i64, "i8", "") \
  X(p_jump, u8, "b1", "") X(p_stop, u8, "b1", "") X(p_throw, i64, "i8", "")     \
  X(p_nudge_vec, float, "f4", "3") X(waypoint, float, "f4", "3")                \
  X(built, u8, "b1", "") X(pressed_at, i64, "i8", "") X(released, u8, "b1", "") \
  X(t_bits, i64, "i8", "") X(t_dyaw, float, "f4", "") X(t_dpitch, float, "f4", "")

struct RL {
#define RL_DECL(name, T, dt, shape) T* name = nullptr;
  RL_FIELDS(RL_DECL)
#undef RL_DECL
};

// One row's view.
struct R {
  RL* r;
  int b;  // e * 2 + p
  u8* g() const { return r->gflags + (i64)b * NG; }
  i64* origin() const { return r->origin + b * 3; }
  i64* node() const { return r->node + b * 3; }
  u8& on() const { return r->on[b]; }
  u8* from_me() const { return r->from_me + (i64)b * NG; }
  u8& live() const { return r->live[b]; }
  float* opp_pos() const { return r->opp_pos + b * 3; }
  float& opp_yaw() const { return r->opp_yaw[b]; }
  u8& opp_seen() const { return r->opp_seen[b]; }
  i64* opp_node() const { return r->opp_node + b * 3; }
  u8& opp_on() const { return r->opp_on[b]; }
  i64* goal(int k) const { return r->goal + (b * NGOAL + k) * 3; }
  u8& goal_ok(int k) const { return r->goal_ok[b * NGOAL + k]; }
  i64* break_cell(int k) const { return r->break_cells + (b * 3 + k) * 3; }
  i64* build_cell(int k) const { return r->build_cells + (b * 8 + k) * 3; }
  float* build_point(int k) const { return r->build_points + (b * 8 + k) * 3; }
  i64& adv_act(int k) const { return r->adv_act[b * 4 + k]; }
  i64* adv_cell(int k) const { return r->adv_cell + (b * 4 + k) * 3; }
  u8& chase_attack() const { return r->chase_attack[b]; }
  float* edge_dir() const { return r->edge_dir + b * 3; }
  i64& throw_hold() const { return r->throw_hold[b]; }
  float& throw_pitch() const { return r->throw_pitch[b]; }
  float* throw_at() const { return r->throw_at + b * 3; }
  u8* mask() const { return r->mask + (i64)b * COUNT; }
  u8* reach() const { return r->reach + b * CELLS; }
  i64* p_goal() const { return r->p_goal + b * 3; }
  float* p_offset() const { return r->p_offset + b * 3; }
  u8& p_walk() const { return r->p_walk[b]; }
  u8* p_to_goal() const { return r->p_to_goal + (i64)b * NG; }
  i64& p_aim() const { return r->p_aim[b]; }
  float* p_point() const { return r->p_point + b * 3; }
  i64& p_press() const { return r->p_press[b]; }
  i64* p_target() const { return r->p_target + b * 3; }
  i64& p_nudge() const { return r->p_nudge[b]; }
  u8& p_jump() const { return r->p_jump[b]; }
  u8& p_stop() const { return r->p_stop[b]; }
  i64& p_throw() const { return r->p_throw[b]; }
  float* p_nudge_vec() const { return r->p_nudge_vec + b * 3; }
  float* waypoint() const { return r->waypoint + b * 3; }
  u8& built() const { return r->built[b]; }
  i64& pressed_at() const { return r->pressed_at[b]; }
  u8& released() const { return r->released[b]; }
};

// --- float helpers (torch float32 semantics) ----------------------------------------
static inline float fsin(float x) { return (float)std::sin((double)x); }
static inline float fcos(float x) { return (float)std::cos((double)x); }
static inline float fatan2(float y, float x) { return (float)std::atan2((double)y, (double)x); }
static inline float fatan(float x) { return (float)std::atan((double)x); }
static inline float fnorm3(const float* v) { return std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); }
static inline float fnorm2(float a, float b) { return std::sqrt(a * a + b * b); }
static inline float fclamp(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
static inline float fwrap(float a) {  // torch.remainder(a + pi, 2 pi) - pi
  const float pi = (float)PI, tau = (float)(2 * PI);
  float x = a + pi;
  float m = std::fmod(x, tau);
  if (m != 0 && (m < 0) != (tau < 0)) m = m + tau;
  return m - pi;
}
static inline i64 rint64(float v) { return (i64)std::nearbyint(v); }  // torch.round: half to even
// The macro bot still plans with the old price per layer (rl/macro.py).
static inline i64 cost_of(i64 y) {
  const i64 LAYERS_PER_COST = 2;
  i64 layer = y - LINE_Y;
  i64 q = layer >= 0 ? layer / LAYERS_PER_COST : -((-layer + LAYERS_PER_COST - 1) / LAYERS_PER_COST);
  return (q < 0 ? 0 : q) + 1;
}
static inline bool spawn_cell(const i64* c) {
  return c[1] == LINE_Y && c[2] == 0 && (c[0] == 0 || c[0] == LINE_LENGTH - 1);
}
static inline int sgn(int p) { return p == 0 ? 1 : -1; }
static inline int category(i64 o) {
  static const int starts[NCAT] = {WAIT, NUDGE, GOTO, PUSH, CHASE, RETREAT, AROUND, ATTACK_O, BREAK_O, BUILD_O,
                                   SUICIDE, HEAVY_O, SMOKE_O, SMOKE_AT, IMPULSE_AT};
  int c = 0;
  for (int i = 1; i < NCAT; i++)
    if (o >= starts[i]) c = i;
  return c;
}
// combat.camera_pos / body.shape_offset as the Python computes them (float32).
void py_camera_pos(const float* pos, float yaw, float out[3]);
void py_target_center(const float* pos, float yaw, float out[3]);

// --- grid.cpp: nav.py ----------------------------------------------------------------
static inline int gi(int x, int y, int z) { return (x * NY + y) * NZ + z; }
void base_cell(const float* pos, i64 out[3]);
void grid_build(M m, R r, int p);
// Window index (clamped) of a world cell; returns whether it is inside.
bool grid_index(R r, const i64* cell, int idx[3]);
bool node_of(R r, const float* pos, int idx[3]);
// BFS step counts (FAR = none) from `start` (forward) or to it (backward).
void distances(R r, int start, bool valid, bool forward, u8* dist);
// Forward neighbours of node u; returns how many (out up to 32).
int neighbours(R r, int u, int* out);
void centre(R r, const int idx[3], float out[3]);

// --- planner (observe.cpp, goals.cpp, plan.cpp) --------------------------------------
int goal_option(int slot);
void grid_to_window(int p, int k, int out[3]);
void planner_observe(M m, R r, int p);
void goals_break(M m, R r, int p);
void goals_build(M m, R r, int p);
void goals_advance(M m, R r, int p);
void plan(M m, R r, int p, i64 option);

// --- pilot.cpp -----------------------------------------------------------------------
void pilot_start(R r);
void pilot_tick(M m, R r, int p, int k, i64* bits, float* dyaw, float* dpitch);

// --- mobs.cpp ------------------------------------------------------------------------
void mobs_observe(M m, R r, int p, float round_frac, i64 last_option, float* out);

// --- bots.cpp: rl/bots.py old-style scripted players, spaces.Decoder ---------------
void bot_act(M m, int kind, int p, i64 a[5]);
void decode(const i64 a[5], bool first, i64* bits, float* dyaw, float* dpitch);

}  // namespace rl
}  // namespace irr
