// How long one guess takes, over the positions of the last one.js game.
const fs=require('fs'),G=require('./engine.js'),f=JSON.parse(fs.readFileSync(__dirname+'/../../runs/raid-one-games.json')),s=G.newGame(f.rules),all=[];
for(const m of f.games[0].moves){const [x,w]=Array.isArray(m)?m:[m,1]; G.apply(s,x,!!w); if(s.winner<0)all.push(G.clone(s));}
let v=0; for(const q of all)v+=G.guess(q); v=0; const t=process.hrtime.bigint(); for(let i=0;i<10;i++)for(const q of all)v+=G.guess(q);
console.log(all.length+' positions, '+(Number(process.hrtime.bigint()-t)/1e4/all.length).toFixed(1)+' us a guess, sum '+v.toFixed(6));
