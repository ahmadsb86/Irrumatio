// The bot's first guess about each action at the start of a turn of the last one.js game:  node probe.js turnNo
const fs=require('fs'),G=require('./engine.js'),f=JSON.parse(fs.readFileSync(__dirname+'/../../runs/raid-one-games.json')),s=G.newGame(f.rules),T=+process.argv[2];
for(const m of f.games[0].moves){ if(s.turnNo>=T)break; const [x,w]=Array.isArray(m)?m:[m,1]; G.apply(s,x,!!w); }
const show=(q,d)=>console.log(d,'blue '+G.guess(q).toFixed(3),'plans',G.distance(q,0).toFixed(1),G.distance(q,1).toFixed(1),'held',q.held.join(),'got',q.got.join());
show(s,'now '+(s.turn?'red':'blue'));
for(const a of G.legal(s)){const q=G.clone(s);G.apply(q,a,true);show(q,G.ACTION_NAMES[a>>2]+(a===20?'':'^>v<'[a&3]));}
