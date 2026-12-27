// The bot: a tree search over whole turns. Both players choose at once, each keeping
// its own statistics (decoupled UCT); candidate turns are drawn from a rough policy and
// widened with visits. Leaves: play `horizon` turns from the root, then judge the race.
#pragma once
#include "rules.h"
#define K 24
#define R_NOWALL 1   // no builds beyond the piece stepped on
#define R_FLAT 2     // never leaves the ground: no ramps either
#define R_NOBREAK 4
#define R_NARROW 8   // only the three middle columns

HD Act sample(const S& s,int p,int ban,Rng& r){
  const Pl& q=s.p[p]; const Pl& e=s.p[1-p]; if(q.out) return 0;
  Act a=0; if(mechSample(s,p,r,a)) return a;
  bool carry=s.f[1-p].st==1; int atk=rn(r,100)<(carry?25u:60u);
  u32 u=rn(r,100);
  if(u<62){ int gx,gz,gy; mechGoal(s,p,r,gx,gz,gy); int t=get(s,q.x,q.z,q.y); u32 tried=0; int bd=8,bm=0;
    for(int k=0;k<4&&bd==8;k++){ int best=1<<20,d0=8;          // the best-looking direction first, the next if it is shut
      for(int d=0;d<8;d++){ if(tried>>d&1) continue; int x=q.x+DX(d),z=q.z+DZ(d); if(!in(x,z)||((ban&R_NARROW)&&iabs(x-CX)>1)) continue;
        int dx=iabs(x-gx),dz=iabs(z-gz); int c=16*imax(dx,dz)+2*(dx+dz)+(int)rn(r,14); if(d>3&&gy>q.y) c+=10; if(c<best){best=c;d0=d;} }
      if(d0==8) break; tried|=1u<<d0;
      int d=d0,E=exitE(t,q.y,d),x=q.x+DX(d),z=q.z+DZ(d); int y=step(s,q.x,q.z,q.y,d); if(y==-2||(y<0&&(E&1))) continue;
      if(E&1){ bd=d; bm=1; break; }
      if(gy>E/2&&d<4&&!(ban&R_FLAT)&&E/2+1<H&&!get(s,x,z,E/2+1)){ bd=d; bm=2; break; }
      bm=(y<0||(2*y<E&&E/2>=gy))?0:1; bd=d; }
    if(bd<8) a=mk(1,bd,bm,atk); else a=mk((ban&R_NOBREAK)?0:2,rn(r,4),1+rn(r,2),atk); }
  else if(u<88){ int d=rn(r,8); int m=rn(r,3); if(d>3&&m==2) m=0; if((ban&R_FLAT)&&m==2) m=0; 
    if((ban&R_NARROW)&&iabs(q.x+DX(d)-CX)>1) d=2+(d&1); a=mk(1,d,m,atk); }
  else if(u<96&&!(ban&R_NOBREAK)){ int d=rn(r,9),m=rn(r,3);
    if(!e.out&&(rnd(r)&1)) for(int k=0;k<9;k++) if(q.x+DX(k)==e.x&&q.z+DZ(k)==e.z&&iabs(e.y-q.y)<=1){ d=k; m=e.y-q.y+1; break; }
    a=mk(2,d,m,atk); }
  else a=mk(0,0,0,atk);
  if(!(ban&R_NOWALL)&&rn(r,100)<40){ int n=1+rn(r,3);
    int ex=e.x>q.x?1:e.x<q.x?-1:0, ez=e.z>q.z?1:e.z<q.z?-1:0;
    for(int i=0;i<n;i++){ int d=rn(r,9);
      if(!e.out&&(rnd(r)&1)) for(int k=0;k<8;k++) if(DX(k)==ex&&DZ(k)==ez) d=k;
      if((ban&R_NARROW)&&iabs(q.x+DX(d)-CX)>1) continue;
      int t=(ban&R_FLAT)||rn(r,3)==0?FLOOR:RAMP+(int)rn(r,4); int lv=t==FLOOR?((ban&R_FLAT)?1:(int)rn(r,3)):1+(int)(rn(r,4)!=0);
      a=addB(a,d,lv,t); } }
  return a; }

