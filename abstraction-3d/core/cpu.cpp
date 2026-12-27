// The match kernels of kernel.cu on the processor. Same source, same results per match; worker
// threads pick up matches one by one and rest while their number is above `limit` (set from the temperature).
#include <cstdint>
#include <cmath>
#include <cstring>
#include <atomic>
#include <thread>
#include <vector>
#include <windows.h>
#define __device__ static inline
#define __global__ __declspec(dllexport)
struct Dim { int x; }; static thread_local Dim blockIdx,threadIdx; static Dim blockDim{1};
#undef near
#undef X
#include "kernel.cu"
static std::atomic<int> lim{4},go{0};
extern "C" __global__ void set_limit(int n){ lim=n; }
template<class F> static void par(int n,F f){
  go=0; std::vector<std::thread> v; int T=(int)std::thread::hardware_concurrency();
  for(int k=0;k<T;k++) v.emplace_back([&,k]{ SetThreadPriority(GetCurrentThread(),THREAD_PRIORITY_LOWEST);
    while(go<n){ if(k>=lim){ Sleep(50); continue; } int i=go++; if(i>=n) break; blockIdx.x=i; threadIdx.x=0; f(); } });
  for(auto& t:v) t.join(); }
extern "C" __global__ void run_krun(int n,S* st,Rec* rc,Prog* pg,Field* fd,Node* nodes,short* tab,u32* rng,int m,int cap,int tabn,const Side* sd,const float* toss,int budget,int maxt,Act* log,int logT,const int* live,int per){
  par(n,[=]{ krun(st,rc,pg,fd,nodes,tab,rng,m,cap,tabn,sd,toss,budget,maxt,log,logT,live,per); }); }
extern "C" __global__ void run_kinit(int n,S* st,Rec* rc,u32* rng,int m,u32 seed){ for(int i=0;i<n;i++){ blockIdx.x=i; kinit(st,rc,rng,m,seed); } }
extern "C" __global__ void run_kdone(int n,const S* st,int m,u8* o,int maxt){ for(int i=0;i<n;i++){ blockIdx.x=i; kdone(st,m,o,maxt); } }
extern "C" __global__ void run_kknock(int n,S* st,int m,u32 seed,int* ok){ for(int i=0;i<n;i++){ blockIdx.x=i; kknock(st,m,seed,ok); } }
extern "C" __global__ void run_ksizes(int n,int* o){ blockIdx.x=0; ksizes(o); }
