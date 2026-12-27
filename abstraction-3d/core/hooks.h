// What a variant's settings change. The base game: capture the flag, a duel is a toss.
HD void mechInit(S& s){
#ifdef CAP
  s.cnt[0]=s.cnt[1]=0;
#endif
#ifdef QN
  s.qn[0]=s.qn[1]=0;
#endif
#ifdef SCAR
  s.sn=0; for(int i=0;i<16;i++) s.sc[i].cell=s.sc[i].till=0;
#endif
#ifdef CHARGE
  s.ch[0]=s.ch[1]=STORE;
#endif
}
HD void mechBeforeMove(S& s,Act* a,Rng& r){}
// A piece of `who` left the map (broken, expired or fallen).
HD void mechGone(S& s,int who,int x,int z,int y){
#ifdef CAP
  s.cnt[who]--;
#endif
#ifdef QN
  int c=(z*W+x)*H+y,n=s.qn[who],i=0; while(i<n&&s.q[who][i].cell!=c) i++; if(i<n){ for(;i+1<n;i++) s.q[who][i]=s.q[who][i+1]; s.qn[who]=n-1; }
#endif
}
#ifdef QN
HD void dropOldest(S& s,int p){ int c=s.q[p][0].cell; int y=c%H,x=(c/H)%W,z=c/H/W; put(s,x,z,y,0,0); mechGone(s,p,x,z,y); }
#endif
// A piece is broken on purpose.
HD void breakOne(S& s,int x,int z,int y){
  int w=owner(s,x,z,y); put(s,x,z,y,0,0); mechGone(s,w,x,z,y);
#ifdef SCAR
  Sc& e=s.sc[s.sn]; e.cell=(u16)((z*W+x)*H+y); e.till=s.t+1+SCAR; s.sn=(s.sn+1)&15;
#endif
}
HD void breakPiece(S& s,int x,int z,int y){
  breakOne(s,x,z,y);
#ifdef WIDEBREAK   // the pieces beside it on the same level go too
  for(int a=0;a<4;a++){ int nx=x+DX(a),nz=z+DZ(a); if(in(nx,nz)&&!isHome(nx,nz,y)&&get(s,nx,nz,y)) breakOne(s,nx,nz,y); }
#endif
}
HD void mechBuilt(S& s,int p,int x,int z,int y){
#ifdef CHARGE
  if(s.ch[p]) s.ch[p]--;
#endif
#ifdef CAP
  s.cnt[p]++;
#endif
#ifdef QN
  if(s.qn[p]==QN) dropOldest(s,p);
  Qe& e=s.q[p][s.qn[p]++]; e.cell=(u16)((z*W+x)*H+y); e.t=s.t;
#ifdef OLDEST
  if(s.cnt[p]>CAP) dropOldest(s,p);
#endif
#endif
}
#ifdef SUPPORT
// Keep only what is joined, piece to piece, to a home floor.
HD void collapse(S& s){
  u8 ok[CELLS]; for(int i=0;i<CELLS;i++) ok[i]=0; ok[CX]=1; ok[(L-1)*W+CX]=1; bool ch=true; int pass=0;
  while(ch){ ch=false; for(int j=0;j<CELLS;j++){ int i=pass&1?CELLS-1-j:j; u32 c=s.c[i]&0x7fff; if(!c) continue; int x=i%W,z=i/W;
      for(int y=0;y<H;y++){ int t=pc(c,y); if(!t) continue; bool me=ok[i]>>y&1;
        for(int a=0;a<4;a++){ int nx=x+DX(a),nz=z+DZ(a),ny=y; if(!in(nx,nz)) continue; int k=nz*W+nx;
          if(t==FLOOR){ if(get(s,nx,nz,y)!=FLOOR) continue; }
          else if(a==t-RAMP){ int f=get(s,nx,nz,y); if(f!=FLOOR){ if(get(s,nx,nz,y+1)!=t) continue; ny=y+1; } }
          else if(a==opp(t-RAMP)){ if(get(s,nx,nz,y-1)!=FLOOR) continue; ny=y-1; } else continue;
          bool o=ok[k]>>ny&1; if(o!=me){ ok[i]|=1<<y; ok[k]|=1<<ny; me=true; ch=true; } }
        if(t>=RAMP&&y>0&&pc(c,y-1)==FLOOR){ bool o=ok[i]>>(y-1)&1; if(o!=me){ ok[i]|=3<<(y-1); ch=true; } } } }
    pass++; }
  for(int i=0;i<CELLS;i++) for(int y=0;y<H;y++) if(pc(s.c[i],y)&&!(ok[i]>>y&1)){ int x=i%W,z=i/W,w=owner(s,x,z,y); put(s,x,z,y,0,0); mechGone(s,w,x,z,y); } }
#endif
HD void mechAfterMove(S& s,bool broke){
#ifdef CHARGE
  if(s.t%CHARGE==0) for(int p=0;p<2;p++) if(s.ch[p]<STORE) s.ch[p]++;
#endif
#ifdef LIFE
  for(int p=0;p<2;p++) while(s.qn[p]&&s.t-s.q[p][0].t>=LIFE) dropOldest(s,p);
#endif
#ifdef SUPPORT
  if(broke) collapse(s);
#endif
}
HD void mechPoint(S& s){
#ifdef WIPE
  for(int i=0;i<CELLS;i++) s.c[i]=0;
  for(int p=0;p<2;p++) put(s,CX,homeZ(p),0,FLOOR,p);
  mechInit(s);
#endif
}
HD float mechDuel(const S& s,float toss){   // chance that player 0 wins
  return toss; }
HD void mechLose(S& s,int loser){ knockOut(s,loser,false); }
HD bool mechScores(const S& s,int p){ return s.f[1-p].st==1&&s.p[p].x==CX&&s.p[p].z==homeZ(p)&&s.p[p].y==0; }
HD int dist(int x,int z,int y,int X,int Z,int Y){ return imax(imax(iabs(x-X),iabs(z-Z)),iabs(y-Y)); }
// Turns p would need to score if nobody interfered.
HD int mechNeed(const S& s,int p){
  const Pl& q=s.p[p]; const Fl& f=s.f[1-p]; int hz=homeZ(p); int x=q.x,z=q.z,y=q.y,w=0;
  if(q.out){ x=CX; z=hz; y=0; w=q.out; }
  if(f.st==1) return w+dist(x,z,y,CX,hz,0);
  return w+dist(x,z,y,f.x,f.z,f.y)+dist(f.x,f.z,f.y,CX,hz,0); }
// Where a simple player heads.
HD void mechGoal(const S& s,int p,Rng& r,int& x,int& z,int& y){
  const Fl& e=s.f[1-p]; const Fl& m=s.f[p];
  if(e.st==1&&(m.st!=1||(rnd(r)&3))){ x=CX; z=homeZ(p); y=0; return; }
  if(m.st==1&&(rnd(r)&3)){ x=s.p[1-p].x; z=s.p[1-p].z; y=s.p[1-p].y; return; }
  if(m.st==2&&(rnd(r)&1)){ x=m.x; z=m.z; y=m.y; return; }
  if(!s.p[1-p].out&&(rnd(r)&7)==0){ x=s.p[1-p].x; z=s.p[1-p].z; y=s.p[1-p].y; return; }
  x=e.x; z=e.z; y=e.y; }
// Chance (0..1) to try a mechanism action (kind 3) and how to draw one.
HD bool mechSample(const S& s,int p,Rng& r,Act& a){ return false; }
