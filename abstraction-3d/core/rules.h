// The base game's rules, one source for the GPU (NVRTC) and the CPU (g++).
// World: W x L columns, floor heights 0..H-1, one piece per (x, z, y) cell, exactly
// like the Godot registry: a floor keyed y has its top at y; a ramp keyed y rises
// from y-1 to y toward its direction. Heights below are in half levels (E = 2*y).
#pragma once
#ifdef __CUDACC_RTC__
#define HD __device__ inline
#else
#include <cstdint>
#include <cmath>
#include <cstring>
#define HD static inline
#endif
#include "mech.h"   // the variant's settings: only #defines
typedef unsigned int u32; typedef unsigned long long u64; typedef unsigned short u16; typedef unsigned char u8; typedef signed char i8;

#ifndef W
#define W 11
#endif
#ifndef L
#define L 17
#endif
#define H 5
#ifndef RESPAWN
#define RESPAWN 8        // 3 s at about 2.8 cells a second
#endif
#ifndef FLAG_RETURN
#define FLAG_RETURN 42   // 15 s
#endif
#ifndef STALE
#define STALE 200        // turns without a capture: draw
#endif
#ifndef WIN
#define WIN 3
#endif
#define CELLS (W*L)
#define CX (W/2)

struct Rng { u32 s; };
HD u32 rnd(Rng& r){ u32 x=r.s; x^=x<<13; x^=x>>17; x^=x<<5; r.s=x; return x*0x9E3779B1u; }
HD u32 rn(Rng& r,u32 n){ return (u32)(((u64)rnd(r)*n)>>32); }
HD float rf(Rng& r){ return (rnd(r)>>8)*(1.0f/16777216.0f); }
HD u32 mix(u32 h){ h^=h>>16; h*=0x85ebca6bu; h^=h>>13; h*=0xc2b2ae35u; h^=h>>16; return h; }

struct Pl { i8 x,z,y; u8 out; };                 // out: turns until respawn, 0 = on the map
struct Fl { i8 x,z,y; u8 st; u8 tm; };           // st: 0 home, 1 carried, 2 dropped
#ifdef LIFE
#define QN (LIFE*2>250?250:LIFE*2)
#elif defined(OLDEST)
#define QN (CAP+5)
#endif
#ifdef CAP
#define ST_CAP u8 cnt[2];
#else
#define ST_CAP
#endif
#ifdef QN
struct Qe { u16 cell, t; };
#define ST_Q Qe q[2][QN]; u8 qn[2];     // each player's pieces, oldest first
#else
#define ST_Q
#endif
#ifdef SCAR
struct Sc { u16 cell,till; };
#define ST_SC Sc sc[16]; u8 sn;          // spots where nothing can be built yet
#else
#define ST_SC
#endif
#ifdef CHARGE
#ifndef STORE
#define STORE 6
#endif
#define ST_CH u8 ch[2];                 // builds in hand; one comes back every CHARGE turns
#else
#define ST_CH
#endif
#ifndef EXTRA
#define EXTRA 3                         // builds a turn besides the piece walked onto
#endif
#define MECH_STATE ST_CAP ST_Q ST_SC ST_CH
struct S { u32 c[CELLS]; Pl p[2]; Fl f[2]; u8 score[2]; u8 done; u8 win; u16 t; u16 since; MECH_STATE };

// directions: 0 +x, 1 -x, 2 +z, 3 -z, then diagonals; 8 = own column
HD int DX(int d){ return d==0||d==4||d==5?1:d==1||d==6||d==7?-1:0; }
HD int DZ(int d){ return d==2?1:d==3?-1:d==4||d==6?1:d==5||d==7?-1:0; }
HD int opp(int d){ return d^1; }                 // orthogonal only
HD bool in(int x,int z){ return x>=0&&x<W&&z>=0&&z<L; }
HD int iabs(int a){ return a<0?-a:a; }
HD int imax(int a,int b){ return a>b?a:b; }
HD int homeZ(int p){ return p?L-1:0; }

#define NONE 0
#define FLOOR 1
#define RAMP 2   // RAMP + direction 0..3
HD int pc(u32 c,int y){ return (y<0||y>=H)?0:(int)((c>>(3*y))&7); }
HD int get(const S& s,int x,int z,int y){ return in(x,z)?pc(s.c[z*W+x],y):0; }
HD int owner(const S& s,int x,int z,int y){ return (s.c[z*W+x]>>(15+y))&1; }
HD void put(S& s,int x,int z,int y,int t,int who){ u32& c=s.c[z*W+x]; c=(c&~(7u<<(3*y))&~(1u<<(15+y)))|((u32)t<<(3*y))|((u32)who<<(15+y)); }
HD bool isHome(int x,int z,int y){ return y==0&&x==CX&&(z==0||z==L-1); }

