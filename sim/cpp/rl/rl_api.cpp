// The C interface rl/nmenv.py loads with ctypes: the macro bot's per-decision
// and per-tick work over a whole batch, one match per thread (OpenMP).
#include <omp.h>

#include <string>

#include "rl.h"

using namespace irr;
using namespace irr::rl;

#define API extern "C" __declspec(dllexport)

API const char* nrl_fields() {
  static std::string s;
  if (s.empty()) {
#define RL_DESC(name, T, dt, shape) s += std::string(#name) + ":" + dt + ":" + shape + ";";
    RL_FIELDS(RL_DESC)
#undef RL_DESC
  }
  return s.c_str();
}

API const char* nrl_sizes() {
  static std::string s;
  if (s.empty())
    s = std::to_string(OBS_SIZE) + "," + std::to_string(COUNT) + "," + std::to_string(NG) + "," +
        std::to_string(FLAT_SIZE) + "," + std::to_string(GRID_SIZE) + "," + std::to_string(ARENA_SIZE);
  return s.c_str();
}

API RL* nrl_new() { return new RL(); }
API void nrl_free(RL* r) { delete r; }

API void nrl_bind(RL* r, void** ptrs) {
  int i = 0;
#define RL_BIND(name, T, dt, shape) r->name = (T*)ptrs[i++];
  RL_FIELDS(RL_BIND)
#undef RL_BIND
}

// Memory update (when `memory`), then the planner and (when obs) the observation.
API void nrl_observe(Batch* b, RL* r, double seconds, int memory, const float* round_frac, const i64* last_option,
                     float* obs) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) {
    M m{b, e};
    if (memory) memory_update(m, seconds);
    for (int p = 0; p < 2; p++) {
      R row{r, e * 2 + p};
      planner_observe(m, row, p);
      if (obs) mobs_observe(m, row, p, round_frac[e], last_option[e * 2 + p], obs + (i64)(e * 2 + p) * OBS_SIZE);
    }
  }
}

// Plans of the chosen options (E, 2) and the pilot's start.
API void nrl_begin(Batch* b, RL* r, const i64* option) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) {
      R row{r, e * 2 + p};
      plan(M{b, e}, row, p, option[e * 2 + p]);
      pilot_start(row);
    }
}

// The pilot's inputs for tick k without stepping (parity tests): t_bits / t_dyaw / t_dpitch.
API void nrl_pilot_tick(Batch* b, RL* r, int k) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) {
      int i = e * 2 + p;
      pilot_tick(M{b, e}, R{r, i}, p, k, &r->t_bits[i], &r->t_dyaw[i], &r->t_dpitch[i]);
    }
}

// Ticks k0..k1-1 of a decision (MacroEnv.step's loop): macro rows follow the
// pilot; other rows play an old-style action, re-picked every REPEAT ticks by
// the scripted bot low_kind (>= 0), or taken from low_act (E, 2, 5) (Python's
// low()) when given, else they keep the pilot (a WAIT plan). last_action
// (E, 2, 5), last_hit (E, 2) and ticks (E,) are env.Env's; clock0 its clock.
API void nrl_ticks(Batch* b, RL* r, int k0, int k1, const u8* macro_rows, const i64* low_kind, const i64* low_act,
                   i64* last_action, i64* last_hit, i64* ticks, i64 clock0) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) {
    M m{b, e};
    for (int k = k0; k < k1; k++) {
      i64 bits[2];
      double dy[2], dp[2];
      for (int p = 0; p < 2; p++) {
        int i = e * 2 + p;
        float fy = 0, fp = 0;
        bool low = !macro_rows[i] && ((low_kind && low_kind[i] >= 0) || low_act);
        if (!low) {
          pilot_tick(m, R{r, i}, p, k, &bits[p], &fy, &fp);
        } else {
          i64* a = last_action + (i64)i * 5;
          if (k % REPEAT == 0) {
            if (low_kind && low_kind[i] >= 0)
              bot_act(m, (int)low_kind[i], p, a);
            else
              for (int j = 0; j < 5; j++) a[j] = low_act[(i64)i * 5 + j];
          }
          decode(a, k % REPEAT == 0, &bits[p], &fy, &fp);
        }
        r->t_bits[i] = bits[p];
        r->t_dyaw[i] = fy;
        r->t_dpitch[i] = fp;
        dy[p] = fy;
        dp[p] = fp;
      }
      i64 h0[2] = {m.hits(0), m.hits(1)};
      match_step(m, bits, dy, dp);
      run_timers(m);
      i64 clock = clock0 + (k - k0) + 1;
      for (int p = 0; p < 2; p++)
        if (m.hits(p) > h0[p]) last_hit[e * 2 + (1 - p)] = clock;
      ticks[e] += 1;
    }
  }
}

API void nrl_set_threads(int n) { omp_set_num_threads(n > 0 ? n : omp_get_num_procs()); }
