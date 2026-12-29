// What a full search thinks at a turn of the last one.js game:  node think.js turnNo visits
const fs=require('fs'),G=require('./engine.js'),{makeBot}=require('../../core/search.js'),f=JSON.parse(fs.readFileSync(__dirname+'/../../runs/raid-one-games.json')),s=G.newGame(f.rules),T=+process.argv[2];
for(const m of f.games[0].moves){ if(s.turnNo>=T)break; const [x,w]=Array.isArray(m)?m:[m,1]; G.apply(s,x,!!w); }
const t=makeBot(G,f.rules,{jitter:+(process.argv[4]||0)}).think(s); t.upTo(+process.argv[3]||600);
const nm=a=>G.ACTION_NAMES[a>>2]+(a===20?'':'^>v<'[a&3]);
for(const k of [...t.top.kids].sort((a,b)=>b.n-a.n)){let l=nm(k.a)+' n'+k.n+' q'+k.q.toFixed(3),x=k.win; while(x&&x.kids){const b=x.kids.reduce((p,q)=>q.n>p.n?q:p); if(!b.n)break; l+=' '+nm(b.a); x=b.win;} console.log(l);}
