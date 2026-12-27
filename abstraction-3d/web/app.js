let L=17;const LEN={},W=11,H=5,$=i=>document.getElementById(i),cv=$('c'),g=cv.getContext('2d'),COL=['#4da3ff','#ff7a59'];
let mode='watch',frames=[],at=0,playing=true,last=0,run=0,cur=null,base=null,act=0n,nb=0,tool='move',lv=1,dir=2,hover=null,busy=false,tossT=0;
const DX=[1,-1,0,0,1,1,-1,-1,0],DZ=[0,0,1,-1,1,-1,1,-1,0];
function parse(b64,ev=0,ms){const b=Uint8Array.from(atob(b64),c=>c.charCodeAt(0)),v=new DataView(b.buffer),o=W*L*4,i=k=>v.getInt8(k);
  return{b64,ev,ms,c:new Uint32Array(b.buffer.slice(0,o)),p:[0,1].map(k=>({x:i(o+4*k),z:i(o+4*k+1),y:i(o+4*k+2),out:b[o+4*k+3]})),f:[0,1].map(k=>({x:i(o+8+5*k),z:i(o+9+5*k),y:i(o+10+5*k),st:b[o+11+5*k],tm:b[o+12+5*k]})),score:[b[o+18],b[o+19]],done:b[o+20],win:b[o+21],t:v.getUint16(o+22,true)}}
const get=(s,x,z,y)=>x<0||z<0||x>=W||z>=L||y<0||y>=H?0:s.c[z*W+x]>>>(3*y)&7,own=(s,x,z,y)=>s.c[z*W+x]>>>(15+y)&1;
const post=(u,o)=>fetch(u,{method:'POST',body:JSON.stringify({mech:$('mech').value||'base',...o})});
const count=(s,p)=>{let n=0;for(let z=0;z<L;z++)for(let x=0;x<W;x++)for(let y=0;y<H;y++)if(get(s,x,z,y)&&own(s,x,z,y)===p&&!(y===0&&x===5&&(z===0||z===L-1)))n++;return n};
// view: the long side runs left to right, tilted
let k=30,ox=0,oy=0;const P=(x,z,y)=>[ox+(z*1.0+x*.45)*k,oy+(-x*.62-y*.62)*k+0];
function size(){const r=cv.parentElement.getBoundingClientRect(),d=devicePixelRatio||1;cv.width=r.width*d;cv.height=r.height*d;g.setTransform(d,0,0,d,0,0);k=Math.min(r.width/(L+W*.45+1),r.height/(W*.62+H*.62+1.5));ox=(r.width-(L+W*.45)*k)/2+0*k;oy=(r.height+(W*.62+(H-1)*.62)*k)/2;draw()}
function poly(pts,fill,stroke){g.beginPath();pts.forEach((p,i)=>i?g.lineTo(...p):g.moveTo(...p));g.closePath();if(fill){g.fillStyle=fill;g.fill()}if(stroke){g.strokeStyle=stroke;g.stroke()}}
function shade(h,f,a=1){const n=parseInt(h.slice(1),16),q=v=>Math.round(Math.min(255,v*f));return`rgba(${q(n>>16)},${q(n>>8&255)},${q(n&255)},${a})`}
function piece(s,x,z,y,t,ghost){const c=COL[own(s,x,z,y)],a=ghost?.45:y?.86:.95,f=.42+.13*y;g.lineWidth=1;
  if(t===1){poly([P(x,z,y),P(x+1,z,y),P(x+1,z+1,y),P(x,z+1,y)],shade(c,f,a),shade(c,f+.35,a));return}
  const r=t-2,h=(cx,cz)=>y-1+(r===0?cx:r===1?1-cx:r===2?cz:1-cz),q=[[0,0],[1,0],[1,1],[0,1]].map(([i,j])=>P(x+i,z+j,h(i,j)));poly(q,shade(c,f+.22,a),shade(c,f+.6,a));
  const m=P(x+.5,z+.5,y-.5),e=P(x+.5+DX[r]*.3,z+.5+DZ[r]*.3,y-.2);g.strokeStyle='rgba(255,255,255,.75)';g.lineWidth=2;g.beginPath();g.moveTo(...m);g.lineTo(...e);g.stroke();g.beginPath();g.arc(...e,2.5,0,7);g.fillStyle='#fff';g.fill()}
