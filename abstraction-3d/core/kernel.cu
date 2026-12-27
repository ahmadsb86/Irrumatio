#include "search.h"
struct Rec { u16 duels,points,repeats,idle,first,capped; u32 choices,decisions; u32 hist[16]; u8 leadA; };
struct Side { int sims,horizon,ban; float c; };
__device__ u32 posHash(const S& s){ u32 h=17; for(int i=0;i<CELLS;i++) h=mix(h^(s.c[i]+i*0x9E3779B1u)); const u8* b=(const u8*)&s.p[0]; for(int i=0;i<(int)(sizeof(Pl)*2+2);i++) h=mix(h*31+b[i]); return h; }
extern "C" __global__ void kinit(S* st,Rec* rc,u32* rng,int n,u32 seed){
  int i=blockIdx.x*blockDim.x+threadIdx.x; if(i>=n) return; init(st[i]); Rec z; memset(&z,0,sizeof z); z.first=2; rc[i]=z;
  for(int p=0;p<3;p++) rng[3*i+p]=mix(seed*7919u+i*3+p)|1u; }
struct Prog { u8 side; Act a0; int k; int used; };   // where a game's thinking stands between launches
__device__ Act best(const Node& nd,int p,Rec& R){
  int b=0; for(int i=1;i<nd.k[p];i++) if(nd.arm[p][i].n>nd.arm[p][b].n) b=i;
  float bv=nd.arm[p][b].w/imax(1,nd.arm[p][b].n); u32 seen=0; int c=0;   // clearly different moves (kind + direction) about as good
  for(int i=0;i<nd.k[p];i++){ const Arm& m=nd.arm[p][i]; if(m.n*12<nd.n||m.w/m.n<bv-0.03f) continue; u32 bit=1u<<((aKind(m.a)*9+aDir(m.a))&31); if(!(seen&bit)){seen|=bit;c++;} }
  R.choices+=c; R.decisions++; return nd.arm[p][b].a; }
__device__ void record(Rec& R,const S& s,int ev){
  R.duels+=ev&1; if(ev&12){ R.points++; if(R.first==2&&(ev&12)!=12) R.first=(ev&4)?0:1; }
  u32 h=posHash(s); bool rep=false; for(int k=0;k<16;k++) if(R.hist[k]==h) rep=true; R.repeats+=rep; R.hist[s.t&15]=h; if(s.done==2) R.capped=1; }
// Every thread plays its own match at its own pace: `budget` looks ahead per launch, taking turns whenever both bots have decided.
extern "C" __global__ void krun(S* st,Rec* rc,Prog* pg,Field* fd,Node* nodes,short* tab,u32* rng,int n,int cap,int tabn,const Side* sd,const float* toss,int budget,int maxt,Act* log,int logT,const int* live,int per){
  int j=blockIdx.x*blockDim.x+threadIdx.x; if(j>=n) return; int g=live[j]; S root=st[g]; if(root.done||root.t>=maxt) return;
  Prog q=pg[g]; Field& F=fd[g]; Rec& R=rc[g]; Node* nd=nodes+(size_t)g*cap; short* tb=tab+(size_t)g*tabn; Rng r,rt; r.s=rng[3*g]; rt.s=rng[3*g+2]; int arm=g/per;
  while(budget>0&&!root.done&&root.t<maxt){
    if(q.side==0&&q.k==0&&!q.a0){ makeField(root,F); q.a0=1; }
    int me=q.side; Side b=sd[2*arm+((me^g)&1)]; Act a=0; bool ready=true;
    if(!root.p[me].out){
      if(q.k==0){ for(int k=0;k<tabn;k++) tb[k]=0; nd[0].key=0; nd[0].n=0; nd[0].k[0]=nd[0].k[1]=0; q.used=1; }
      Cfg cf; cf.sims=b.sims; cf.horizon=b.horizon; cf.ban=b.ban; cf.c=b.c; int m=b.sims-q.k; if(m>budget) m=budget;
      for(int k=0;k<m;k++) simulate(root,F,nd,tb,tabn-1,q.used,cap,me,cf,r);
      budget-=m; q.k+=m; ready=q.k>=b.sims; if(ready) a=best(nd[0],me,R); }
    if(!ready) break; q.k=0;
    if(me==0){ q.a0=a; q.side=1; }
    else { q.side=0; budget--; float w=(g&1)?1.0f-toss[arm]:toss[arm]; if(log&&root.t<logT){ log[((size_t)g*logT+root.t)*2]=q.a0; log[((size_t)g*logT+root.t)*2+1]=a; }
      int ev=turn(root,q.a0,a,w,rt); record(R,root,ev); q.a0=0; } }
  st[g]=root; pg[g]=q; rng[3*g]=r.s; rng[3*g+2]=rt.s; }
extern "C" __global__ void ksizes(int* o){ if(blockIdx.x==0&&threadIdx.x==0){ o[0]=sizeof(S); o[1]=sizeof(Rec); o[2]=sizeof(Node); o[3]=sizeof(Prog); o[4]=sizeof(Field); } }
// Lasting impact: from state i, take away one piece near a player, for the paired test.
extern "C" __global__ void kknock(S* st,int n,u32 seed,int* ok){
  int i=blockIdx.x*blockDim.x+threadIdx.x; if(i>=n) return; S& s=st[i]; Rng r; r.s=mix(seed+i)|1; ok[i]=0; int cnt=0,bx=0,bz=0,by=0;
  for(int z=0;z<L;z++) for(int x=0;x<W;x++) for(int y=0;y<H;y++) if(get(s,x,z,y)&&!isHome(x,z,y)){
    bool under=false,near=false; for(int p=0;p<2;p++) if(!s.p[p].out){ if(s.p[p].x==x&&s.p[p].z==z&&s.p[p].y==y) under=true; if(imax(iabs(s.p[p].x-x),iabs(s.p[p].z-z))<=4) near=true; }
    if(under||!near) continue; if(rn(r,++cnt)==0){bx=x;bz=z;by=y;} }
  if(cnt){ int w=owner(s,bx,bz,by); put(s,bx,bz,by,0,0); mechGone(s,w,bx,bz,by); ok[i]=1; } }
extern "C" __global__ void kdone(const S* st,int n,u8* o,int maxt){ int i=blockIdx.x*blockDim.x+threadIdx.x; if(i<n) o[i]=st[i].done||st[i].t>=maxt; }
