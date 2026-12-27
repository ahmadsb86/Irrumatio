// The same rules and bot for the web page, compiled for the processor (tools/serve.py builds it).
#include "search.h"
#include <vector>
#define X extern "C" __declspec(dllexport)
X int api_size(){ return sizeof(S); }
X void api_init(S* s){ memset(s,0,sizeof(S)); init(*s); }
X int api_turn(S* s,Act a,Act b,float toss,u32* seed){ Rng r{*seed|1}; int e=turn(*s,a,b,toss,r); *seed=r.s; return e; }
X void api_preview(S* s,int p,Act a){ Pend o[4]; plan(*s,*s,p,a,o); }
X int api_step(const S* s,int p,int d){ return step(*s,s->p[p].x,s->p[p].z,s->p[p].y,d); }
X int api_can(const S* s,int x,int z,int y,int t){ return canBuild(*s,x,z,y,t,0); }
X Act api_bot(const S* s,int me,int sims,int hor,u32 seed){
  if(s->p[me].out) return 0;
  static thread_local std::vector<Node> n; static thread_local std::vector<short> t; int tn=1; while(tn<sims*2+4) tn*=2; n.resize(sims+2); t.assign(tn,0);
  Rng r{mix(seed)|1}; n[0].key=0; n[0].n=0; n[0].k[0]=n[0].k[1]=0; int used=1; Field F; makeField(*s,F); Cfg c{sims,hor,0,0.25f}; for(int i=0;i<sims;i++) simulate(*s,F,n.data(),t.data(),tn-1,used,sims+2,me,c,r);
  int b=0; for(int i=1;i<n[0].k[me];i++) if(n[0].arm[me][i].n>n[0].arm[me][b].n) b=i; return n[0].arm[me][b].a; }
