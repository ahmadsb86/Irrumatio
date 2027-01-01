// Turn-based Irrumatio: the whole rule set, compiled for the graphics card (NVRTC) and, for the checks, by g++.
// The board is the game's arena seen from above: W squares across, L from spawn to spawn, and since the game
// allows one build per square there is one piece per square. Heights are in half levels (E = 2 * level).
//
// A turn: up to BUILDS builds and one swing (hit the other player or break a build), in any order, ended by
// walking one square or staying. Everything a version of the game changes is a number in S.set (versions/*.json). One turn of both players is about 0.36 s of the real game (2.8 squares a second).
#pragma once
#ifdef __CUDACC_RTC__
#define HD __device__ inline
#else
#include <cstdint>
#include <cmath>
#include <cstring>
#define HD static inline
#endif
typedef unsigned int u32; typedef unsigned long long u64; typedef unsigned short u16; typedef unsigned char u8;

// --- numbers to tune (where they come from in the game) ---
#define W 13              // SeedLayout: the arena the minimap shows
#define L 24              // SeedLayout.LINE_LENGTH
#define LEVELS 4          // PlacementRules.BUILD_LEVELS above the spawn floors
#define WIN 3             // MatchRules.CAPTURES_TO_WIN
#define FLAG_BACK 84      // MatchRules.FLAG_RETURN_TIME, 15 s, in single turns
#define HITS 5            // PlayerHealth: 100 health, 20 a hit
#define REST 2            // AttackRules.HEAVY_COOLDOWN, 0.75 s: a swing every second turn
#define PAY 18            // MatchRules.MINT_PAY_TIME, 6.67 s, in single turns
#define PAD_BAN 5         // squares around a spawn without teleporters
#define LEAP 3            // squares an impulse jump goes
// A version's settings; bot/versions.py names them in this order and holds the base game's values.
enum { V_BUILDS,          // builds a turn
  V_FLY,                  // squares a hit throws someone unhurt
  V_SOLID,                // 1: nobody walks through the other player
  V_BRICKS,               // 0 building is free, else the bricks you start with; breaking a build earns one
  V_EVERY,                // a brick every so many of your own turns (0 never)
  V_MINT,                 // bricks a held mint pays (0: no mints)
  V_WIDE,                 // 1: a break takes the builds on its four sides too
  V_LIFE,                 // rounds until a build is gone (0 never)
  V_PADS,                 // 2: teleporters, a pair a player, linked along a row or column
  V_LEAPS,                // impulse jumps a life, over gaps and a level up
  V_UP,                   // half levels upward a swing reaches
  V_SLOW,                 // 1: a turn with a build in it has no walk
  V_LUNGE,                // 1: a hit ends your turn
  V_WAIT,                 // own turns missed after a death
  V_DROP,                 // 1: a hit only makes you lose the flag and a turn, and throws one square
  V_GOAL,                 // 1: any floor of your own flag row scores, not only the spawn
  V_HOLD,                 // own turns a flag can be carried before it goes home (0: no limit)
  V_LEVELS,               // how many levels up building goes
  V_COOL,                 // turns more the bat rests after a hit, not after a break
  V_SPARE2, SETS };
#define STALE 400         // single turns without a capture: a draw
HD int flight(int fly,int hurt){ return hurt<2?fly:fly+hurt-1; }   // squares a hit throws you: 7 m/s, 1x to 2x as health goes

#define CELLS (W*L)
#define CX (W/2)
#define STAY 8
#define HIT 9
#define BREAK 10
#define FLOORS 18
#define RAMPS 34
#define GO 74             // through your teleporter
#define PAD 75            // put one where you stand
#define LEAPS 76
#define ACTS 84
#define MINTS 4
#define PLANES 22
#define FACTS 48             // numbers that hold for the whole board
#define SEEN (PLANES*CELLS+FACTS)

struct Rng { u32 s; };
HD u32 mix(u32 h){ h^=h>>16; h*=0x85ebca6bu; h^=h>>13; h*=0xc2b2ae35u; h^=h>>16; return h; }
HD u32 rnd(Rng& r){ r.s+=0x9E3779B9u; return mix(r.s); }
HD float rf(Rng& r){ return (rnd(r)>>8)*(1.0f/16777216.0f); }

