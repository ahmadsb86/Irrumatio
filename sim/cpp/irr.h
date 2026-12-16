// The compiled match simulator: shared state layout, constants and the
// functions each part of a tick provides. One match is stepped by one thread;
// every per-match array lives in numpy buffers the Python side allocates
// (sim/native.py), described by IRR_FIELDS so both sides agree on the layout.
//
// Floats follow Godot: Vector3 fields are float32 and GDScript locals are
// double, so code computes in double and rounds where the game stores into a
// Vector3 (f32()). Timers are double, like GDScript floats.
#pragma once
#include <cmath>
#include <cstdint>

namespace irr {

typedef int64_t i64;
typedef uint8_t u8;

static inline float f32(double v) { return (float)v; }

// --- constants (sim/config.py, each names its game file) -------------------
constexpr double TICKS_PER_SECOND = 165.0;
constexpr double DT = 1.0 / 165.0;
constexpr double RADIUS = 0.2;
constexpr double HALF_HEIGHT = 0.3;
constexpr double SHAPE_OFFSET[3] = {0.0, -0.0760095, -0.04222749};
constexpr double CAMERA_OFFSET[3] = {0.0, 0.112952545, -0.13091096};
constexpr double CAMERA_START_FOV = 100.0;
constexpr double GRAVITY = 15.0;
constexpr double SPEED = 2.8;
constexpr double JUMP_VELOCITY = 4.0;
constexpr double RESPAWN_Y = -10.0;
constexpr double AIR_WEIGHT = 25.0;
constexpr double GROUND_WEIGHT = 100.0;
constexpr double KNOCKBACK_TIME = 0.35;
constexpr double KNOCKBACK_CONTROL = 0.05;
constexpr double FOV_NORMAL = 90.0;
constexpr double FOV_MAX = 150.0;
constexpr double FOV_LERP_SPEED = 8.0;
constexpr double SLIDE_SPEED = 10.0;
constexpr double BHOP_BOOST_PER_HOP = 0.08;
constexpr int BHOP_MAX_HOPS = 10;
constexpr double BHOP_GROUND_WINDOW = 0.12;
constexpr double PITCH_LIMIT = 89.9 * 3.14159265358979323846 / 180.0;
constexpr double LIGHT_COOLDOWN = 0.4;
constexpr double HEAVY_COOLDOWN = 0.75;
constexpr double STUN_TIME = 0.5;
constexpr int BAT = 0, BUILD = 1, SMOKE = 2, IMPULSE = 3;
constexpr double MAX_CHARGE_TIME = 1.0;
constexpr double THROW_GRAVITY = 15.0;
constexpr double FORWARD_OFFSET = 0.3;
constexpr int SMOKE_PER_LIFE = 2;
constexpr double GRENADE_MIN_SPEED = 6.0;
constexpr double GRENADE_MAX_SPEED = 18.0;
constexpr double CLOUD_TIME = 8.0;
constexpr double CLOUD_SIZE = 1.5;
constexpr double FEET_BELOW_ORIGIN_ITEMS = 0.3;  // config.FEET_BELOW_ORIGIN (smoke drop)
constexpr double LAND_BACKOFF = 0.05;
constexpr double FLOOR_EPSILON = 0.01;
constexpr double MAX_FLIGHT_TIME = 6.0;
constexpr int IMPULSE_PER_LIFE = 2;
constexpr double IMPULSE_RADIUS = 1.0;
constexpr double IMPULSE_LIFT = 0.6;
constexpr double HIT_BOX_W = 0.44, HIT_BOX_H = 0.28;
constexpr int HIT_COLS = 11, HIT_ROWS = 7;
constexpr double HIT_RANGE = 1.5;
constexpr double KNOCKBACK_STRENGTH = 7.0;
constexpr double KNOCKBACK_LIFT = 0.5;
constexpr double SERVER_MAX_HIT_ANGLE = 75.0 * 3.14159265358979323846 / 180.0;
constexpr double SERVER_POINT_BLANK = 0.5;
constexpr double BREAK_RANGE = 1.8;
constexpr double CORE_BOTTOM = -0.3;
constexpr double CORE_TOP = 0.2;
constexpr double IMPULSE_STRENGTH = KNOCKBACK_STRENGTH * 2.0;
constexpr double MAX_HEALTH = 100.0;
constexpr double RESPAWN_DELAY = 3.0;
constexpr double HIT_DAMAGE = 20.0;
constexpr double KNOCKBACK_MAX_MULTIPLIER = 2.0;
constexpr double FALL_SLACK = 2.0;
constexpr double FALL_REPORT_INTERVAL = 0.25;
constexpr double RESPAWN_SYNC_GRACE = 0.5;
constexpr double SERVER_REACH = 4.5;
constexpr double BUILD_REACH_SLACK = 2.0;
constexpr double STAND_MIN = 0.2;
constexpr double STAND_MAX = 0.7;
constexpr double MAX_VERTICAL_SPEED = 0.5;
constexpr double BUILD_REACH = 1.5;
constexpr bool BUILD_NEEDS_GROUND = false;
constexpr double GROUND_TIME_TO_BUILD = 0.15;
constexpr int BUILD_POOL = 90;
constexpr int PLAYER_SHARE = BUILD_POOL / 2;
constexpr int LAYERS_PER_COST = 2;
constexpr double SNAP_DISTANCE = 0.6;
constexpr double NEAR_T = 0.5;
constexpr double TIE = 0.02;
constexpr double SIGHT_INSET = 0.05;
constexpr double PLACE_EPS = 0.001;
constexpr double FLOOR_THICKNESS = 0.1;
constexpr int LINE_LENGTH = 24;
constexpr int LINE_Y = -1;
// A free starting cell: the spawn floors, or the whole old line when Batch::line is on.
inline bool seed_cell(bool line, i64 x, i64 y, i64 z) {
  if (y != LINE_Y || z != 0) return false;
  return line ? (x >= 0 && x < LINE_LENGTH) : (x == 0 || x == LINE_LENGTH - 1);
}
constexpr double SPAWN_HEIGHT = 2.0;
constexpr double SPAWN_YAW[2] = {-3.14159265358979323846 / 2, 3.14159265358979323846 / 2};
constexpr int EMPTY = 0, FLOOR = 1, RAMP = 2;
constexpr int AXES[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
constexpr int CLOUDS = 8;
constexpr int SMOKE_G = 0, IMPULSE_G = 1;
constexpr double INF = HUGE_VAL;

// Action bits (ReplayClip): held 1..16, then pressed this tick.
constexpr i64 FORWARD = 1, BACK = 2, LEFT = 4, RIGHT = 8, JUMP = 16;
constexpr i64 ATTACK = 32, FLOOR_KEY = 64, RAMP_KEY = 128, EQUIP_BAT = 256, EQUIP_BUILD = 512;
constexpr i64 HEAVY = 1024, RELEASE = 2048, EQUIP_SMOKE = 4096, EQUIP_IMPULSE = 8192;
constexpr i64 BIT_THROW = 16384, BIT_THROW_RELEASE = 32768;  // F pressed / released (bat throw)

// Bat throw (player/bat_throw.gd, thrown_bat.gd, player_health.gd).
constexpr double BAT_MIN_SPEED = 9.0, BAT_MAX_SPEED = 27.0, BAT_GRAVITY = 15.0;
constexpr double BAT_ORIGIN_SLACK = 1.0, BAT_MAX_FLIGHT_TIME = 6.0;
constexpr double BAT_BODY_BOTTOM = -0.4, BAT_BODY_TOP = 0.25, BAT_HIT_RADIUS = 0.25;
constexpr double FIST_DAMAGE = 5.0;

// --- per-match state ---------------------------------------------------------
// X(name, C type, numpy dtype, shape after the match axis; P = piece slots).
// Same names as sim/match.py's Match (world fields: w_ + World's names).
#define IRR_FIELDS(X)                                    \
  X(pos, float, "f4", "2,3")                             \
  X(vel, float, "f4", "2,3")                             \
  X(yaw, float, "f4", "2")                               \
  X(pitch, float, "f4", "2")                             \
  X(on_floor, u8, "u1", "2")                             \
  X(respawn_left, double, "f8", "2")                     \
  X(kb_timer, double, "f8", "2")                         \
  X(knocked_back, u8, "u1", "2")                         \
  X(fov, float, "f4", "2")                               \
  X(health, float, "f4", "2")                            \
  X(points, i64, "i8", "2")                              \
  X(pending, u8, "u1", "2")                              \
  X(item, i64, "i8", "2")                                \
  X(last_build, i64, "i8", "2")                          \
  X(stun_left, double, "f8", "2")                        \
  X(stun_heavy, u8, "u1", "2")                           \
  X(smoke_left, i64, "i8", "2")                          \
  X(impulse_left, i64, "i8", "2")                        \
  X(charge_time, double, "f8", "2")                      \
  X(charge_item, i64, "i8", "2")                         \
  X(gren_pos, float, "f4", "2,2,3")                      \
  X(gren_vel, float, "f4", "2,2,3")                      \
  X(gren_age, double, "f8", "2,2")                       \
  X(gren_fly, u8, "u1", "2,2")                           \
  X(gren_fresh, u8, "u1", "2,2")                         \
  X(cloud_base, i64, "i8", "8,3")                        \
  X(cloud_age, double, "f8", "8")                        \
  X(cloud_on, u8, "u1", "8")                             \
  X(can_attack, u8, "u1", "2")                           \
  X(cooldown, double, "f8", "2")                         \
  X(respawn_timer, double, "f8", "2")                    \
  X(grace_timer, double, "f8", "2")                      \
  X(grounded, double, "f8", "2")                         \
  X(fall_timer, double, "f8", "2")                       \
  X(sync_pos, float, "f4", "2,3")                        \
  X(sync_vel, float, "f4", "2,3")                        \
  X(hits, i64, "i8", "2")                                \
  X(slams, i64, "i8", "2")                               \
  X(deaths, i64, "i8", "2")                              \
  X(falls, i64, "i8", "2")                               \
  X(near_overflow, i64, "i8", "2")                       \
  X(bhop_count, i64, "i8", "2")                          \
  X(time_on_ground, double, "f8", "2")                   \
  X(prev_h_speed, double, "f8", "2")                     \
  X(basis, float, "f4", "2,8")                           \
  X(basis_yaw, float, "f4", "2")                         \
  X(mem_pos, float, "f4", "2,3")                         \
  X(mem_vel, float, "f4", "2,3")                         \
  X(mem_yaw, float, "f4", "2")                           \
  X(mem_age, float, "f4", "2")                           \
  X(mem_seen, u8, "u1", "2")                             \
  X(w_cell, i64, "i8", "P,3")                            \
  X(w_kind, i64, "i8", "P")                              \
  X(w_rdir, i64, "i8", "P")                              \
  X(w_owner, i64, "i8", "P")                             \
  X(w_seq, i64, "i8", "P")                               \
  X(w_damaged, u8, "u1", "P")                            \
  X(w_quota, i64, "i8", "2")                             \
  /* --- bat throw --- */                                \
  X(has_bat, u8, "u1", "2")                              \
  X(bat_fly, u8, "u1", "2")                              \
  X(bat_fresh, u8, "u1", "2")                            \
  X(bat_pos, float, "f4", "2,3")                         \
  X(bat_vel, float, "f4", "2,3")                         \
  X(bat_age, double, "f8", "2")


constexpr int MAX_SLOTS = 256;
constexpr int HASH_SIZE = 512;  // per-match open-addressing cell -> slot index

struct Batch {
  int E = 0;  // matches
  int P = 0;  // piece slots per match
  bool bhop = false;  // bunny-hop chain (off in replays, like ReplayDriver)
  bool line = false;  // start with the old line of floors between the spawns (replays, old tests)
#define IRR_DECL(name, T, dt, shape) T* name = nullptr;
  IRR_FIELDS(IRR_DECL)
#undef IRR_DECL
  // Private: per-match cell index and registry order caches.
  int16_t* hash = nullptr;      // E * HASH_SIZE, -1 empty
  int16_t* order = nullptr;     // E * P slots in registry order
  int16_t* order_n = nullptr;   // E: pieces in `order`
  u8* order_ok = nullptr;       // E: order cache valid
};

// One match of a batch: field accessors by player / slot.
struct M {
  Batch* b;
  int e;
  float* pos(int p) const { return b->pos + (e * 2 + p) * 3; }
  float* vel(int p) const { return b->vel + (e * 2 + p) * 3; }
  float* sync_pos(int p) const { return b->sync_pos + (e * 2 + p) * 3; }
  float* sync_vel(int p) const { return b->sync_vel + (e * 2 + p) * 3; }
  // The body's accumulated yaw rotation (Node3D.rotate_y): rows[0][0], [0][2], [2][0], [2][2],
  // then Node3D's stored scale x, z and whether the basis changed since (euler dirty).
  float* basis(int p) const { return b->basis + (e * 2 + p) * 8; }
  float* mem_pos(int p) const { return b->mem_pos + (e * 2 + p) * 3; }
  float* mem_vel(int p) const { return b->mem_vel + (e * 2 + p) * 3; }
  float* gren_pos(int p, int g) const { return b->gren_pos + ((e * 2 + p) * 2 + g) * 3; }
  float* gren_vel(int p, int g) const { return b->gren_vel + ((e * 2 + p) * 2 + g) * 3; }
  double& gren_age(int p, int g) const { return b->gren_age[(e * 2 + p) * 2 + g]; }
  u8& gren_fly(int p, int g) const { return b->gren_fly[(e * 2 + p) * 2 + g]; }
  u8& gren_fresh(int p, int g) const { return b->gren_fresh[(e * 2 + p) * 2 + g]; }
  i64* cloud_base(int k) const { return b->cloud_base + (e * CLOUDS + k) * 3; }
  double& cloud_age(int k) const { return b->cloud_age[e * CLOUDS + k]; }
  u8& cloud_on(int k) const { return b->cloud_on[e * CLOUDS + k]; }
#define IRR_P(name, T) T& name(int p) const { return b->name[e * 2 + p]; }
  IRR_P(yaw, float) IRR_P(pitch, float) IRR_P(on_floor, u8) IRR_P(respawn_left, double)
  IRR_P(kb_timer, double) IRR_P(knocked_back, u8) IRR_P(fov, float) IRR_P(health, float)
  IRR_P(points, i64) IRR_P(pending, u8) IRR_P(item, i64) IRR_P(last_build, i64)
  IRR_P(stun_left, double) IRR_P(stun_heavy, u8) IRR_P(smoke_left, i64) IRR_P(impulse_left, i64)
  IRR_P(charge_time, double) IRR_P(charge_item, i64) IRR_P(can_attack, u8) IRR_P(cooldown, double)
  IRR_P(respawn_timer, double) IRR_P(grace_timer, double) IRR_P(grounded, double)
  IRR_P(fall_timer, double) IRR_P(hits, i64) IRR_P(slams, i64) IRR_P(deaths, i64) IRR_P(falls, i64)
  IRR_P(near_overflow, i64) IRR_P(bhop_count, i64) IRR_P(time_on_ground, double)
  IRR_P(prev_h_speed, double) IRR_P(basis_yaw, float) IRR_P(mem_yaw, float) IRR_P(mem_age, float) IRR_P(mem_seen, u8)
  IRR_P(w_quota, i64)
  IRR_P(has_bat, u8) IRR_P(bat_fly, u8) IRR_P(bat_fresh, u8) IRR_P(bat_age, double)
  float* bat_pos(int p) const { return b->bat_pos + (e * 2 + p) * 3; }
  float* bat_vel(int p) const { return b->bat_vel + (e * 2 + p) * 3; }
#undef IRR_P
  // World slots.
  i64* cell(int s) const { return b->w_cell + ((i64)e * b->P + s) * 3; }
  i64& kind(int s) const { return b->w_kind[(i64)e * b->P + s]; }
  i64& rdir(int s) const { return b->w_rdir[(i64)e * b->P + s]; }
  i64& owner(int s) const { return b->w_owner[(i64)e * b->P + s]; }
  i64& seq(int s) const { return b->w_seq[(i64)e * b->P + s]; }
  u8& damaged(int s) const { return b->w_damaged[(i64)e * b->P + s]; }
};

// --- world.cpp: pieces (sim/world.py World) ----------------------------------
i64 build_cost(i64 cell_y);
void world_reset(M m);                         // the starting line, full quota
void world_reindex(M m);                       // rebuild the cell index (after Python edits)
int world_find(M m, i64 x, i64 y, i64 z);      // slot or -1
int world_kind_at(M m, i64 x, i64 y, i64 z);   // EMPTY / FLOOR / RAMP
bool world_add(M m, i64 x, i64 y, i64 z, int kind, int rdir, int owner);
bool world_remove(M m, i64 x, i64 y, i64 z, int breaker);
void world_hit(M m, i64 x, i64 y, i64 z, bool heavy, int breaker);
// Slots in registry order (insertion order, like BuildWorld's Dictionary).
int world_ordered(M m, const int16_t** slots);

// --- geom.cpp: camera and ray casts (sim/combat.py, sim/rays.py) -------------
void camera_pos(const float* pos, float yaw, double out[3]);
void camera_basis(float yaw, float pitch, double right[3], double up[3], double back[3]);
void look_dir(float yaw, float pitch, double out[3]);
void shape_offset(float yaw, double out[3]);
// The same from the body's accumulated basis (exactly the game's transforms):
// prefer these for a player in a match.
void cam_pos(M m, int p, double out[3]);
void cam_look(M m, int p, double out[3]);      // -camera.global_basis.z
void body_forward(M m, int p, double out[3]);  // -basis.z of the body
// Distance along origin + t * dir to the piece in slot s (INF on a miss).
double piece_hit(M m, int s, const double o[3], const double d[3]);
// Distance to a player's cylinder centred at c (0 from inside, INF on a miss).
double cylinder_hit(const double c[3], const double o[3], const double d[3]);
// First piece along a ray in registry order: slot (or -1) and distance.
int first_piece(M m, const double o[3], const double d[3], double length, double* dist);
// Nearest piece hit along o + t d (t in d's units), INF when none.
double nearest_piece_t(M m, const double o[3], const double d[3]);
bool segment_clear(M m, const double a[3], const double b[3]);

// --- grid_body.cpp, movement.cpp: player/grid_body.gd, player_movement.gd ----
struct GridResult {
  bool hit = false;  // a piece hit side-on or from below (GridBody.hit_cell)
  i64 hit_cell[3] = {0, 0, 0};
};
void grid_step(M m, int p, double delta, GridResult* r);
void physics_step(M m, int p, i64 bits);
// The body's rotation as the game holds it: set_yaw = `rotation.y = yaw` (a
// fresh basis), turn = rotate_y(angle) (accumulates in float32), and the yaw
// field = rotation.y read back. A yaw changed from outside (Python) resets it.
void set_yaw(M m, int p, float yaw);
void reset_yaw(M m, int p, float yaw);  // a fresh node: unit scale
void turn_yaw(M m, int p, float angle);
void sync_basis(M m, int p);
void start_knockback(M m, int p);

// --- items.cpp: grenades (sim/items.py) ---------------------------------------
bool can_throw(M m, int p);
bool heavy_stunned(M m, int p);
bool charging(M m, int p);
void cancel_check(M m, int p);
void cancel_charge(M m, int p);
void start_charge(M m, int p);
void release_throw(M m, int p);
void drop_smoke(M m, int p);
void refill(M m, int p);
void fly(M m, int p);
void items_idle(M m);

// --- sight.cpp: sim/sight.py ----------------------------------------------------
bool visible(M m, int p);  // p sees 1 - p
void memory_reset(M m);
void memory_update(M m, double seconds);

// --- building.cpp: placement and the server's checks (sim/building.py, aim.py,
// match_actions._build / build_ray_lengths) -----------------------------------
double build_ray_length(M m, int p);
void do_build(M m, int p, int kind, double ray_max);
// building_aim.cpp: PlacementRules.find_placement (the client's aim) and the
// spots one piece offers (-1: a floor next to a floor, the four axes).
bool find_placement(M m, int build, const float origin[3], const float dir[3], double max_t, const float facing[3],
                    float out[3], bool* inferred);
int piece_candidates(int build, const float f[3], const float key[3], int kind, int rdir, float out[2][3]);

// --- combat.cpp: swings (match_actions._swing, sim/combat.py) ----------------
void do_swing(M m, int p, bool heavy);

// --- combat_ray.cpp: rays as Godot's physics answers the game's queries -------
bool piece_contains(M m, int s, const double p[3]);
// First piece along o + t d within length; a piece containing o is skipped, or
// hit at 0 with hit_from_inside. Slot or -1; dist = its distance (INF: none).
int ray_first_piece(M m, const double o[3], const double d[3], double length, bool hit_from_inside, double* dist);
bool ray_clear(M m, const double a[3], const double b[3]);  // intersect_ray(a, b) hits no piece

// --- combat_hit.cpp: the server's hit path (_server_apply_hit) ------
void apply_hit(M m, int p, int q, const float push[3], double damage, bool heavy);

// --- bat.cpp: throwing the bat (key F; bat_throw.gd, thrown_bat.gd) ----------
void bat_reset(M m, int p);    // a new match: bat in hand, none flying
void bat_regain(M m, int p);   // a respawn gives the bat back
void bat_keys(M m, int p, i64 bits);  // F press / release (PlayerInput.handle)
void bat_fly(M m, int p);      // the thrown bat's physics frame
void bat_idle(M m);            // end of the frame: fresh bats fly next tick
// Geometry3D.get_closest_points_between_segments (float32).
void closest_points_between_segments(const float p0[3], const float p1[3], const float q0[3], const float q1[3],
                                     float ps[3], float qt[3]);

// --- match.cpp: the tick (sim/match.py, match_actions.inputs) ------------------
void match_reset(M m);
void server_respawn(M m, int p, bool restart);
void stun(M m, int p, bool heavy);
void take_damage(M m, int p, double amount);
// dyaw / dpitch are double like ReplayDriver's (rotate_y takes them as float32).
void match_step(M m, const i64 bits[2], const double dyaw[2], const double dpitch[2]);
void run_timers(M m);
void spawn_pos(int p, float out[3]);

}  // namespace irr