HD float judge(const S& s){ // player 0's share
  float d=(float)(mechNeed(s,1)-mechNeed(s,0)); d*=0.12f; return 0.5f+0.45f*d/(1.0f+(d<0?-d:d)); }

struct Arm { Act a; u32 n; float w; };
struct Node { u32 key; u32 n; u8 k[2]; Arm arm[2][K]; };
struct Cfg { int sims; int horizon; int ban; float c; };       // one side's bot

HD int pick(Node& nd,int p,const S& s,int ban,float c,Rng& r){
  int k=nd.k[p]; float lim=2.0f+1.0f*sqrtf((float)nd.n);
  if(k<K&&k<lim){ Act a=sample(s,p,ban,r); bool dup=false; for(int i=0;i<k;i++) if(nd.arm[p][i].a==a){dup=true;break;}
    if(!dup){ nd.arm[p][k].a=a; nd.arm[p][k].n=0; nd.arm[p][k].w=0; nd.k[p]=k+1; return k; } }
  float lg=logf((float)nd.n+1.0f); int b=0; float bv=-1e9f;
  for(int i=0;i<k;i++){ Arm& m=nd.arm[p][i]; float v=m.n?m.w/m.n+c*sqrtf(lg/m.n):1e6f; if(v>bv){bv=v;b=i;} }
  return b; }

// One look into the future from root state s (a copy is played). me's ban applies to me only.
HD void simulate(const S& root,Node* nodes,short* tab,u32 mask,int& used,int cap,int me,const Cfg& cf,Rng& r){
  S s=root; int path[64]; u8 ia[64],ib[64]; int d=0,cur=0; float v=-1; int b0=me==0?cf.ban:0,b1=me==1?cf.ban:0;
  int hor=cf.horizon; int turns=0; bool tree=true;
  while(turns<hor){
    Act x,y;
    if(tree){ Node& nd=nodes[cur]; int i=pick(nd,0,s,b0,cf.c,r),j=pick(nd,1,s,b1,cf.c,r); path[d]=cur; ia[d]=i; ib[d]=j; d++; x=nd.arm[0][i].a; y=nd.arm[1][j].a;
      int ev=turn(s,x,y,0.5f,r); turns++;
      if(ev&12){ v=(ev&12)==12?0.5f:(ev&4)?1.0f:0.0f; break; }
      if(s.done){ v=0.5f; break; }
      u32 key=mix((u32)cur*0x9E3779B1u^(i*131u+j*7919u+(ev&3)*104729u))|1u; u32 h=key&mask; int f=-1;
      while(tab[h]){ if(nodes[tab[h]].key==key){ f=tab[h]; break; } h=(h+1)&mask; }
      if(f>=0&&d<63) cur=f; else { tree=false; if(f<0&&used<cap){ Node& m=nodes[used]; m.key=key; m.n=0; m.k[0]=m.k[1]=0; tab[h]=(short)used; used++; } }
    } else { x=sample(s,0,b0,r); y=sample(s,1,b1,r); int ev=turn(s,x,y,0.5f,r); turns++;
      if(ev&12){ v=(ev&12)==12?0.5f:(ev&4)?1.0f:0.0f; break; }
      if(s.done){ v=0.5f; break; } } }
  if(v<0) v=judge(s); else v=0.5f+(v-0.5f)*(1.0f-0.004f*turns);
  for(int k=0;k<d;k++){ Node& nd=nodes[path[k]]; nd.n++; Arm& m=nd.arm[0][ia[k]]; m.n++; m.w+=v; Arm& q=nd.arm[1][ib[k]]; q.n++; q.w+=1.0f-v; } }