// flag st: 0 home (on its whole row), 1 carried by the other player, 2 dropped
struct S { u8 c[CELLS]; u8 x[2],z[2],face[2],hurt[2],stun[2],rest[2],safe[2]; u8 fs[2],fx[2],fz[2],ft[2]; u8 score[2]; u8 turn,builds,done,win; u16 t,since; u8 falls[2],hits[2];
  u8 set[SETS],bricks[2],leaps[2],wait[2],built,mint[MINTS],px[2][2],pz[2][2]; u16 seed; u8 own[CELLS],born[CELLS]; };

// Pieces: 0 none, 1 + level a floor, 6 + 4 * (level - 1) + direction a ramp whose high end is at `level`.
#define FL(y) (1+(y))
#define RA(y,d) (6+4*((y)-1)+(d))
HD bool isFloor(int c){ return c>0&&c<6; }
HD int lev(int c){ return c<6?c-1:(c-6)/4+1; }
HD int rdir(int c){ return (c-6)&3; }
HD int mid(int c){ return c<6?2*(c-1):2*lev(c)-1; }     // where a body stands on it

// Directions: 0 +x, 1 -x, 2 +z, 3 -z, 4 ++, 5 +-, 6 -+, 7 --
HD int DX(int d){ return d==0||d==4||d==5?1:d==1||d==6||d==7?-1:0; }
HD int DZ(int d){ return d==2||d==4||d==6?1:d==3||d==5||d==7?-1:0; }
HD int opp(int d){ return d<4?d^1:11-d; }
HD int dirOf(int dx,int dz){ for(int d=0;d<8;d++) if(DX(d)==dx&&DZ(d)==dz) return d; return -1; }
HD int view(int d,int p){ return p?opp(d):d; }          // player 1 sees the board turned half a circle
HD int iabs(int a){ return a<0?-a:a; }
HD bool in(int x,int z){ return x>=0&&x<W&&z>=0&&z<L; }
HD int homeZ(int p){ return p?L-1:0; }
HD int at(const S& s,int x,int z){ return in(x,z)?s.c[z*W+x]:0; }
HD int mintX(int i){ return i==0?CX-5:i==1?CX+5:i==2?CX+6:CX-6; }   // SeedLayout.mint_cells
HD int mintZ(int i){ return i==0?5:i==1?L-6:i==2?9:L-10; }
HD bool isMint(const S& s,int x,int z){ if(s.set[V_MINT]) for(int i=0;i<MINTS;i++) if(mintX(i)==x&&mintZ(i)==z) return true; return false; }
HD bool isFlagCell(int x,int z){ return (z==0||z==L-1)&&iabs(x-CX)<=4&&((x-CX)&1)==0; }
HD int height(const S& s,int p){ return mid(s.c[s.z[p]*W+s.x[p]]); }

// Height of piece c at its edge (or corner) toward d.
HD int edge(int c,int d){
  if(c<6) return 2*(c-1);
  int r=rdir(c),a=DX(r)*DX(d)+DZ(r)*DZ(d); return 2*lev(c)-1+a; }
// A jump climbs half a level (0.53 m), a whole one is a wall. Dropping down is fine, the void is not.
HD bool canWalk(const S& s,int p,int d){
  int x=s.x[p],z=s.z[p],to=at(s,x+DX(d),z+DZ(d)); if(!to) return false;
  if(s.set[V_SOLID]&&s.x[1-p]==x+DX(d)&&s.z[1-p]==z+DZ(d)) return false;
  int E=edge(s.c[z*W+x],d)+1; if(edge(to,opp(d))>E) return false;
  if(d>3){ int a=at(s,x+DX(d),z),b=at(s,x,z+DZ(d));      // squeezing past a corner
    if(a&&edge(a,dirOf(-DX(d),DZ(d)))>E) return false;
    if(b&&edge(b,dirOf(DX(d),-DZ(d)))>E) return false; }
  return true; }

// PlacementRules.candidates: what a new piece may be attached to.
HD bool connects(const S& s,int x,int z,int c){
  int y=lev(c);
  if(isFloor(c)){ for(int a=0;a<4;a++){ int n=at(s,x+DX(a),z+DZ(a)); if(!n) continue;
      if(isFloor(n)){ if(lev(n)==y) return true; }
      else if(rdir(n)==opp(a)?lev(n)==y:rdir(n)==a&&lev(n)==y+1) return true; }
    return false; }
  int f=rdir(c),b=at(s,x-DX(f),z-DZ(f)),n=at(s,x+DX(f),z+DZ(f));
  if(b&&lev(b)==y-1&&(isFloor(b)||rdir(b)==f)) return true;
  return n&&!isFloor(n)&&rdir(n)==f&&lev(n)==y+1; }
