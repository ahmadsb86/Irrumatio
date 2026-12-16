// env.Env._builds_stood_on in C++ (the slowest part of the reward on the CPU):
// a player standing on a piece it built, the first time since it went up.
#include <omp.h>

#include "rl.h"

using namespace irr;

#define API extern "C" __declspec(dllexport)

// stood (E, P) bool, seen_seq (E, P), build_bonus (E, 2) in/out; got (E, 2) out.
API void nrl_stood_on(Batch* b, u8* stood, i64* seen_seq, i64* build_bonus, i64 cap, u8* got) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++) {
    M m{b, e};
    const int P = b->P;
    u8* st = stood + (i64)e * P;
    i64* ss = seen_seq + (i64)e * P;
    for (int s = 0; s < P; s++) {
      if (m.seq(s) != ss[s]) st[s] = 0;
      ss[s] = m.seq(s);
    }
    for (int p = 0; p < 2; p++) {
      const float* pos = m.pos(p);
      float feet[3] = {pos[0] - 0.0f, pos[1] - 0.45f, pos[2] - 0.0f};
      int first = -1;
      if (m.on_floor(p))
        for (int s = 0; s < P && first < 0; s++) {
          if (m.kind(s) == EMPTY || m.owner(s) != p + 1 || st[s]) continue;
          const i64* c = m.cell(s);
          float drop = m.kind(s) == RAMP ? 0.55f : 0.05f;
          float d[3] = {((float)c[0] - 0.0f) - feet[0], ((float)c[1] - drop) - feet[1], ((float)c[2] - 0.0f) - feet[2]};
          if (std::sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]) < 0.75f) first = s;
        }
      bool g = first >= 0 && build_bonus[e * 2 + p] < cap;
      if (g) {
        st[first] = 1;
        build_bonus[e * 2 + p] += 1;
      }
      got[e * 2 + p] = g;
    }
  }
}