function hOf(s,o){return get(s,o.x,o.z,o.y)>1?o.y-.5:o.y}
function man(s,p,i){const y=hOf(s,p),a=P(p.x+.5,p.z+.5,y),b=P(p.x+.5,p.z+.5,y+.75);g.lineCap='round';g.lineWidth=k*.34;g.strokeStyle='#0b1015';g.beginPath();g.moveTo(...a);g.lineTo(...b);g.stroke();g.lineWidth=k*.26;g.strokeStyle=COL[i];g.beginPath();g.moveTo(...a);g.lineTo(...b);g.stroke();g.lineCap='butt'}
function flag(x,z,y,i){const a=P(x+.5,z+.5,y),b=P(x+.5,z+.5,y+1.3);g.lineWidth=2;g.strokeStyle='#dfe7ee';g.beginPath();g.moveTo(...a);g.lineTo(...b);g.stroke();poly([b,[b[0]+k*.5,b[1]+k*.17],[b[0],b[1]+k*.34]],COL[i],'#0b1015')}
function draw(){const s=cur;g.clearRect(0,0,cv.width,cv.height);if(!s)return;g.lineWidth=1;
  for(let x=0;x<=W;x++){g.strokeStyle='#1d2732';g.beginPath();g.moveTo(...P(x,0,0));g.lineTo(...P(x,L,0));g.stroke()}for(let z=0;z<=L;z++){g.beginPath();g.moveTo(...P(0,z,0));g.lineTo(...P(W,z,0));g.stroke()}
  for(let x=W-1;x>=0;x--)for(let y=0;y<H;y++)for(let z=0;z<L;z++){const t=get(s,x,z,y);if(t)piece(s,x,z,y,t);
    s.p.forEach((p,i)=>{if(!p.out&&p.x===x&&p.z===z&&p.y===y){man(s,p,i);if(s.f[1-i].st===1)flag(x,z,hOf(s,p)+.5,1-i)}});s.f.forEach((f,i)=>{if(f.st!==1&&f.x===x&&f.z===z&&f.y===y)flag(x,z,hOf(s,f),i)})}
  if(mode==='play'&&hover&&!s.p[0].out){const h=hover;g.lineWidth=2;poly([P(h.x,h.z,h.y),P(h.x+1,h.z,h.y),P(h.x+1,h.z+1,h.y),P(h.x,h.z+1,h.y)],'rgba(255,255,255,.16)','#fff')}
  const st=i=>s.p[i].out?`back in ${s.p[i].out}`:s.f[1-i].st===1?'has the flag':'';$('score').innerHTML=`<span style="color:var(--a)">Blue ${s.score[0]}</span> : <span style="color:var(--b)">${s.score[1]} Red</span> · turn ${s.t} · builds <span style="color:var(--a)">${count(s,0)}</span> / <span style="color:var(--b)">${count(s,1)}</span>`;
  $('msg').textContent=[st(0)&&'Blue '+st(0),st(1)&&'Red '+st(1),s.done?(s.win===2?'Draw':(s.win?'Red':'Blue')+' wins'):'',s.ms!=null?`bot ${s.ms} ms`:''].filter(Boolean).join(' · ')}
function note(ev){if(!ev)return;const cap=ev&12,w=cap?(cap===12?-1:cap===4?0:1):ev&2?0:1;const t=$('toss');t.textContent=cap?(w<0?'Both score':(w?'Red':'Blue')+' scores'):(w?'Red':'Blue')+' wins the duel';t.style.background=w<0?'#fff':COL[w];t.className='show';clearTimeout(tossT);tossT=setTimeout(()=>t.className='',cap?700:350)}
function show(i){at=i;cur=frames[i];$('seek').value=i;note(cur.ev);draw()}
async function watch(){const id=++run;frames=[];at=0;playing=true;$('pp').textContent='Pause';const r=(await post('/match',{sims:+$('sims').value})).body.getReader(),d=new TextDecoder();let b='';
  for(;;){const{value,done}=await r.read();if(id!==run){r.cancel();return}if(done)break;b+=d.decode(value,{stream:true});const q=b.split('\n');b=q.pop();for(const l of q){const j=JSON.parse(l);frames.push(parse(j.state,j.ev))}$('seek').max=frames.length-1;if(!cur||cur.t>frames.length||at===0)show(0)}}