// The eight squares around you; a ramp never rises from behind you (PlacementRules.ramp_behind).
struct Slot { u8 n,f; };
HD Slot rampSlot(int i){ int k=0; for(int n=0;n<8;n++) for(int f=0;f<4;f++) if(DX(n)*DX(f)+DZ(n)*DZ(f)>=0){ if(k==i){ Slot s={(u8)n,(u8)f}; return s; } k++; } Slot s={0,0}; return s; }
// The piece action `a` (in the board's own directions) would build and where; 0 if none.
HD int pieceOf(const S& s,int p,int a,int& x,int& z){
  int E=height(s,p),n,c=0;
  if(a<RAMPS){ n=(a-FLOORS)&7; int T=(E&1?E-1:E)+((a-FLOORS)>>3)*2; if(T<=2*s.set[V_LEVELS]) c=FL(T/2); }
  else { Slot q=rampSlot((a-RAMPS)%20); n=q.n; int M=(E&1?E:E-1)+(a-RAMPS)/20*2; if(M>0&&M<2*s.set[V_LEVELS]) c=RA((M+1)/2,q.f); }
  x=s.x[p]+DX(n); z=s.z[p]+DZ(n); return c; }

// Player 1's actions are in its own view; this turns them into the board's directions (and back).
HD int turned(int a,int p){
  if(!p||a==STAY||a==HIT||a==GO||a==PAD) return a;
  if(a>=LEAPS) return LEAPS+opp(a-LEAPS);
  if(a<8) return opp(a);
  if(a<FLOORS) return BREAK+opp(a-BREAK);
  if(a<RAMPS) return FLOORS+((a-FLOORS)&8)+opp((a-FLOORS)&7);
  Slot q=rampSlot((a-RAMPS)%20); int n=opp(q.n),f=opp(q.f);
  for(int i=0;i<20;i++){ Slot r=rampSlot(i); if(r.n==n&&r.f==f) return RAMPS+(a-RAMPS)/20*20+i; }
  return a; }

HD bool inReach(const S& s){   // for the player whose turn it is
  int up=height(s,1-s.turn)-height(s,s.turn);
  return iabs((int)s.x[0]-s.x[1])<=1&&iabs((int)s.z[0]-s.z[1])<=1&&up<=s.set[V_UP]&&up>=-2; }
HD bool fixed(const S& s,int x,int z){ return isFlagCell(x,z)||isMint(s,x,z); }
HD bool nearSpawn(int x,int z){ return iabs(x-CX)<=PAD_BAN&&(z<=PAD_BAN||z>=L-1-PAD_BAN); }
HD int padHere(const S& s,int p){ for(int i=0;i<2;i++) if(s.px[p][i]==s.x[p]&&s.pz[p][i]==s.z[p]) return i; return -1; }
// Where an impulse jump toward d lands: over gaps and up to a level, always on a piece.
HD bool leapTo(const S& s,int p,int d,int& X,int& Z){
  int x=s.x[p],z=s.z[p],H=height(s,p); X=x; Z=z;
  for(int k=0;k<LEAP;k++){ x+=DX(d); z+=DZ(d); int c=at(s,x,z); if(!in(x,z)) break; if(c&&edge(c,opp(d))>H+2) break; X=x; Z=z; }
  return (iabs(X-s.x[p])>1||iabs(Z-s.z[p])>1)&&at(s,X,Z); }