// Height (half levels) at which a body on piece t (key y) leaves toward d.
HD int exitE(int t,int y,int d){ if(t<RAMP) return 2*y; int r=t-RAMP; return d==r?2*y:d==opp(r)?2*y-2:2*y-1; }
// Entering column c at height E moving toward d. Returns the key landed on,
// -1 = nothing there (void), -2 = something in the way.
HD int topBit(u32 v){
#ifdef __CUDACC_RTC__
  return 31-__clz(v);
#else
  return 31-__builtin_clz(v);
#endif
}
HD int enter(u32 c,int E,int d){
  u32 m=(c|c>>1|c>>2)&0x1249u;                    // one bit per occupied level
  while(m){ int b=topBit(m); m^=1u<<b; int y=b/3,t=(c>>b)&7;
    if(t==FLOOR){ if(2*y<=E) return y; if(2*y==E+1) return -2; }
    else { int r=t-RAMP; int T=d>3?2*y:d==r?2*y-2:d==opp(r)?2*y:2*y-1;
      if(T<=E) return y; if(2*y-2<=E+1) return -2; }
  } return -1; }
// Where a step from (x,z,y) toward d ends: key, or -1 void, -2 blocked.
HD int step(const S& s,int x,int z,int y,int d){
  int nx=x+DX(d),nz=z+DZ(d); if(!in(nx,nz)) return -2;
  int t=get(s,x,z,y); int E=exitE(t,y,d);
  if(d>3){ if(t!=FLOOR) return -2;
    if(enter(s.c[z*W+nx],E,DX(d)>0?0:1)==-2||enter(s.c[nz*W+x],E,DZ(d)>0?2:3)==-2) return -2; }
  return enter(s.c[nz*W+nx],E,d); }

// The game's connection rules (PlacementRules.candidates).
// The piece at a cell; with OWNLINK, only pieces of `who` count as something to build onto.
HD int mine(const S& s,int x,int z,int y,int who){
  int t=get(s,x,z,y);
#ifdef OWNLINK
  if(t&&who>=0&&owner(s,x,z,y)!=who) return 0;
#endif
  return t; }
HD bool connects(const S& s,int x,int z,int y,int t,int who){
  if(t==FLOOR){ for(int a=0;a<4;a++){ int nx=x+DX(a),nz=z+DZ(a);
      int n=mine(s,nx,nz,y,who); if(n==FLOOR) return true;
      if(n>=RAMP&&n-RAMP==opp(a)) return true;              // a ramp's high end
      if(mine(s,nx,nz,y+1,who)==RAMP+a) return true; }            // a ramp's low end
    return false; }
  int f=t-RAMP; if(mine(s,x,z,y-1,who)==FLOOR) return true;
  int bx=x-DX(f),bz=z-DZ(f); int n=mine(s,bx,bz,y-1,who); if(n==FLOOR||n==t) return true;
  return mine(s,x+DX(f),z+DZ(f),y+1,who)==t; }
HD bool scarred(const S& s,int x,int z,int y){
#ifdef SCAR
  int c=(z*W+x)*H+y; for(int i=0;i<16;i++) if(s.sc[i].cell==c&&s.sc[i].till>s.t) return true;
#endif
  return false; }
HD bool canBuild(const S& s,int x,int z,int y,int t,int who=-1){
  if(!in(x,z)||y<0||y>=H||(t>=RAMP&&y<1)) return false;
  if(get(s,x,z,y)||scarred(s,x,z,y)) return false;
  if(t>=RAMP) for(int q=0;q<2;q++) if(!s.p[q].out&&s.p[q].x==x&&s.p[q].z==z&&s.p[q].y==y-1) return false;
  return connects(s,x,z,y,t,who); }

