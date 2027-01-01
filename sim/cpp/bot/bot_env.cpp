// A batch of practice matches: choices in; what each player sees, rewards and endings out.
#include <omp.h>

#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "bot.h"

using namespace irr;
#define API extern "C" __declspec(dllexport)

constexpr int MAX_DELAY = 2, BANK_LOCKS = 64;

struct Env {
  Rng rng;
  Script script, first;  // player 2's, and player 1's while scripts teach
  int prev[2] = {0, 0};
  int32_t queue[2][MAX_DELAY + 1][HEADS];
  int delay[2] = {0, 0};
  int steps = 0, limit = 0;
  bool practice = false;
  double phi[2] = {0, 0};
  float health[2] = {100, 100};
  i64 points[2] = {0, 0}, deaths[2] = {0, 0}, falls[2] = {0, 0};
};

struct Field {
  char* at;
  size_t size;  // bytes a match
};

struct Bot {
  Batch* b;
  std::vector<Env> env;
  std::vector<Field> fields;
  size_t state = 0;
  std::vector<char> bank;
  std::vector<u8> full;
  int bank_n = 0;
  std::mutex lock[BANK_LOCKS];
  // Set by the trainer.
  double practice = 0.7, near_home = 0.4, from_bank = 0.3, delays = 0.4, gamma = 0.999;
  int match_steps = 10800, practice_steps = 2700;
  double slips = 0;            // while teaching: how often a script does something random instead
  std::vector<int32_t> lesson;  // (E, 2, HEADS) what the scripts wanted; empty when they don't teach
};

static void collect(Bot* t) {
  Batch* b = t->b;
  auto add = [&](void* at, const char* shape, size_t item) {
    size_t n = 1;
    std::string s(shape);
    size_t i = 0;
    while (i < s.size()) {
      size_t j = s.find(',', i);
      if (j == std::string::npos) j = s.size();
      std::string one = s.substr(i, j - i);
      n *= one == "P" ? (size_t)b->P : (size_t)atoi(one.c_str());
      i = j + 1;
    }
    t->fields.push_back({(char*)at, n * item});
    t->state += n * item;
  };
#define BOT_FIELD(name, T, dt, shape) add(b->name, shape, sizeof(T));
  IRR_FIELDS(BOT_FIELD)
#undef BOT_FIELD
}

static void keep(Bot* t, int e, int slot) {
  std::lock_guard<std::mutex> hold(t->lock[slot % BANK_LOCKS]);
  char* to = t->bank.data() + (size_t)slot * t->state;
  for (const Field& f : t->fields) memcpy(to, f.at + f.size * e, f.size), to += f.size;
  t->full[slot] = 1;
}

static bool take(Bot* t, int e, int slot) {
  std::lock_guard<std::mutex> hold(t->lock[slot % BANK_LOCKS]);
  if (!t->full[slot]) return false;
  const char* from = t->bank.data() + (size_t)slot * t->state;
  for (const Field& f : t->fields) memcpy(f.at + f.size * e, from, f.size), from += f.size;
  world_reindex(M{t->b, e});
  return true;
}

// Hints: how promising a side's place is. Only changes of it are paid, so circles earn nothing.
static double promise(M m, int p) {
  const int q = 1 - p;
  Side s{p};
  const double x = s.x(m.pos(p)[0]), z = s.z(m.pos(p)[2]);
  double v = 0;
  if (m.flag_state(q) == FLAG_CARRIED) {
    v += 0.6 + 0.4 * (1 - fmin(hypot(x, z) / LINE_LENGTH, 1.0));
  } else {
    float spot[3];
    flag_spot(m, q, m.pos(p), spot);
    double fx = s.x(spot[0]), fz = s.z(spot[2]);
    v += 0.5 * (1 - fmin(hypot(x - fx, z - fz) / LINE_LENGTH, 1.0));
  }
  for (int i = 0; i < MINTS; i++) v += m.mint_owner(i) == p ? 0.05 : 0;  // all its money comes from them
  v += 0.02 * fmin(m.bricks(p) / 100.0, 2.0);
  double worth = (double)m.credits(p);  // and what the money became, so buying costs nothing here
  for (int g = 0; g < GOODS; g++) worth += (double)(m.buy(p)[g] * PRICES[g]);
  for (int k = 0; k < TP_KINDS; k++) worth += (double)(m.tp_seen_owned(p)[k] * PRICES[BUY_CROSS + k]);
  int working = 0;
  for (int i = 0; i < TP_MAX; i++) working += m.tp_owner(i) == p + 1 && tp_has_link(m, i);
  v += 0.15 * fmin(worth / 100, 1.0) + 0.03 * fmin(working, 4);
  return v;
}