// a: an action in the board's own directions, for the player whose turn it is.
HD bool legal(const S& s,int a){
  int p=s.turn,q=1-p; if(s.done) return false;
  if(a==STAY) return true; if(s.wait[p]) return false;
  if(a<8) return !(s.set[V_SLOW]&&s.built)&&canWalk(s,p,a);
  if(s.stun[p]) return false;
  if(a==HIT) return !s.rest[p]&&!s.safe[q]&&!s.wait[q]&&inReach(s);
  if(a<FLOORS){ int d=a-BREAK,x=s.x[p]+DX(d),z=s.z[p]+DZ(d),c=at(s,x,z);
    return c&&!s.rest[p]&&!fixed(s,x,z)&&!(s.x[q]==x&&s.z[q]==z)&&iabs(mid(c)-height(s,p))<=3; }
  if(a==GO){ if(!s.set[V_PADS]) return false; int i=padHere(s,p); return i>=0&&s.px[p][1-i]<W&&(s.px[p][1-i]==s.x[p]||s.pz[p][1-i]==s.z[p]); }
  if(a>=LEAPS){ int X,Z; return s.leaps[p]&&leapTo(s,p,a-LEAPS,X,Z); }
  if(!s.builds) return false;
  if(a==PAD) return s.set[V_PADS]&&isFloor(at(s,s.x[p],s.z[p]))&&!nearSpawn(s.x[p],s.z[p])&&!isMint(s,s.x[p],s.z[p])&&padHere(s,p)<0;
  if(s.set[V_BRICKS]&&!s.bricks[p]) return false;
  int x,z,c=pieceOf(s,p,a,x,z); return c&&in(x,z)&&!s.c[z*W+x]&&connects(s,x,z,c); }

HD void flagHome(S& s,int f){ s.fs[f]=0; s.fx[f]=CX; s.fz[f]=homeZ(f); s.ft[f]=0; }
HD void spawn(S& s,int p){ s.x[p]=CX; s.z[p]=homeZ(p); s.face[p]=p?3:2; s.hurt[p]=s.stun[p]=s.rest[p]=0; s.safe[p]=p==s.turn?2:1; s.leaps[p]=s.set[V_LEAPS]; s.wait[p]=0; }
// A build goes: a flag lying there goes home, a teleporter back to its owner's hand.
HD void gone(S& s,int x,int z){ s.c[z*W+x]=0; s.own[z*W+x]=0;
  for(int f=0;f<2;f++){ if(s.fs[f]==2&&s.fx[f]==x&&s.fz[f]==z) flagHome(s,f);
    for(int i=0;i<2;i++) if(s.px[f][i]==x&&s.pz[f][i]==z) s.px[f][i]=255; } }
HD bool stoodOn(const S& s,int x,int z){ return (s.x[0]==x&&s.z[0]==z)||(s.x[1]==x&&s.z[1]==z); }
// MintNetwork: a mint is held while its team's own builds join it to one of its flag floors; who had it first keeps it.
HD void pay(S& s){
  u16 todo[CELLS]; u8 held[MINTS]; for(int i=0;i<MINTS;i++) held[i]=0;
  for(int p=0;p<2;p++){ u8 seen[CELLS]; for(int i=0;i<CELLS;i++) seen[i]=0; int n=0;
    for(int x=CX-4;x<=CX+4;x+=2){ int k=homeZ(p)*W+x; seen[k]=1; todo[n++]=(u16)k; }
    for(int i=0;i<n;i++){ int x=todo[i]%W,z=todo[i]/W; for(int d=0;d<4;d++){ int X=x+DX(d),Z=z+DZ(d); if(!in(X,Z)) continue; int k=Z*W+X;
        if(seen[k]||!s.c[k]||edge(s.c[todo[i]],d)!=edge(s.c[k],opp(d))) continue;
        bool m=isMint(s,X,Z); if(!m&&s.own[k]!=p+1) continue; seen[k]=1;
        if(m){ for(int q=0;q<MINTS;q++) if(mintX(q)==X&&mintZ(q)==Z) held[q]|=1<<p; } else todo[n++]=(u16)k; } } }
  for(int q=0;q<MINTS;q++){ int was=s.mint[q]; s.mint[q]=(u8)(held[q]==3?(was?was:0):held[q]);
    if(s.mint[q]==1||s.mint[q]==2){ int p=s.mint[q]-1,b=s.bricks[p]+s.set[V_MINT]; s.bricks[p]=(u8)(b>250?250:b); } } }
HD void die(S& s,int p,bool overVoid){
  int f=1-p; if(s.fs[f]==1){ if(overVoid) flagHome(s,f); else { s.fs[f]=2; s.fx[f]=s.x[p]; s.fz[f]=s.z[p]; s.ft[f]=FLAG_BACK; } }
  s.falls[p]+=s.falls[p]<255; spawn(s,p); s.wait[p]=s.set[V_WAIT]; }
