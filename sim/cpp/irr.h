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

// --- constants (sim/config.py has the ones Python needs) -------------------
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
constexpr double AIR_CONTROL = 14.0;
constexpr double GROUND_CONTROL = 100.0;
constexpr double KNOCKBACK_TIME = 0.35;
constexpr double KNOCKBACK_CONTROL = 0.05;
constexpr double FOV_NORMAL = 90.0;
constexpr double FOV_WIDEST = 100.0, FOV_PER_SPEED = 8.3, FOV_SMOOTH_TIME = 0.4;  // SpeedFov
constexpr double BHOP_BOOST_PER_HOP = 0.2047;
constexpr int BHOP_MAX_HOPS = 5;
constexpr double BHOP_GROUND_WINDOW = 0.12;
constexpr double PITCH_LIMIT = 89.9 * 3.14159265358979323846 / 180.0;
constexpr double LIGHT_COOLDOWN = 0.4;
constexpr double HEAVY_COOLDOWN = 0.75;
constexpr double STUN_TIME = 0.5;
constexpr double SWING_BUFFER_MS = 80;  // PlayerInput.SWING_BUFFER
constexpr double SPAWN_PROTECTION = 0.5, SPAWN_ARRIVAL = 1.0, SPAWN_ARRIVAL_WAIT = 0.5;
constexpr double BLAST_PUSH_WINDOW = 0.1;
// Items in hand (ReplayClip.ITEM_NUMBERS); teleport kind k is item CROSS + k.
constexpr int BAT = 0, BUILD = 1, SMOKE = 2, IMPULSE = 3, CROSS = 4, ORTHO = 5, ZONE = 6, ITEMS = 7;
// What the shop sells, in the order of the buy bits (ShopRules).
constexpr int BUY_BAT = 0, BUY_SLIDE = 1, BUY_IMPULSE = 2, BUY_SMOKE = 3, BUY_CROSS = 4, BUY_ORTHO = 5, BUY_ZONE = 6;
constexpr int GOODS = 7;
constexpr int PRICES[GOODS] = {0, 8, 10, 3, 25, 25, 15};
constexpr int MOST[GOODS] = {0, 3, 2, 2, 2, 2, 2};  // the bat is not sold: everyone has it
constexpr int START_CREDITS = 0, START_BRICKS = 50, MINT_PAY = 3, MINT_BRICKS = 1;
constexpr int PAYS_PER_BRICK = 2;  // only every second payment of a player brings bricks
constexpr double MINT_PAY_TIME = 5.0 / 0.75, WIN_TIME = 4.0, FLAG_RETURN_TIME = 15.0;
constexpr int CAPTURES_TO_WIN = 5, MINTS = 5, NO_TEAM = -1;
constexpr int BUILD_PRICES[12] = {1, 1, 1, 2, 3, 4, 6, 10, 16, 30, 60, 100};
constexpr double BUILD_PRICE_STEP = 60.0;
constexpr double TOUCH_RADIUS = 0.6, TOUCH_BELOW = -0.2, TOUCH_ABOVE = 1.0;
constexpr int FLAG_HOME = 0, FLAG_CARRIED = 1, FLAG_DROPPED = 2;
constexpr double MAX_CHARGE_TIME = 1.0;
constexpr double THROW_GRAVITY = 15.0;
constexpr double FORWARD_OFFSET = 0.3;
constexpr int SMOKE_PER_LIFE = 2;
constexpr double GRENADE_MIN_SPEED = 6.0;
constexpr double GRENADE_MAX_SPEED = 18.0;
constexpr double CLOUD_TIME = 12.0;
constexpr double CLOUD_SIZE = 1.5;
constexpr double FEET_BELOW_ORIGIN_ITEMS = 0.3;  // config.FEET_BELOW_ORIGIN (smoke drop)
constexpr double LAND_BACKOFF = 0.05;
constexpr double FLOOR_EPSILON = 0.01;
constexpr double MAX_FLIGHT_TIME = 6.0;
constexpr int IMPULSE_PER_LIFE = 2;
constexpr double IMPULSE_RADIUS = 1.0;
constexpr double IMPULSE_LIFT = 0.9, IMPULSE_STRENGTH = 6.0, IMPULSE_UNDERFOOT = 0.4;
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
constexpr double MAX_HEALTH = 100.0;
constexpr double RESPAWN_DELAY = 2.0;  // PlayerHealth.RESPAWN_DELAY; matches wait Batch::respawn_delay
constexpr double HIT_DAMAGE = 40.0;
constexpr double KNOCKBACK_MIN_MULTIPLIER = 1.2;
constexpr double KNOCKBACK_MAX_MULTIPLIER = 2.0;
constexpr double FALL_SLACK = 2.0;
constexpr double FALL_REPORT_INTERVAL = 0.25;
constexpr double RESPAWN_SYNC_GRACE = 0.5;
constexpr double SERVER_REACH = 4.5;
constexpr double BUILD_REACH_SLACK = 2.0;
constexpr double BUILD_REACH = 1.5;
constexpr bool BUILD_NEEDS_GROUND = true;
constexpr double GROUND_TIME_TO_BUILD = 0.15;
constexpr int BUILD_LEVELS = 4;  // PlacementRules: how far above LINE_Y
constexpr double SURFACE_RADIUS = 0.95, SEARCH_MARGIN = 2.0;
constexpr double DRAG_MOVE = 0.4, DRAG_TURN_DEG = 10.0;
constexpr int PENDING_MS = 500, PENDING = 4;  // builds asked for that the world does not show
constexpr double SNAP_DISTANCE = 0.6;
constexpr double NEAR_T = 0.5;
constexpr double TIE = 0.02;
constexpr double SIGHT_INSET = 0.05;
constexpr double PLACE_EPS = 0.001;
constexpr double FLOOR_THICKNESS = 0.1;
constexpr int LINE_LENGTH = 41;
constexpr int LINE_Y = -1;
constexpr int FLAG_FLOORS = 5, FLAG_STEP = 2;  // SeedLayout: a team's flag stands on a row of floors
constexpr double SPAWN_HEIGHT = 2.0;
constexpr double SPAWN_YAW[2] = {-3.14159265358979323846 / 2, 3.14159265358979323846 / 2};
constexpr int EMPTY = 0, FLOOR = 1, RAMP = 2;
constexpr int AXES[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
constexpr int CLOUDS = 16;
constexpr int TP_KINDS = 3, TP_MAX = 24;  // 2 of each kind bought at a time, more by capturing
constexpr int TP_NONE = 0, TP_STOCK = 1, TP_PLACED = 2;
constexpr i64 SPAWN_BAN = 5;  // TeleportRules
constexpr double CAPTURE_TIME = 3.0, CAPTURE_REACH = 1.5;
constexpr double TP_AHEAD[3] = {1.0, 1.25, 1.5}, TP_AHEAD_HEIGHT = 1.6;  // TeleportAim
constexpr double BELOW_ALL = -5.0;  // WalkOffWatch: RESPAWN_Y * 0.5
constexpr double RETURN_HEIGHT = 1.0;                                    // WalkOff
constexpr i64 NO_CELL = 1 << 20;
constexpr double FEET_BELOW_ORIGIN = 0.3760095, HALF_WIDTH = 0.2;        // GridBody
constexpr int SMOKE_G = 0, IMPULSE_G = 1;
constexpr double INF = HUGE_VAL;

// Action bits (ReplayClip): held 1..16, then pressed this tick.
constexpr i64 FORWARD = 1, BACK = 2, LEFT = 4, RIGHT = 8, JUMP = 16;
constexpr i64 ATTACK = 32, FLOOR_KEY = 64, RAMP_KEY = 128, EQUIP_BAT = 256, EQUIP_BUILD = 512;
constexpr i64 HEAVY = 1024, RELEASE = 2048, EQUIP_SMOKE = 4096, EQUIP_IMPULSE = 8192;
// Buttons that stay down (a held button goes on building), and Ctrl (slide).
constexpr i64 HOLD_FLOOR = 1 << 16, HOLD_RAMP = 1 << 17, HOLD_LEFT = 1 << 18, HOLD_RIGHT = 1 << 19, SLIDE = 1 << 20;
constexpr i64 EQUIP_CROSS = 1 << 21, EQUIP_ORTHO = 1 << 22, EQUIP_ZONE = 1 << 23, WHEEL_DOWN = 1 << 24, WHEEL_UP = 1 << 25;
constexpr int BUY_SHIFT = 26, REFUND_SHIFT = 33;  // one bit per good, in the order of PRICES
constexpr i64 CAPTURE = (i64)1 << 40;      // R, held
constexpr i64 BIT_THROW = 16384, BIT_THROW_RELEASE = 32768;  // F pressed / released (bat throw)

// Bat throw (player/bat_throw.gd, thrown_bat.gd, player_health.gd).
constexpr double BAT_MIN_SPEED = 9.0, BAT_MAX_SPEED = 27.0, BAT_GRAVITY = 15.0;
constexpr double BAT_ORIGIN_SLACK = 1.0, BAT_MAX_FLIGHT_TIME = 6.0;
constexpr double BAT_BODY_BOTTOM = -0.4, BAT_BODY_TOP = 0.25, BAT_HIT_RADIUS = 0.25;
constexpr double FIST_DAMAGE = 5.0;

// --- per-match state ---------------------------------------------------------
// X(name, C type, numpy dtype, shape after the match axis; P = piece slots).
// sim/native.py shows them under these names (world fields: w_ + name).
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
  X(cloud_base, i64, "i8", "16,3")                       \
  X(cloud_age, double, "f8", "16")                       \
  X(cloud_on, u8, "u1", "16")                            \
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
  X(walk_offs, i64, "i8", "2")                           \
  X(hit_off, u8, "u1", "2")                              \
  X(hit_before, u8, "u1", "2")                           \
  X(fell_low, u8, "u1", "2")                             \
  X(stood_cell, i64, "i8", "2,3")                        \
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
  /* --- bat throw --- */                                \
  X(has_bat, u8, "u1", "2")                              \
  X(bat_fly, u8, "u1", "2")                              \
  X(bat_fresh, u8, "u1", "2")                            \
  X(bat_pos, float, "f4", "2,3")                         \
  X(bat_vel, float, "f4", "2,3")                         \
  X(bat_age, double, "f8", "2")                          \
  /* --- the match since Dec 2026: flags, shop, slides, walls, teleports --- */ \
  X(grid_pos, float, "f4", "2,3") \
  X(body_pos, float, "f4", "2,3") \
  X(ray_point, float, "f4", "2,3") \
  X(slide_dir, float, "f4", "2,3") \
  X(held_dir, float, "f4", "2,3") \
  X(wall_normal, float, "f4", "2,3") \
  X(wall_way, float, "f4", "2,3") \
  X(ja_edge, float, "f4", "2,3") \
  X(body_basis, float, "f4", "2,4") \
  X(sent_eye, float, "f4", "2,6") \
  X(ray_cell, i64, "i8", "2,3") \
  X(sent_cell, i64, "i8", "2,3") \
  X(tp_hops, i64, "i8", "2") \
  X(ray_kind, i64, "i8", "2") \
  X(builds, i64, "i8", "2") \
  X(breaks, i64, "i8", "2") \
  X(credits, i64, "i8", "2") \
  X(bricks, i64, "i8", "2") \
  X(mint_pays, i64, "i8", "2") \
  X(slide_left, i64, "i8", "2") \
  X(wall_idx, i64, "i8", "2") \
  X(kept_item, i64, "i8", "2") \
  X(cd_ends_ms, i64, "i8", "2") \
  X(clicked, i64, "i8", "2") \
  X(before_n, i64, "i8", "2") \
  X(cool_seq, i64, "i8", "2") \
  X(resp_seq, i64, "i8", "2") \
  X(grace_seq, i64, "i8", "2") \
  X(bat_seq, i64, "i8", "2") \
  X(buy, i64, "i8", "2,7") \
  X(before, i64, "i8", "2,8") \
  X(tp_seen_stock, i64, "i8", "2,3") \
  X(tp_seen_owned, i64, "i8", "2,3") \
  X(gren_seq, i64, "i8", "2,2") \
  X(pend_cell, i64, "i8", "2,12") \
  X(pend_kind, i64, "i8", "2,4") \
  X(pend_rdir, i64, "i8", "2,4") \
  X(pend_until, i64, "i8", "2,4") \
  X(owns_bat, u8, "u1", "2") \
  X(slide_on, u8, "u1", "2") \
  X(slide_down, u8, "u1", "2") \
  X(mom_on, u8, "u1", "2") \
  X(bat_push, u8, "u1", "2") \
  X(flight_broken, u8, "u1", "2") \
  X(wall_on, u8, "u1", "2") \
  X(wall_spent, u8, "u1", "2") \
  X(wall_down, u8, "u1", "2") \
  X(ja_late, u8, "u1", "2") \
  X(ja_down, u8, "u1", "2") \
  X(ja_unused, u8, "u1", "2") \
  X(swing_kept, u8, "u1", "2") \
  X(kept_heavy, u8, "u1", "2") \
  X(sent_on, u8, "u1", "2") \
  X(protect, double, "f8", "2") \
  X(arrival, double, "f8", "2") \
  X(slide_time, double, "f8", "2") \
  X(slide_cd, double, "f8", "2") \
  X(slide_press, double, "f8", "2") \
  X(wall_speed, double, "f8", "2") \
  X(wall_push, double, "f8", "2") \
  X(fov_rate, double, "f8", "2") \
  X(sync_yaw, float, "f4", "2") \
  X(ja_edge_time, double, "f8", "2") \
  X(ja_air, double, "f8", "2") \
  X(ja_buffer, double, "f8", "2") \
  X(tick, i64, "i8", "1") \
  X(seq, i64, "i8", "1") \
  X(w_version, i64, "i8", "1") \
  X(settled, i64, "i8", "1") \
  X(tp_last, i64, "i8", "1") \
  X(win_left, double, "f8", "1") \
  X(match_time, double, "f8", "1") \
  X(match_on, u8, "u1", "1") \
  X(flag_state, i64, "i8", "2") \
  X(flag_carrier, i64, "i8", "2") \
  X(flag_pos, float, "f4", "6") \
  X(flag_left, double, "f8", "2") \
  X(mint_owner, i64, "i8", "5") \
  X(mint_clock, double, "f8", "5") \
  X(tp_state, i64, "i8", "24") \
  X(tp_kind, i64, "i8", "24") \
  X(tp_owner, i64, "i8", "24") \
  X(tp_id, i64, "i8", "24") \
  X(tp_seq, i64, "i8", "24") \
  X(tp_cell, i64, "i8", "72") \
  X(cap_held, u8, "u1", "2") \
  X(cap_on, u8, "u1", "2") \
  X(cap_cell, i64, "i8", "2,3") \
  X(cap_time, double, "f8", "2")


constexpr int MAX_SLOTS = 1024;  // there is no limit on builds; bricks keep a match well under this
constexpr int HASH_SIZE = 2048;  // per-match open-addressing cell -> slot index

struct Batch {
  int E = 0;  // matches
  int P = 0;  // piece slots per match
  bool bhop = true;   // PlayerMovement.bhop_enabled: hop chain, jump assist, buffered swings
  bool line = false;  // SeedLayout.with_line: the old line of floors, no mints, walls or match clock
  bool free_items = false;     // PlayerShopNet.free_items: the full loadout every life, free builds
  double respawn_delay = 0.0;  // PlayerHealth.respawn_delay
  double buy_time = 0.0;       // MatchRules.buy_time
  double capture_wait = 0.0;   // MatchRules.capture_wait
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
  IRR_P(has_bat, u8) IRR_P(bat_fly, u8) IRR_P(bat_fresh, u8) IRR_P(bat_age, double)
  float* bat_pos(int p) const { return b->bat_pos + (e * 2 + p) * 3; }
  float* bat_vel(int p) const { return b->bat_vel + (e * 2 + p) * 3; }
#undef IRR_P
  float* grid_pos(int p) const { return b->grid_pos + (e * 2 + p) * 3; }
  float* body_pos(int p) const { return b->body_pos + (e * 2 + p) * 3; }
  float* ray_point(int p) const { return b->ray_point + (e * 2 + p) * 3; }
  float* slide_dir(int p) const { return b->slide_dir + (e * 2 + p) * 3; }
  float* held_dir(int p) const { return b->held_dir + (e * 2 + p) * 3; }
  float* wall_normal(int p) const { return b->wall_normal + (e * 2 + p) * 3; }
  float* wall_way(int p) const { return b->wall_way + (e * 2 + p) * 3; }
  float* ja_edge(int p) const { return b->ja_edge + (e * 2 + p) * 3; }
  float* body_basis(int p) const { return b->body_basis + (e * 2 + p) * 4; }
  float* sent_eye(int p) const { return b->sent_eye + (e * 2 + p) * 6; }
  i64* ray_cell(int p) const { return b->ray_cell + (e * 2 + p) * 3; }
  i64* sent_cell(int p) const { return b->sent_cell + (e * 2 + p) * 3; }
  // WalkOff: the piece last stood on (x NO_CELL: none), and whether an enemy's hit is behind the fall. walk_offs only counts.
  i64* stood_cell(int p) const { return b->stood_cell + (e * 2 + p) * 3; }
  u8& hit_off(int p) const { return b->hit_off[e * 2 + p]; }
  u8& hit_before(int p) const { return b->hit_before[e * 2 + p]; }
  u8& fell_low(int p) const { return b->fell_low[e * 2 + p]; }  // WalkOffWatch
  i64& walk_offs(int p) const { return b->walk_offs[e * 2 + p]; }
  i64& tp_hops(int p) const { return b->tp_hops[e * 2 + p]; }  // times teleported, only counted
  i64& ray_kind(int p) const { return b->ray_kind[e * 2 + p]; }
  i64& builds(int p) const { return b->builds[e * 2 + p]; }
  i64& breaks(int p) const { return b->breaks[e * 2 + p]; }
  i64& credits(int p) const { return b->credits[e * 2 + p]; }
  i64& bricks(int p) const { return b->bricks[e * 2 + p]; }
  i64& mint_pays(int p) const { return b->mint_pays[e * 2 + p]; }
  i64& slide_left(int p) const { return b->slide_left[e * 2 + p]; }
  i64& wall_idx(int p) const { return b->wall_idx[e * 2 + p]; }
  i64& kept_item(int p) const { return b->kept_item[e * 2 + p]; }
  i64& cd_ends_ms(int p) const { return b->cd_ends_ms[e * 2 + p]; }
  i64& clicked(int p) const { return b->clicked[e * 2 + p]; }
  i64& before_n(int p) const { return b->before_n[e * 2 + p]; }
  i64& cool_seq(int p) const { return b->cool_seq[e * 2 + p]; }
  i64& resp_seq(int p) const { return b->resp_seq[e * 2 + p]; }
  i64& grace_seq(int p) const { return b->grace_seq[e * 2 + p]; }
  i64& bat_seq(int p) const { return b->bat_seq[e * 2 + p]; }
  i64* buy(int p) const { return b->buy + (e * 2 + p) * 7; }
  i64* before(int p) const { return b->before + (e * 2 + p) * 8; }
  i64* tp_seen_stock(int p) const { return b->tp_seen_stock + (e * 2 + p) * 3; }
  i64* tp_seen_owned(int p) const { return b->tp_seen_owned + (e * 2 + p) * 3; }
  i64* gren_seq(int p) const { return b->gren_seq + (e * 2 + p) * 2; }
  i64* pend_cell(int p) const { return b->pend_cell + (e * 2 + p) * 12; }
  i64* pend_kind(int p) const { return b->pend_kind + (e * 2 + p) * 4; }
  i64* pend_rdir(int p) const { return b->pend_rdir + (e * 2 + p) * 4; }
  i64* pend_until(int p) const { return b->pend_until + (e * 2 + p) * 4; }
  u8& owns_bat(int p) const { return b->owns_bat[e * 2 + p]; }
  u8& slide_on(int p) const { return b->slide_on[e * 2 + p]; }
  u8& slide_down(int p) const { return b->slide_down[e * 2 + p]; }
  u8& mom_on(int p) const { return b->mom_on[e * 2 + p]; }
  u8& bat_push(int p) const { return b->bat_push[e * 2 + p]; }
  u8& flight_broken(int p) const { return b->flight_broken[e * 2 + p]; }
  u8& wall_on(int p) const { return b->wall_on[e * 2 + p]; }
  u8& wall_spent(int p) const { return b->wall_spent[e * 2 + p]; }
  u8& wall_down(int p) const { return b->wall_down[e * 2 + p]; }
  u8& ja_late(int p) const { return b->ja_late[e * 2 + p]; }
  u8& ja_down(int p) const { return b->ja_down[e * 2 + p]; }
  u8& ja_unused(int p) const { return b->ja_unused[e * 2 + p]; }
  u8& swing_kept(int p) const { return b->swing_kept[e * 2 + p]; }
  u8& kept_heavy(int p) const { return b->kept_heavy[e * 2 + p]; }
  u8& sent_on(int p) const { return b->sent_on[e * 2 + p]; }
  double& protect(int p) const { return b->protect[e * 2 + p]; }
  double& arrival(int p) const { return b->arrival[e * 2 + p]; }
  double& slide_time(int p) const { return b->slide_time[e * 2 + p]; }
  double& slide_cd(int p) const { return b->slide_cd[e * 2 + p]; }
  double& slide_press(int p) const { return b->slide_press[e * 2 + p]; }
  double& wall_speed(int p) const { return b->wall_speed[e * 2 + p]; }
  double& wall_push(int p) const { return b->wall_push[e * 2 + p]; }
  float& sync_yaw(int p) const { return b->sync_yaw[e * 2 + p]; }
  double& fov_rate(int p) const { return b->fov_rate[e * 2 + p]; }
  double& ja_edge_time(int p) const { return b->ja_edge_time[e * 2 + p]; }
  double& ja_air(int p) const { return b->ja_air[e * 2 + p]; }
  double& ja_buffer(int p) const { return b->ja_buffer[e * 2 + p]; }
  i64& tick() const { return b->tick[e]; }
  i64& seq() const { return b->seq[e]; }
  i64& w_version() const { return b->w_version[e]; }
  i64& settled() const { return b->settled[e]; }
  i64& tp_last() const { return b->tp_last[e]; }
  double& win_left() const { return b->win_left[e]; }
  double& match_time() const { return b->match_time[e]; }
  u8& match_on() const { return b->match_on[e]; }
  i64& flag_state(int i) const { return b->flag_state[(i64)e * 2 + i]; }
  i64& flag_carrier(int i) const { return b->flag_carrier[(i64)e * 2 + i]; }
  float& flag_pos(int i) const { return b->flag_pos[(i64)e * 6 + i]; }
  double& flag_left(int i) const { return b->flag_left[(i64)e * 2 + i]; }
  i64& mint_owner(int i) const { return b->mint_owner[(i64)e * MINTS + i]; }
  double& mint_clock(int i) const { return b->mint_clock[(i64)e * MINTS + i]; }
  i64& tp_state(int i) const { return b->tp_state[(i64)e * TP_MAX + i]; }
  i64& tp_kind(int i) const { return b->tp_kind[(i64)e * TP_MAX + i]; }
  i64& tp_owner(int i) const { return b->tp_owner[(i64)e * TP_MAX + i]; }
  i64& tp_id(int i) const { return b->tp_id[(i64)e * TP_MAX + i]; }
  i64& tp_seq(int i) const { return b->tp_seq[(i64)e * TP_MAX + i]; }
  i64& tp_cell(int i) const { return b->tp_cell[(i64)e * TP_MAX * 3 + i]; }
  u8& cap_held(int p) const { return b->cap_held[e * 2 + p]; }
  u8& cap_on(int p) const { return b->cap_on[e * 2 + p]; }
  i64* cap_cell(int p) const { return b->cap_cell + (e * 2 + p) * 3; }
  double& cap_time(int p) const { return b->cap_time[e * 2 + p]; }
  // World slots.
  i64* cell(int s) const { return b->w_cell + ((i64)e * b->P + s) * 3; }
  i64& kind(int s) const { return b->w_kind[(i64)e * b->P + s]; }
  i64& rdir(int s) const { return b->w_rdir[(i64)e * b->P + s]; }
  i64& owner(int s) const { return b->w_owner[(i64)e * b->P + s]; }
  i64& seq(int s) const { return b->w_seq[(i64)e * b->P + s]; }
  u8& damaged(int s) const { return b->w_damaged[(i64)e * b->P + s]; }
};

// --- world.cpp: pieces ----------------------------------
extern const i64 MINT[MINTS][3];
bool flag_cell(M m, i64 x, i64 y, i64 z);      // SeedLayout.is_flag_cell
bool fixed_cell(M m, i64 x, i64 y, i64 z);     // SeedLayout.is_fixed_cell: flag floors and mints
void world_reset(M m);                         // the starting pieces
void world_reindex(M m);                       // rebuild the cell index (after Python edits)
int world_find(M m, i64 x, i64 y, i64 z);      // slot or -1
bool seed_cell(M m, i64 x, i64 y, i64 z);      // SeedLayout.is_seed_cell
int world_kind_at(M m, i64 x, i64 y, i64 z);   // EMPTY / FLOOR / RAMP
bool world_add(M m, i64 x, i64 y, i64 z, int kind, int rdir, int owner);
bool world_remove(M m, i64 x, i64 y, i64 z);
void world_hit(M m, i64 x, i64 y, i64 z, bool heavy, int breaker);  // _server_hit_piece
// Slots in registry order (insertion order, like BuildWorld's Dictionary).
int world_ordered(M m, const int16_t** slots);

// --- geom.cpp: camera and ray casts -------------
void camera_pos(const float* pos, float yaw, double out[3]);
void camera_basis(float yaw, float pitch, double right[3], double up[3], double back[3]);
void look_dir(float yaw, float pitch, double out[3]);
void shape_offset(float yaw, double out[3]);
// The same from the body's accumulated basis (exactly the game's transforms):
// prefer these for a player in a match.
void cam_pos(M m, int p, double out[3]);
void ray_point(M m, int s, const float from[3], const float to[3], double t, float out[3]);
void cam_axes(M m, int p, float x[3], float y[3], float z[3]);  // camera.global_basis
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

// --- walls.cpp: the brown walls (WallLayout) and running on them (WallRun) ----
struct Box {
  float pos[3], size[3], end[3], mid[3];
  bool along_x;
};
int walls_of(M m, const Box** out);
bool over_box(const Box& b, double px, double pz);  // GridBody._is_over
double box_hit(const Box& b, const double o[3], const double d[3], bool* inside);
// WallRun.tick; true: the wall has the body and `vel` is its speed.
bool wall_tick(M m, int p, const float look[3], const float wish[3], bool run, bool jump_down, bool free, float vel[3],
               bool* jumped);
void wall_land(M m, int p);

// --- grid_body.cpp, movement.cpp: player/grid_body.gd, player_movement.gd ----
void grid_step(M m, int p, double delta, i64 under[3]);
bool ground_at(M m, const float pos[3]);  // a body standing at pos is still on the ground
void physics_step(M m, int p, i64 bits);
void movement_respawn(M m, int p, const float at[3], float yaw);
// The body's rotation as the game holds it: set_yaw = `rotation.y = yaw` (a
// fresh basis), turn = rotate_y(angle) (accumulates in float32), and the yaw
// field = rotation.y read back. A yaw changed from outside (Python) resets it.
void set_yaw(M m, int p, float yaw);
void reset_yaw(M m, int p, float yaw);  // a fresh node: unit scale
void turn_yaw(M m, int p, float angle);
void sync_basis(M m, int p);
void start_knockback(M m, int p);
void stood(M m, int p, const i64 cell[3], bool settled);  // WalkOff.stood; cell null: on a wall
void keep_momentum(M m, int p, bool underfoot);

// --- jump_assist.cpp: feel/jump_assist.gd --------------------------------------
bool assist_tick(M m, int p, bool down, double ground_time, bool pushed, bool* just_pressed);
bool assist_late(M m, int p, bool just_pressed);
void assist_on_jump(M m, int p);

// --- hand.cpp: player/held_items.gd, shop_rules.gd, player_shop_net.gd ----------
void equip(M m, int p, int item);
void cycle(M m, int p, int step);
void set_smoke_left(M m, int p, i64 value);
void set_impulse_left(M m, int p, i64 value);
void share_teleports(M m, int p);  // _share_teleport_stock
i64 tp_count(M m, int p, int kind, int state);
void buy(M m, int p, int good);
void refund(M m, int p, int good);
i64 build_price(M m);
void reset_wallet(M m, int p);
void server_equip(M m, int p, bool more = false);

// --- flags.cpp: player_match_net.gd, match_state.gd, mint_network.gd ------------
void start_match(M m);         // _server_start_match
void match_tick(M m);          // _server_match_tick
void match_clock(M m);         // MatchState._physics_process
void drop_flag(M m, int p);    // _server_drop_flag

// --- teleport.cpp: teleport/, teleport_step.gd, teleport_aim.gd -----------------
bool tp_at(M m, i64 x, i64 y, i64 z);  // a placed piece stands on this cell
int tp_from(M m, int p, const i64 c[3]);       // where p's bat hitting this cell takes it: a piece, or -1
bool teleport_hit(M m, int p, const i64 c[3]);  // TeleportStep.hit
bool tp_aim(M m, int p, i64 c[3]);              // TeleportAim.aimed_floor
bool tp_can_place(M m, const i64 c[3]);         // TeleportWorld.can_place
bool tp_reaches(i64 kind, const i64* from, const i64* at);
int placed_at(M m, i64 x, i64 y, i64 z);        // the piece standing on this cell, or -1
bool near_spawn(const i64* c);                  // TeleportRules.near_spawn
void place_teleport(M m, int p);
void lift_teleport(M m, int p);
void capture_tick(M m, int p);  // PlayerTeleportNet._tick_capture

// --- items.cpp: grenades ---------------------------------------
bool can_throw(M m, int p);
bool heavy_stunned(M m, int p);
bool charging(M m, int p);
void cancel_check(M m, int p);
void cancel_charge(M m, int p);  // PlayerInput.cancel_charge: a kept swing goes too
void start_charge(M m, int p);
void release_throw(M m, int p);
void drop_smoke(M m, int p);
void fly(M m, int p, int g);
void items_idle(M m);

// --- sight.cpp: what each player sees ----------------------------------------------------
bool visible(M m, int p);  // p sees 1 - p
void memory_reset(M m);
void memory_update(M m, double seconds);

// --- building.cpp: BuildController and the server's checks --------------------
void update_build_ray(M m, int p);              // BuildRayCast, as of the end of p's physics
void press_build(M m, int p, int kind);         // player._build_now
void drag_build(M m, int p, i64 bits);          // update_preview + drag_build_kind
// building_aim.cpp: PlacementRules.find_placement (the client's aim) and the
// spots one piece offers (-1: a floor next to a floor, the four axes).
// p: whose unanswered builds (pend_*) count as standing. closest_on_floor: the
// point of a floor cell's top nearest to `at`.
bool is_taken(M m, int p, i64 x, i64 y, i64 z);
bool column_taken(M m, int p, i64 x, i64 z);  // something stands there, at any height
void closest_on_floor(const float cell[3], const float at[3], float out[3]);
bool find_placement(M m, int p, int build, const float origin[3], const float dir[3], double max_t, const float facing[3],
                    float out[3], bool* inferred, bool* stacked);
int piece_candidates(int build, const float f[3], const float key[3], int kind, int rdir, float out[2][3]);

// --- combat.cpp: swings ----------------
void try_swing(M m, int p, bool heavy);  // PlayerInput._try_swing
void do_swing(M m, int p, bool heavy);   // PlayerInput._swing
bool may_swing_kept(M m, int p);

// --- combat_ray.cpp: rays as Godot's physics answers the game's queries -------
bool piece_contains(M m, int s, const double p[3]);
// First piece along o + t d within length; a piece containing o is skipped, or
// hit at 0 with hit_from_inside. Slot, WALL (a brown wall) or -1; dist = its distance (INF: none).
constexpr int WALL = -2;
int ray_first_piece(M m, const double o[3], const double d[3], double length, bool hit_from_inside, double* dist);
bool ray_clear(M m, const double a[3], const double b[3]);  // intersect_ray(a, b) hits nothing

// --- combat_hit.cpp: the server's hit path (_server_apply_hit) ------
void apply_hit(M m, int p, int q, const float push[3], double damage, bool heavy);

// --- bat.cpp: throwing the bat (key F; bat_throw.gd, thrown_bat.gd) ----------
void bat_keys(M m, int p, i64 bits);  // F press / release (PlayerInput.handle)
void bat_fly(M m, int p);      // the thrown bat's physics frame
void bat_idle(M m);            // end of the frame: fresh bats fly next tick
// Geometry3D.get_closest_points_between_segments (float32).
void closest_points_between_segments(const float p0[3], const float p1[3], const float q0[3], const float q1[3],
                                     float ps[3], float qt[3]);

// --- match.cpp: the tick ------------------
void match_reset(M m);  // two fresh players and the match just started
i64 now_ms(M m);        // ReplayClock.now_ms
void server_respawn(M m, int p, bool restart, double seconds);
void stun(M m, int p, bool heavy);
bool direction_ok(const float d[3], float yaw);  // BatThrow.server_direction_ok
void take_damage(M m, int p, double amount);
// dyaw / dpitch are double like ReplayDriver's (rotate_y takes them as float32).
void match_step(M m, const i64 bits[2], const double dyaw[2], const double dpitch[2]);
void run_timers(M m);
void spawn_pos(int p, float out[3]);

}  // namespace irr