function loop(t){if(mode==='watch'&&playing&&at<frames.length-1&&t-last>1000/+$('speed').value){last=t;show(at+1)}requestAnimationFrame(loop)}
async function fresh(){run++;const j=await(await post('/new',{})).json();base=cur=parse(j.state);act=0n;nb=0;draw()}
const mk=(kind,d,m)=>BigInt(kind|d<<2|m<<6|($('atk').checked?256:0));
async function go(a){if(busy||base.done)return;busy=true;a|=act&~511n;try{const j=await(await post('/turn',{state:base.b64,act:a.toString(),sims:+$('sims').value})).json();base=cur=parse(j.state,j.ev,j.ms);act=0n;nb=0;note(j.ev);draw()}finally{busy=false}}
async function build(d,type){if(nb===3){$('msg').textContent='Three extra builds a turn at most here';return}const keep=[act,nb];act=(act&~(3n<<9n))|(BigInt(nb+1)<<9n)|(BigInt(d|lv<<4|type<<6)<<BigInt(11+9*nb));nb++;
  const j=await(await post('/preview',{state:base.b64,act:act.toString()})).json(),n=parse(j.state);if(n.c.every((v,i)=>v===cur.c[i])){[act,nb]=keep;$('msg').textContent='Nothing to attach that to';return}cur=n;draw()}
function cell(e){const r=cv.getBoundingClientRect(),me=cur.p[0],y=tool==='move'?me.y:me.y-1+lv,Y=(oy-(e.clientY-r.top))/k/.62-y,X=Y,Z=(e.clientX-r.left-ox)/k-X*.45;const x=Math.floor(X),z=Math.floor(Z);let d=-1;for(let i=0;i<9;i++)if(me.x+DX[i]===x&&me.z+DZ[i]===z)d=i;return d<0||x<0||z<0||x>=W||z>=L?null:{x,z,y,d}}
cv.onmousemove=e=>{if(mode==='play'&&cur){hover=cell(e);draw()}};
cv.onclick=e=>{if(mode!=='play'||!cur||cur.p[0].out)return;const h=cell(e);if(!h)return;if(tool==='move')h.d<8&&go(mk(1,h.d,lv===2?2:lv===0?1:0));else if(tool==='break')go(mk(2,h.d,lv));else build(h.d,tool==='floor'?1:2+dir)};
const seg=(id,f)=>$(id).onclick=e=>{const b=e.target.closest('button');if(!b)return;[...$(id).children].forEach(q=>q.classList.toggle('on',q===b));f(b.dataset)};
seg('mode',d=>{mode=d.m;$('watch').hidden=mode!=='watch';$('play').hidden=mode!=='play';cur=null;mode==='watch'?watch():fresh()});seg('tool',d=>tool=d.t);seg('lv',d=>lv=+d.l);
$('turn').onclick=()=>{dir=[3,2,0,1][dir];$('dir').textContent=['↑','↓','→','←'][dir]};$('dir').textContent='→';$('undo').onclick=()=>{act=0n;nb=0;cur=base;draw()};$('wait').onclick=()=>go(mk(0,0,0));
$('new').onclick=()=>{cur=null;mode==='watch'?watch():fresh()};$('pp').onclick=()=>{playing=!playing;$('pp').textContent=playing?'Pause':'Resume'};$('seek').oninput=e=>{playing=false;$('pp').textContent='Resume';show(+e.target.value)};
new ResizeObserver(size).observe(cv.parentElement);size();fetch('/rules').then(r=>r.json()).then(q=>{q.forEach(([k,t,n])=>{LEN[k]=n;$('mech').add(new Option(t.replace(/\.$/,''),k))});$('mech').onchange=()=>{L=LEN[$('mech').value];size();$('new').onclick()};watch()});requestAnimationFrame(loop);