HD void init(S& s,u32 seed){   // s.set stays
  for(int i=0;i<CELLS;i++) s.c[i]=s.own[i]=s.born[i]=0;
  for(int z=0;z<L;z+=L-1) for(int x=CX-4;x<=CX+4;x+=2) s.c[z*W+x]=FL(0);
  s.score[0]=s.score[1]=0; s.turn=0; s.builds=s.set[V_BUILDS]; s.built=0; s.seed=(u16)seed;
  if(s.set[V_MINT]) for(int i=0;i<MINTS;i++) s.c[mintZ(i)*W+mintX(i)]=FL(0);
  for(int i=0;i<MINTS;i++) s.mint[i]=0; s.done=0; s.win=2; s.t=s.since=0; s.hits[0]=s.hits[1]=0;
  for(int p=0;p<2;p++){ spawn(s,p); s.safe[p]=0; flagHome(s,p); s.falls[p]=0; s.bricks[p]=s.set[V_BRICKS]; for(int i=0;i<2;i++) s.px[p][i]=s.pz[p][i]=255; } }

// The hit throws q along d, over gaps and up ramps, until a wall stops it; then it lands or falls.
HD void thrown(S& s,int q,int d){
  int n=s.set[V_DROP]?1:flight(s.set[V_FLY],s.hurt[q]),x=s.x[q],z=s.z[q],H=height(s,q); s.hits[1-q]+=s.hits[1-q]<255;
  if(s.set[V_DROP]&&s.fs[1-q]==1) flagHome(s,1-q);
  if(++s.hurt[q]>=HITS){ die(s,q,false); return; }
  for(int k=0;k<n;k++){ int X=x+DX(d),Z=z+DZ(d),c=at(s,X,Z);
    if(c){ if(edge(c,opp(d))>H+1) break; int e=edge(c,d); if(e>H) H=e; }
    x=X; z=Z; }
  if(!at(s,x,z)){ die(s,q,true); return; }
  s.x[q]=(u8)x; s.z[q]=(u8)z; }

// Flags are touched by whoever stands there. Returns 1 + the player who scored, or 0.
HD int touch(S& s){
  for(int p=0;p<2;p++){ int q=1-p,x=s.x[p],z=s.z[p];
    if(s.fs[p]==2&&s.fx[p]==x&&s.fz[p]==z) flagHome(s,p);
    if(s.fs[q]==0?(z==homeZ(q)&&isFlagCell(x,z)):(s.fs[q]==2&&s.fx[q]==x&&s.fz[q]==z)){ s.fs[q]=1; s.ft[q]=s.set[V_HOLD]; } }
  for(int i=0;i<2;i++){ int p=i?1-s.turn:s.turn; if(s.fs[1-p]==1&&s.z[p]==homeZ(p)&&(s.set[V_GOAL]?isFlagCell(s.x[p],s.z[p]):s.x[p]==CX)) return 1+p; }
  return 0; }

