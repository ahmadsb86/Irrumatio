// Rule checks on the CPU, same source as the GPU. g++ -O2 -I core -I mech tools/test_rules.cpp
#include "../core/search.h"
#include <cstdio>
#ifndef SEED
#define SEED 12345
#endif
int bad=0;
#define T(x) do{ if(!(x)){ bad++; printf("FAIL line %d: %s\n",__LINE__,#x);} }while(0)
S fresh(){ S s; memset(&s,0,sizeof s); init(s); return s; }
int main(){ Rng r{SEED};
  for(int d=4;d<8;d++) T(DX(d)==-DX(11-d)&&DZ(d)==-DZ(11-d));
  { S s=fresh(); turn(s,mk(1,2,0,0),0,.5f,r); T(s.p[0].z==1&&get(s,5,1,0)==FLOOR); }              // walk lays its floor
  { S s=fresh(); turn(s,mk(1,4,0,0),0,.5f,r); T(s.p[0].z==0&&!get(s,6,1,0)); }                                       // no diagonal connection
  { S s=fresh(); Act a=addB(mk(1,4,0,0),0,1,FLOOR); turn(s,a,0,.5f,r); T(s.p[0].z==1&&s.p[0].x==6); }                // unless joined through a neighbour
  { S s=fresh(); turn(s,mk(1,2,2,0),0,.5f,r); T(get(s,5,1,1)==RAMP+2&&s.p[0].y==1&&s.p[0].z==1);                      // ramp up
    turn(s,mk(1,2,0,0),0,.5f,r); T(get(s,5,2,1)==FLOOR&&s.p[0].y==1); 
    T(step(s,5,1,1,3)==0); T(step(s,5,1,1,2)==1);
    S q=s; q.p[0].z=2; put(q,5,2,0,FLOOR,0); T(step(q,5,2,0,3)==-2);                                                 // the back of a ramp blocks
    put(q,4,1,0,FLOOR,0); T(step(q,4,1,0,0)==-2);                                                                     // and so does its side
    put(q,5,3,0,FLOOR,0); T(step(q,5,3,0,3)==0); }                                                                    // walking under a floor is fine
  { S s=fresh(); s.p[0].z=1; put(s,5,1,0,FLOOR,0); s.p[1].z=2; put(s,5,2,0,FLOOR,0); 
    turn(s,mk(2,2,1,0),0,.5f,r); T(s.p[1].out>0&&!get(s,5,2,0)); }                                                    // breaking the floor under someone
  { int w=0; for(int i=0;i<4000;i++){ S s=fresh(); s.p[1].z=1; put(s,5,1,0,FLOOR,0); int e=turn(s,mk(0,0,0,1),0,.5f,r); T(e&1); w+=e>>1&1; } T(w>1850&&w<2150); }
  { S s=fresh(); s.p[0].z=1; put(s,5,1,0,FLOOR,0); s.f[1].st=1; int e=turn(s,mk(1,3,0,0),0,.5f,r); T(e&4); T(s.score[0]==1&&s.f[1].st==0); }
  { S s=fresh(); s.f[1].st=1; s.p[0].z=5; put(s,5,5,0,FLOOR,0); s.p[1].z=6; put(s,5,6,0,FLOOR,0); turn(s,0,mk(0,0,0,1),0.f,r); T(s.f[1].st==2&&s.f[1].z==5&&s.p[0].out==RESPAWN-1);
    turn(s,0,mk(1,3,0,0),0.f,r); T(s.f[1].st==0); }                                                                    // own touch sends it home
  // fuzz: random play keeps every invariant, and the two seats are fair
  long wins[3]={0,0,0}; long turns=0;
  for(int g=0;g<3000;g++){ S s=fresh(); Field F; while(!s.done&&s.t<600){ if(s.t%4==0) makeField(s,F); turn(s,sample(s,F,0,0,r),sample(s,F,1,0,r),.5f,r); turns++;
      for(int p=0;p<2;p++) if(!s.p[p].out){ T(get(s,s.p[p].x,s.p[p].z,s.p[p].y)!=0); T(in(s.p[p].x,s.p[p].z)); }
      T(get(s,CX,0,0)==FLOOR&&get(s,CX,L-1,0)==FLOOR); for(int f=0;f<2;f++) if(s.f[f].st==1) T(!s.p[1-f].out);
      
#ifdef CAP
      for(int p=0;p<2;p++){ int n=0; for(int z=0;z<L;z++) for(int x=0;x<W;x++) for(int y=0;y<H;y++) if(get(s,x,z,y)&&!isHome(x,z,y)&&owner(s,x,z,y)==p) n++; T(n==s.cnt[p]); T(n<=CAP); }
#endif
#ifdef LIFE
      T(s.qn[0]<=QN);
#endif
      if(bad>20) return 1; }
    wins[s.score[0]==s.score[1]?2:s.score[0]>s.score[1]?0:1]++; }
  printf("random play: seat 0 %ld, seat 1 %ld, level %ld, %ld turns, %d failures\n",wins[0],wins[1],wins[2],turns,bad); return bad!=0; }