static void begin(Bot* t, int e, bool first) {
  M m{t->b, e};
  Env& v = t->env[e];
  match_reset(m);
  v.practice = v.rng.p(t->practice);
  if (v.practice) {
    bool banked = t->bank_n && v.rng.p(t->from_bank) && take(t, e, v.rng.n(t->bank_n));
    if (!banked) bot_start(m, &v.rng, t->near_home);
  }
  v.limit = v.practice ? t->practice_steps / 3 + v.rng.n(t->practice_steps) : t->match_steps;
  v.steps = first ? v.rng.n(v.limit) / 2 : 0;
  const int style = v.script.style;
  v.script = Script();
  v.script.style = style;
  const int other = v.first.style;
  v.first = Script();
  v.first.style = other;
  for (int p = 0; p < 2; p++) {
    v.prev[p] = 0;
    v.delay[p] = v.rng.p(t->delays) ? 1 + v.rng.n(MAX_DELAY) : 0;
    memset(v.queue[p], 0, sizeof(v.queue[p]));
    for (int d = 0; d <= MAX_DELAY; d++) v.queue[p][d][5] = 9;  // no turn, looking ahead
    v.phi[p] = promise(m, p);
    v.health[p] = m.health(p);
    v.points[p] = m.points(p);
    v.deaths[p] = m.deaths(p);
    v.falls[p] = m.falls(p);
  }
}

static void see(Bot* t, int e, float* vec, u8* near_, u8* far_, u8* mask, int32_t* aux) {
  M m{t->b, e};
  Env& v = t->env[e];
  for (int p = 0; p < 2; p++) {
    bot_vec(m, p, v.practice, v.delay[p], vec + p * VEC_MAX);
    bot_grid(m, p, near_ + p * GRID, far_ + p * FAR);
    bot_mask(m, p, mask + p * (USES + 1));
    Side s{p};
    const int q = 1 - p;
    int x = (int)floor((lround(s.x(m.pos(q)[0])) + 4) / 1.5), z = (int)lround(s.z(m.pos(q)[2])) + 12;
    int32_t* a = aux + p * AUX;
    a[0] = x < 0 ? 0 : (x > 31 ? 31 : x);
    a[1] = z < 0 ? 0 : (z > 23 ? 23 : z);
    a[2] = (int32_t)m.item(q);
    a[3] = m.mem_seen(p);
  }
}

API int bot_sizes(int32_t* out) {
  const int v[] = {HEADS, VEC_MAX, GRID, FAR, USES + 1, AUX, REWARDS, STYLES, MOVES, JUMPS, USES, YAWS, PITCHES, DECISION, CODES};
  for (size_t i = 0; i < sizeof(v) / sizeof(v[0]); i++) out[i] = v[i];
  return sizeof(v) / sizeof(v[0]);
}

API Bot* bot_new(Batch* b, uint64_t seed, int bank) {
  Bot* t = new Bot();
  t->b = b;
  t->env.resize(b->E);
  collect(t);
  t->bank_n = bank;
  t->bank.resize((size_t)bank * t->state);
  t->full.assign(bank, 0);
  for (int e = 0; e < b->E; e++) t->env[e].rng.s = (seed + 1) * 0x9E3779B97F4A7C15ULL ^ ((uint64_t)(e + 1) * 0xD1B54A32D192ED03ULL);
  return t;
}

API void bot_free(Bot* t) { delete t; }

API void bot_settings(Bot* t, const double* v) {
  t->practice = v[0], t->near_home = v[1], t->from_bank = v[2], t->delays = v[3], t->gamma = v[4];
  t->match_steps = (int)v[5], t->practice_steps = (int)v[6];
}

// Scripts play both sides and what they choose is written down. style (E, 2), or null to end it.
API void bot_teach(Bot* t, const int32_t* style, double slips) {
  t->slips = slips;
  t->lesson.assign(style ? (size_t)t->b->E * 2 * HEADS : 0, 0);
  for (int e = 0; e < t->b->E; e++) {
    t->env[e].first = t->env[e].script = Script();
    if (style) t->env[e].first.style = style[e * 2], t->env[e].script.style = style[e * 2 + 1];
  }
}

API void bot_lesson(Bot* t, int32_t* out) { memcpy(out, t->lesson.data(), t->lesson.size() * sizeof(int32_t)); }

// style: 0 the network plays player 2, else a script does.
API void bot_reset(Bot* t, const int32_t* style, float* vec, u8* near_, u8* far_, u8* mask, int32_t* aux) {
#pragma omp parallel for schedule(dynamic, 8)
  for (int e = 0; e < t->b->E; e++) {
    t->env[e].script.style = style[e];
    begin(t, e, true);
    memory_update(M{t->b, e}, 0);
    see(t, e, vec + (i64)e * 2 * VEC_MAX, near_ + (i64)e * 2 * GRID, far_ + (i64)e * 2 * FAR, mask + (i64)e * 2 * (USES + 1), aux + e * 2 * AUX);
  }
}