// Plays one action of the player to move. toss: 1 the swing lands, 0 the other one's does.
// Returns 1 + the player who captured, else 0.
HD int play(S& s,int a,int toss){
  int p=s.turn,q=1-p; bool over=false;
  s.built=a>=FLOORS&&a<GO?1:s.built;
  if(a<8){ s.x[p]+=DX(a); s.z[p]+=DZ(a); s.face[p]=(u8)a; over=true; }
  else if(a==STAY) over=true;
  else if(a==HIT){
    int l=toss?q:p,w=1-l,d=dirOf((s.x[l]>s.x[w])-(s.x[l]<s.x[w]),(s.z[l]>s.z[w])-(s.z[l]<s.z[w]));
    if(d<0) d=l?2:3;                                       // on the same square: back toward the loser's own end
    s.rest[p]=(u8)(REST+s.set[V_COOL]); s.rest[q]=1; s.safe[p]=0; s.face[w]=(u8)d; s.face[l]=(u8)opp(d);
    u8 was=s.falls[l]; thrown(s,l,d);
    if(l==p||s.set[V_LUNGE]) over=true; if(l!=p&&s.falls[l]==was) s.stun[l]=1;
  }
  else if(a<FLOORS){ int d=a-BREAK,x=s.x[p]+DX(d),z=s.z[p]+DZ(d); gone(s,x,z); s.rest[p]=REST; s.face[p]=(u8)d; if(s.set[V_BRICKS]&&s.bricks[p]<250) s.bricks[p]++;
    if(s.set[V_WIDE]) for(int k=0;k<4;k++){ int X=x+DX(k),Z=z+DZ(k); if(at(s,X,Z)&&!fixed(s,X,Z)&&!stoodOn(s,X,Z)) gone(s,X,Z); } }
  else if(a==GO){ int i=1-padHere(s,p); s.x[p]=s.px[p][i]; s.z[p]=s.pz[p][i]; over=true; }
  else if(a==PAD){ if(s.px[p][1]!=255){ s.px[p][0]=s.px[p][1]; s.pz[p][0]=s.pz[p][1]; } s.px[p][1]=s.x[p]; s.pz[p][1]=s.z[p]; s.builds--; }   // the older one moves
  else if(a>=LEAPS){ int X,Z; leapTo(s,p,a-LEAPS,X,Z); s.x[p]=(u8)X; s.z[p]=(u8)Z; s.face[p]=(u8)(a-LEAPS); s.leaps[p]--; over=true; }
  else { int x,z,c=pieceOf(s,p,a,x,z),k=z*W+x; s.c[k]=(u8)c; s.own[k]=(u8)(p+1); s.born[k]=(u8)(s.t/2); s.builds--; if(s.set[V_BRICKS]) s.bricks[p]--; }
  int cap=touch(s);
  if(cap){ s.score[cap-1]++; s.turn=(u8)(2-cap);           // the one scored on goes first
    for(int i=0;i<2;i++){ spawn(s,i); s.safe[i]=0; flagHome(s,i); }
    s.builds=s.set[V_BUILDS]; s.built=0; s.t++; s.since=0; if(s.score[cap-1]>=WIN){ s.done=1; s.win=(u8)(cap-1); } return cap; }
  if(over){
    s.stun[p]=0; if(s.rest[p]) s.rest[p]--; if(s.safe[p]) s.safe[p]--; if(s.wait[p]&&a==STAY) s.wait[p]--;
    for(int f=0;f<2;f++) if(s.fs[f]==2&&--s.ft[f]==0) flagHome(s,f);
    if(s.fs[q]==1&&s.set[V_HOLD]&&--s.ft[q]==0) flagHome(s,q);
    s.turn=(u8)q; s.builds=s.set[V_BUILDS]; s.built=0; s.t++;
    if(s.set[V_EVERY]&&(s.t>>1)%s.set[V_EVERY]==0&&s.bricks[q]<250) s.bricks[q]++;
    if(s.set[V_MINT]&&s.t%PAY==0) pay(s);
    if(s.set[V_LIFE]) for(int i=0;i<CELLS;i++) if(s.own[i]&&((s.t/2-s.born[i])&255)>=s.set[V_LIFE]){ if(stoodOn(s,i%W,i/W)) s.born[i]++; else gone(s,i%W,i/W); } if(++s.since>=STALE) s.done=2; }
  return 0; }