// An action: main move, attack flag, up to 3 extra builds (all in reach).
// bits 0-1 kind (0 stay, 1 walk, 2 break, 3 mechanism), 2-5 direction, 6-7 mode / level,
// 8 attack, 9-10 build count, then 9 bits a build: column 4, level 2, type 3.
typedef u64 Act;
HD int aKind(Act a){return a&3;} HD int aDir(Act a){return (a>>2)&15;} HD int aMode(Act a){return (a>>6)&3;}
HD int aAtk(Act a){return (a>>8)&1;} HD int aNb(Act a){return (a>>9)&3;} HD int aB(Act a,int i){return (int)((a>>(11+9*i))&511);}
HD Act mk(int k,int d,int m,int atk){ return (Act)(k|(d<<2)|(m<<6)|(atk<<8)); }
HD Act addB(Act a,int col,int lv,int t){ int n=aNb(a); if(n==3) return a; return (a+(1ull<<9))|((Act)(col|(lv<<4)|(t<<6))<<(11+9*n)); }

struct Pend { u8 x,z,y,t; };
HD int stock(const S& s,int p){   // pieces p may still place
#if defined(CAP)&&!defined(OLDEST)
  return CAP-s.cnt[p];
#elif defined(CHARGE)
  return s.ch[p];
#else
  return 99;
#endif
}
// One player's builds for the turn, checked in order on a scratch copy of the map.
HD int plan(const S& s,S& w,int p,Act a,Pend* o){
  int n=0; const Pl& q=s.p[p]; if(q.out) return 0; int left=stock(s,p);
  for(int i=0;i<aNb(a)&&n<EXTRA;i++){ int b=aB(a,i); int d=b&15,y=q.y-1+((b>>4)&3),t=(b>>6)&7; if(d>8||t<1||t>5) continue;
    int x=q.x+DX(d),z=q.z+DZ(d);
    if(n<left&&canBuild(w,x,z,y,t,p)){ put(w,x,z,y,t,p); o[n].x=x;o[n].z=z;o[n].y=y;o[n].t=t;n++; } }
  if(aKind(a)==1){ int d=aDir(a),m=aMode(a); int x=q.x+DX(d),z=q.z+DZ(d); int E=exitE(get(w,q.x,q.z,q.y),q.y,d);
    if(!(E&1)&&m!=1){ int t=m==0?FLOOR:RAMP+d,y=E/2+(m==2); 
      if(n<left&&(m==0||d<4)&&canBuild(w,x,z,y,t,p)){ put(w,x,z,y,t,p); o[n].x=x;o[n].z=z;o[n].y=y;o[n].t=t;n++; } } }
  return n; }

HD void sendHome(S& s,int f){ s.f[f].st=0; s.f[f].x=CX; s.f[f].z=homeZ(f); s.f[f].y=0; s.f[f].tm=0; }
HD void knockOut(S& s,int p,bool overVoid){
  Fl& f=s.f[1-p];
  if(f.st==1){ if(overVoid) sendHome(s,1-p); else { f.st=2; f.x=s.p[p].x; f.z=s.p[p].z; f.y=s.p[p].y; f.tm=FLAG_RETURN; } }
  s.p[p].out=RESPAWN; }
HD void spawn(S& s,int p){ s.p[p].x=CX; s.p[p].z=homeZ(p); s.p[p].y=0; s.p[p].out=0; }

// Can a hit reach from a to b? Same column, or an unblocked step, at most a level apart.
HD bool reach(const S& s,const Pl& a,const Pl& b){
  if(imax(iabs(a.x-b.x),iabs(a.z-b.z))>1) return false;
  if(iabs(a.y-b.y)>1) return false;
  if(a.x==b.x&&a.z==b.z) return a.y==b.y;
  for(int d=0;d<8;d++) if(a.x+DX(d)==b.x&&a.z+DZ(d)==b.z){
    if(step(s,a.x,a.z,a.y,d)==b.y) return true;
    int o=d<4?opp(d):11-d; return step(s,b.x,b.z,b.y,o)==a.y; }
  return false; }

#include "hooks.h"

HD void init(S& s){
  for(int i=0;i<CELLS;i++) s.c[i]=0;
  s.score[0]=s.score[1]=0; s.done=0; s.win=2; s.t=0; s.since=0;
  for(int p=0;p<2;p++){ put(s,CX,homeZ(p),0,FLOOR,p); spawn(s,p); sendHome(s,p); }
  mechInit(s); }

HD void settle(S& s,int p){ // fall if the piece underfoot is gone
  Pl& q=s.p[p]; if(q.out||get(s,q.x,q.z,q.y)) return;
  int y=q.y; while(y>=0&&!get(s,q.x,q.z,y)) y--;
  if(y<0) knockOut(s,p,true); else q.y=y; }

