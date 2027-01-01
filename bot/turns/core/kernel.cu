// The game and the search on the graphics card: one thread a game. bot/game.py calls these.
// On the processor (the page, so it never waits for a training run) g++ compiles the same file and bot/game.py calls a game at a time.
#include "rules.h"
#ifdef __CUDACC_RTC__
#define K extern "C" __global__ void
#else
#define __device__ static
static struct { int x; } blockIdx={0},blockDim={1};
extern "C" { __declspec(dllexport) struct { int x; } threadIdx={0}; }
#define K extern "C" __declspec(dllexport) void
#endif
#define OUT (ACTS+1)                    // the actions, and a lost toss as its own branch of HIT
#define LOST ACTS
struct Node { S s; float p[ACTS]; float w[OUT]; u16 n[OUT]; u16 kid[OUT]; float v,r,f; int up; u8 by,end; };
#define GAME const int g=blockIdx.x*blockDim.x+threadIdx.x; if(g>=B) return;

__device__ inline Rng seeded(int g,u32 seed){ Rng r; r.s=mix(seed*0x9E3779B1u+g*0x85ebca77u); return r; }

#define AT(m) (int)((const u8*)&a.m-(const u8*)&a)
K k_sizes(int* o){ if(blockIdx.x+threadIdx.x) return; S a; o[0]=sizeof(S); o[1]=sizeof(Node); o[2]=ACTS; o[3]=PLANES; o[12]=SEEN; o[4]=L; o[5]=W;
  o[6]=AT(score); o[7]=AT(turn); o[8]=AT(t); o[9]=AT(falls); o[10]=AT(fs); o[11]=AT(done); o[13]=AT(set); o[14]=SETS; o[15]=AT(own); o[16]=AT(bricks); }
// A fresh game; with `wild`, most start some way into a scripted one, so the bot also learns boards it would not build yet.
__device__ inline void fresh(S& s,Rng& r,int wild){ init(s,rnd(r));
  if(wild&&rf(r)<.6f){ int n=rnd(r)%wild; for(int i=0;i<n;i++){ play(s,script(s,r),rnd(r)>>31); if(s.done) init(s,rnd(r)); } s.score[0]=s.score[1]=0; s.since=0; } }
K k_init(int B,S* s,const u8* sets,u32 seed,int wild){ GAME Rng r=seeded(g,seed); for(int i=0;i<SETS;i++) s[g].set[i]=sets[g*SETS+i]; fresh(s[g],r,wild); }
K k_encode(int B,const S* s,u8* o){ GAME encode(s[g],o+(size_t)g*SEEN); }
K k_legal(int B,const S* s,u8* o){ GAME for(int a=0;a<ACTS;a++) o[g*ACTS+a]=legal(s[g],turned(a,s[g].turn)); }
K k_script(int B,const S* s,int* act,u32 seed){ GAME Rng r=seeded(g,seed); act[g]=turned(script(s[g],r),s[g].turn); }
// coin: the chance in 100 that player 0 wins a toss (null: 50). wild: below 0 a finished game stays, else it starts again.
// act is in the mover's own view. res: 0 nothing, 1 the mover captured, 2 the other one did, 3 a draw. flip: the turn passed on.
K k_play(int B,S* s,const int* act,u8* res,u8* flip,u32 seed,int wild,const u8* coin){ GAME Rng r=seeded(g,seed); S& q=s[g]; int p=q.turn;
  if(q.done){ res[g]=flip[g]=0; return; }
  int c=play(q,turned(act[g],p),coin?(rf(r)*100<coin[g])==(p==0):rnd(r)>>31); res[g]=c?(c-1==p?1:2):q.done?3:0; flip[g]=q.turn!=p;
  if(q.done&&wild>=0) fresh(q,r,wild); }

K k_open(int B,int N,Node* t,const S* s){ GAME Node& a=t[(size_t)g*N]; a.s=s[g]; }
__device__ inline void fill(Node& a,const float* lo,float v){
  for(int i=0;i<ACTS;i++) a.p[i]=legal(a.s,turned(i,a.s.turn))?lo[i]:-1e9f;
  for(int i=0;i<OUT;i++){ a.w[i]=0; a.n[i]=0; a.kid[i]=0; } a.v=v; }
K k_root(int B,int N,Node* t,const float* lo,const float* v,float* gum,float noise,u32 seed,const u8* ban){ GAME Node& a=t[(size_t)g*N];
  fill(a,lo+g*ACTS,v[g]); if(ban) for(int i=0;i<ACTS;i++) if(ban[g*ACTS+i]) a.p[i]=-1e9f; a.up=-1; a.end=0; Rng r=seeded(g,seed);
  for(int i=0;i<ACTS;i++) gum[g*ACTS+i]=noise*-logf(-logf(rf(r)*.999998f+1e-6f)); }

