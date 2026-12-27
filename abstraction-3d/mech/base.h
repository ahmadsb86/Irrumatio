// Hooks a mechanism may change. The base game: capture the flag, a duel is a toss.
HD void mechInit(S& s){}
HD void mechBeforeMove(S& s,Act* a,Rng& r){}
HD void mechAfterMove(S& s,Act* a,Rng& r){}
HD void mechBroke(S& s,int p,int x,int z,int y){}
HD void mechPoint(S& s){}
HD float mechDuel(const S& s,float toss){ return toss; }   // chance that player 0 wins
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