// Plays one turn. toss: chance that player 0 wins a duel. Returns bits: 1 a duel
// happened, 2 player 0 won it, 4 capture by 0, 8 capture by 1.
HD int turn(S& s,Act a0,Act a1,float toss,Rng& r){
  int ev=0; Act a[2]={a0,a1};
  // builds: planned apart, then merged; two different pieces for one cell cancel out
  { Pend o[2][4]; int n[2];
    for(int p=0;p<2;p++){ n[p]=plan(s,s,p,a[p],o[p]); for(int i=0;i<n[p];i++) put(s,o[p][i].x,o[p][i].z,o[p][i].y,0,0); }
    int own=rnd(r)>>31;
    for(int i=0;i<n[0];i++) for(int j=0;j<n[1];j++) if(o[0][i].t&&o[1][j].t&&o[0][i].x==o[1][j].x&&o[0][i].z==o[1][j].z&&o[0][i].y==o[1][j].y){
      if(o[0][i].t!=o[1][j].t) o[0][i].t=o[1][j].t=0; else if(own) o[0][i].t=0; else o[1][j].t=0; }
    for(int p=0;p<2;p++) for(int i=0;i<n[p];i++) if(o[p][i].t){ put(s,o[p][i].x,o[p][i].z,o[p][i].y,o[p][i].t,p); mechBuilt(s,p,o[p][i].x,o[p][i].z,o[p][i].y); } }
  mechBeforeMove(s,a,r);
  // moves, both from the same map
  { int ny[2]={-9,-9}; for(int p=0;p<2;p++) if(!s.p[p].out&&aKind(a[p])==1&&aDir(a[p])<8) ny[p]=step(s,s.p[p].x,s.p[p].z,s.p[p].y,aDir(a[p]));
    for(int p=0;p<2;p++) if(ny[p]>=0){ int d=aDir(a[p]); s.p[p].x+=DX(d); s.p[p].z+=DZ(d); s.p[p].y=ny[p]; } }
  // breaks, then falls
  bool broke=false;
  for(int p=0;p<2;p++) if(!s.p[p].out&&aKind(a[p])==2){ int d=aDir(a[p]),y=s.p[p].y-1+aMode(a[p]); if(d>8) continue;
    int x=s.p[p].x+DX(d),z=s.p[p].z+DZ(d); if(in(x,z)&&y>=0&&y<H&&!isHome(x,z,y)&&get(s,x,z,y)){ breakPiece(s,x,z,y); broke=true; } }
  mechAfterMove(s,broke);
  for(int p=0;p<2;p++) settle(s,p);
  for(int f=0;f<2;f++) if(s.f[f].st==2){ int y=s.f[f].y; while(y>=0&&!get(s,s.f[f].x,s.f[f].z,y)) y--; if(y<0) sendHome(s,f); else s.f[f].y=y; }
  // duel
  if(!s.p[0].out&&!s.p[1].out&&(aAtk(a[0])||aAtk(a[1]))&&reach(s,s.p[0],s.p[1])){
    float w=mechDuel(s,toss); bool w0=rf(r)<w; ev|=1|(w0?2:0); mechLose(s,w0?1:0); }
  // flags
  for(int p=0;p<2;p++){ Pl& q=s.p[p]; if(q.out) continue;
    Fl& e=s.f[1-p]; Fl& m=s.f[p];
    if(m.st==2&&m.x==q.x&&m.z==q.z&&m.y==q.y) sendHome(s,p);
    if(e.st!=1&&e.x==q.x&&e.z==q.z&&e.y==q.y) e.st=1; }
  int cap=0; for(int p=0;p<2;p++) if(!s.p[p].out&&mechScores(s,p)) cap|=1<<p;
  for(int f=0;f<2;f++) if(s.f[f].st==2&&--s.f[f].tm==0) sendHome(s,f);
  for(int p=0;p<2;p++) if(s.p[p].out&&--s.p[p].out==0) spawn(s,p);
  s.t++; s.since++;
  if(cap){ ev|=cap<<2; for(int p=0;p<2;p++) if(cap>>p&1) s.score[p]++; s.since=0;
    for(int p=0;p<2;p++){ spawn(s,p); sendHome(s,p); } mechPoint(s);
    if(s.score[0]>=WIN||s.score[1]>=WIN){ s.done=1; s.win=s.score[0]==s.score[1]?2:s.score[0]>s.score[1]?0:1; } }
  else if(s.since>=STALE){ s.done=2; s.win=s.score[0]==s.score[1]?2:s.score[0]>s.score[1]?0:1; }
  return ev; }