// rew (E, 2, 3): the match, captures, hints. done: 0 on, 1 / 2 player 1 / 2 won, 3 full match out of
// time, 4 practice out of time. info (E, 2): was it practice, how many choices it lasted.
API void bot_step(Bot* t, const int32_t* act, const int32_t* style, float* vec, u8* near_, u8* far_, u8* mask, int32_t* aux,
                  float* rew, u8* done, int32_t* info, int32_t* did) {
#pragma omp parallel for schedule(dynamic, 8)
  for (int e = 0; e < t->b->E; e++) {
    M m{t->b, e};
    Env& v = t->env[e];
    Choice c[2];
    for (int p = 0; p < 2; p++) {
      memmove(v.queue[p][1], v.queue[p][0], sizeof(int32_t) * HEADS * MAX_DELAY);
      memcpy(v.queue[p][0], act + ((i64)e * 2 + p) * HEADS, sizeof(int32_t) * HEADS);
      if (!t->lesson.empty()) {
        int32_t* a = &t->lesson[((size_t)e * 2 + p) * HEADS];
        bot_script(m, p, p ? &v.script : &v.first, &v.rng, &c[p]);
        bot_encode(m, p, c[p], a);
        int32_t did_[HEADS];
        memcpy(did_, a, sizeof(did_));
        if (v.rng.p(t->slips)) did_[0] = v.rng.n(MOVES), did_[1] = v.rng.n(3) == 0, did_[4] = v.rng.n(YAWS), did_[5] = v.rng.n(PITCHES);
        bot_decode(m, p, did_, &c[p]);
      } else if (p == 1 && v.script.style > 0)
        bot_script(m, p, &v.script, &v.rng, &c[p]);
      else
        bot_decode(m, p, v.queue[p][v.delay[p]], &c[p]);
      did[e * 2 + p] = c[p].use;
    }
    bot_play(m, c, v.prev);
    memory_update(m, DECISION * DT);
    v.steps++;
    float* w = rew + (i64)e * 2 * REWARDS;
    for (int i = 0; i < 2 * REWARDS; i++) w[i] = 0;
    double hint[2] = {0, 0};
    for (int p = 0; p < 2; p++) {
      const int q = 1 - p;
      const i64 got = m.points(p) - v.points[p];
      if (got > 0) w[p * REWARDS + 1] += 1, w[q * REWARDS + 1] -= 1;
      const double phi = promise(m, p);
      hint[p] += got != 0 || m.points(q) != v.points[q] ? 0 : t->gamma * phi - v.phi[p];
      const i64 died = m.deaths(p) - v.deaths[p];
      if (died > 0)
        hint[p] -= 0.05;
      else if (m.health(p) < v.health[p])
        hint[p] -= 0.02 * (v.health[p] - m.health(p)) / 20;
      v.phi[p] = phi;
      v.health[p] = m.health(p);
      v.deaths[p] = m.deaths(p);
      v.falls[p] = m.falls(p);
    }
    for (int p = 0; p < 2; p++) v.points[p] = m.points(p);
    w[2] = (float)(hint[0] - hint[1]);
    w[REWARDS + 2] = (float)(hint[1] - hint[0]);
    int end = 0;
    if (m.points(0) >= CAPTURES_TO_WIN || m.points(1) >= CAPTURES_TO_WIN) {
      end = m.points(0) >= CAPTURES_TO_WIN ? 1 : 2;
      w[0] = end == 1 ? 1.0f : -1.0f;
      w[REWARDS] = -w[0];
    } else if (v.steps >= v.limit) {
      end = v.practice ? 4 : 3;
      if (end == 3) w[0] = w[REWARDS] = -0.5f;
    } else if (t->bank_n && v.rng.p(0.0008) && m.pending(0) + m.pending(1) == 0) {
      keep(t, e, v.rng.n(t->bank_n));
    }
    done[e] = (u8)end;
    info[e * 2] = v.practice;
    info[e * 2 + 1] = v.steps;
    if (end) {
      if (t->lesson.empty()) v.script.style = style[e];
      begin(t, e, false);
      memory_update(m, 0);
    }
    see(t, e, vec + (i64)e * 2 * VEC_MAX, near_ + (i64)e * 2 * GRID, far_ + (i64)e * 2 * FAR, mask + (i64)e * 2 * (USES + 1), aux + e * 2 * AUX);
  }
}

// A match played elsewhere (the real game), whose state Python put into the arrays: what each player sees
// now, `seconds` after the last look. first: a new match, so nothing is remembered.
API void bot_look(Bot* t, double seconds, int first, float* vec, u8* near_, u8* far_, u8* mask, int32_t* aux) {
  for (int e = 0; e < t->b->E; e++) {
    M m{t->b, e};
    for (int p = 0; p < 2; p++) update_build_ray(m, p);
    if (first) memory_reset(m);
    memory_update(m, first ? 0 : seconds);
    see(t, e, vec + (i64)e * 2 * VEC_MAX, near_ + (i64)e * 2 * GRID, far_ + (i64)e * 2 * FAR, mask + (i64)e * 2 * (USES + 1), aux + e * 2 * AUX);
  }
}

// Player p's choice in match 0 as the keys of the next DECISION ticks.
API void bot_press(Bot* t, int p, const int32_t* act, int prev, int64_t* bits, double* dyaw, double* dpitch) {
  M m{t->b, 0};
  Choice c;
  bot_decode(m, p, act, &c);
  bot_keys(m, p, c, prev, bits, dyaw, dpitch);
}

// Test help: how many numbers bot_vec really writes.
API int bot_vec_used(Batch* b) {
  std::vector<float> v(4096);
  return bot_vec(M{b, 0}, 0, false, 0, v.data());
}