__device__ inline int count(const Node& a,int i){ return a.n[i]+(i==HIT?a.n[LOST]:0); }
__device__ inline float qual(const Node& a,int i){
  if(i!=HIT) return a.w[i]/a.n[i];
  float x=a.n[HIT]?a.w[HIT]/a.n[HIT]:a.v,y=a.n[LOST]?a.w[LOST]/a.n[LOST]:a.v; return .5f*(x+y); }
// logits + what the search found (Gumbel AlphaZero's completed values); returns the visits in all
__device__ inline int improved(const Node& a,float* o,float scale,float& vmix){
  int sum=0,most=0; float top=-1e9f; for(int i=0;i<ACTS;i++){ int n=count(a,i); sum+=n; if(n>most) most=n; if(a.p[i]>top) top=a.p[i]; }
  float pq=0,ps=1e-9f; for(int i=0;i<ACTS;i++) if(count(a,i)){ float p=expf(a.p[i]-top); ps+=p; pq+=p*qual(a,i); }
  vmix=sum?(a.v+sum*pq/ps)/(1+sum):a.v; float c=(50+most)*scale;
  for(int i=0;i<ACTS;i++) o[i]=a.p[i]<-1e8f?-1e9f:a.p[i]+c*(count(a,i)?qual(a,i):vmix);
  return sum; }
K k_select(int B,int N,Node* t,const float* gum,const int* plan,int M,int sims,int i,float scale,float gamma,int* leaf,u8* planes,u32 seed){ GAME
  Node* T=t+(size_t)g*N; int at=0; float o[ACTS],vm; Rng r=seeded(g,seed);
  for(;;){ Node& a=T[at]; int best=-1; float bv=-3e9f; int sum=improved(a,o,scale,vm);
    if(at==0){ int can=0; for(int k=0;k<ACTS;k++) can+=a.p[k]>-1e8f; int want=plan[(can<M?can:M)*sims+i];
      for(int pass=0;pass<2&&best<0;pass++) for(int k=0;k<ACTS;k++) if(a.p[k]>-1e8f&&(pass||count(a,k)==want)){ float x=o[k]+gum[g*ACTS+k]; if(x>bv){ bv=x; best=k; } } }
    else { float top=-1e9f,z=0; for(int k=0;k<ACTS;k++) if(o[k]>top) top=o[k];
      for(int k=0;k<ACTS;k++) if(a.p[k]>-1e8f) z+=expf(o[k]-top);
      for(int k=0;k<ACTS;k++) if(a.p[k]>-1e8f){ float x=expf(o[k]-top)/z-count(a,k)/(1.f+sum); if(x>bv){ bv=x; best=k; } } }
    if(best<0) best=STAY;                                  // a finished game
    int slot=best; if(best==HIT) slot=a.n[HIT]<a.n[LOST]||(a.n[HIT]==a.n[LOST]&&rnd(r)>>31)?HIT:LOST;
    int k=a.kid[slot];
    if(k){ at=k; if(T[k].end) break; continue; }
    k=i+1; a.kid[slot]=(u16)k; Node& b=T[k]; b.s=a.s; b.up=at; b.by=(u8)slot; int p=a.s.turn;
    int c=play(b.s,turned(best,p),slot!=LOST); b.end=c||b.s.done; b.r=c?(c-1==p?1.f:-1.f):0.f;
    b.f=b.end?0.f:b.s.turn==p?1.f:-gamma; b.v=0; at=k; break; }
  leaf[g]=at; encode(T[at].s,planes+(size_t)g*SEEN); }
K k_back(int B,int N,Node* t,const int* leaf,const float* lo,const float* v){ GAME
  Node* T=t+(size_t)g*N; int at=leaf[g]; if(!T[at].end) fill(T[at],lo+g*ACTS,v[g]);
  float x=T[at].end?0.f:T[at].v;
  while(T[at].up>=0){ Node& b=T[at]; x=b.r+b.f*x; Node& a=T[b.up]; a.w[b.by]+=x; a.n[b.by]++; at=b.up; } }
// pi: the improved policy, act: the move to play, val: what the search thinks the position is worth, vis: visits
K k_done(int B,int N,Node* t,const float* gum,float scale,float* pi,int* act,float* val,int* vis){ GAME
  Node& a=t[(size_t)g*N]; float o[ACTS],vm; improved(a,o,scale,vm); int most=0,best=STAY; float bv=-3e9f,top=-1e9f,z=0;
  for(int k=0;k<ACTS;k++){ int n=count(a,k); if(n>most) most=n; if(o[k]>top) top=o[k]; if(vis) vis[g*ACTS+k]=n; }
  for(int k=0;k<ACTS;k++) if(a.p[k]>-1e8f){ z+=expf(o[k]-top); if(count(a,k)==most){ float x=o[k]+gum[g*ACTS+k]; if(x>bv){ bv=x; best=k; } } }
  for(int k=0;k<ACTS;k++) pi[g*ACTS+k]=a.p[k]>-1e8f?expf(o[k]-top)/z:0.f;
  act[g]=best; val[g]=vm; }