// What the bot's net sees, 0..250 a number, from the view of player p (its own spawn at z = 0).
HD void encode(const S& s,u8* o){
  int p=s.turn,q=1-p;
  #define PUT(k,x,z,v) o[((k)*L+(p?L-1-(z):(z)))*W+(p?W-1-(x):(x))]=(u8)(v)
  for(int z=0;z<L;z++) for(int x=0;x<W;x++){ int c=s.c[z*W+x];
    PUT(0,x,z,c?250:0); PUT(1,x,z,c?mid(c)*31:0);
    for(int d=0;d<4;d++) PUT(2+d,x,z,c>5&&view(rdir(c),p)==d?250:0);
    PUT(6,x,z,c&&mid(c)==height(s,p)?250:0); PUT(7,x,z,0); PUT(8,x,z,0); PUT(9,x,z,0); PUT(10,x,z,0); PUT(11,x,z,0);
    PUT(12,x,z,(p?L-1-z:z)*10); PUT(13,x,z,iabs(x-CX)*40);
    int w=s.own[z*W+x]; PUT(14,x,z,w==p+1?250:0); PUT(15,x,z,w==q+1?250:0); int old=w&&s.set[V_LIFE]?(s.t/2-s.born[z*W+x])&255:0; PUT(16,x,z,old*250/(s.set[V_LIFE]?s.set[V_LIFE]+1:1)>250?250:old*250/(s.set[V_LIFE]?s.set[V_LIFE]+1:1));
    for(int k=17;k<22;k++) PUT(k,x,z,0); }
  if(s.set[V_MINT]) for(int i=0;i<MINTS;i++){ PUT(17,mintX(i),mintZ(i),250); if(s.mint[i]) PUT(s.mint[i]==p+1?18:19,mintX(i),mintZ(i),250); }
  if(s.set[V_PADS]) for(int f=0;f<2;f++) for(int i=0;i<2;i++) if(s.px[f][i]<W) PUT(f==p?20:21,s.px[f][i],s.pz[f][i],250);
  PUT(7,s.x[p],s.z[p],250); PUT(8,s.x[q],s.z[q],250); for(int x=CX-4;x<=CX+4;x+=2) if(x==CX||s.set[V_GOAL]) PUT(11,x,homeZ(p),250);
  for(int f=0;f<2;f++){ int k=f==p?9:10;
    if(s.fs[f]==0) for(int x=CX-4;x<=CX+4;x+=2) PUT(k,x,homeZ(f),250);
    else if(s.fs[f]==1) PUT(k,s.x[1-f],s.z[1-f],250); else PUT(k,s.fx[f],s.fz[f],250); }
  int v[FACTS]={s.hurt[p]*50,s.hurt[q]*50,s.rest[p]*250/(REST+s.set[V_COOL]),s.rest[q]*250/(REST+s.set[V_COOL]),s.stun[p]*250,s.stun[q]*250,s.safe[p]*125,s.safe[q]*125,s.builds*125,
    s.fs[q]==1?250:0,s.fs[p]==1?250:0,s.fs[q]==2?250:0,s.fs[p]==2?250:0,s.ft[p]*2,s.ft[q]*2,s.since*5/8,height(s,p)*31,height(s,q)*31,
    s.bricks[p]>25?250:s.bricks[p]*10,s.bricks[q]>25?250:s.bricks[q]*10,s.bricks[p],s.bricks[q],s.leaps[p]*80,s.leaps[q]*80,s.wait[p]*25,s.wait[q]*25,s.t%PAY*14,s.built*250};
  const u8 by[SETS]={80,50,250,5,40,40,250,3,120,80,100,250,250,25,250,250,4,60,60,1}; for(int i=0;i<SETS;i++){ int k=s.set[i]*by[i]; v[28+i]=k>250?250:k; }
  for(int k=0;k<FACTS;k++) o[PLANES*CELLS+k]=(u8)v[k];
  #undef PUT
}

// --- a plain player, to start the learning from: every life it takes another lane and height ---
HD int script(const S& s,Rng& r){
  int p=s.turn,q=1-p,x=s.x[p],z=s.z[p];
  if(legal(s,HIT)&&rf(r)<.5f) return HIT;
  u32 h=mix(s.seed*31u+p*7u+s.falls[p]*131u+(s.score[0]+s.score[1])*1009u); int lane=h%W,want=(h>>8)%5-1; bool loose=(h>>16)&1;
  int gx=CX,gz=homeZ(p); bool mine=s.fs[q]==1,lost=s.fs[p]==1;
  if(lost&&(!mine||rf(r)<.3f)){ gx=s.x[q]; gz=s.z[q]; }
  else { if(!mine){ if(s.fs[q]==2){ gx=s.fx[q]; gz=s.fz[q]; } else { gz=homeZ(q); gx=x<2?2:x>10?10:x&~1; } }
    if(iabs(z-gz)>iabs(lane-gx)+1) gx=lane; }
  if(rf(r)<(loose?.12f:.03f)){ int n=rnd(r)%ACTS; for(int i=0;i<ACTS;i++) if(legal(s,(n+i)%ACTS)) return (n+i)%ACTS; }
  if(s.set[V_PADS]&&rf(r)<.15f&&legal(s,GO)) return GO;
  int f=gz>z?2:3;
  if(iabs(gz-z)>6&&height(s,p)<2*want) for(int i=0;i<20;i++){ Slot k=rampSlot(i); if(k.n==f&&k.f==f&&legal(s,RAMPS+20+i)) return RAMPS+20+i; }
  int best=STAY; float bv=1e9f;
  for(int d=0;d<8;d++){ int X=x+DX(d),Z=z+DZ(d); if(!in(X,Z)) continue;
    int dx=iabs(X-gx),dz=iabs(Z-gz); float v=(dx>dz?dx:dz)+.3f*(dx<dz?dx:dz)+rf(r)*.25f; int a=-1;
    if(canWalk(s,p,d)) a=legal(s,d)?d:STAY;
    else if(!s.c[Z*W+X]){ if(legal(s,FLOORS+d)) a=FLOORS+d; }
    else if(legal(s,BREAK+d)){ a=BREAK+d; v+=.6f; }
    if(a>=0&&v<bv){ bv=v; best=a; } }
  return best; }
