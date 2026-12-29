// Sums up the games of my own request that are already done:  node partial.js
const fs=require('fs'),d=__dirname+'/../../runs/queue/',{describe,winRate}=require('../../tools/card.js');
for(const f of fs.readdirSync(d).filter(f=>f.startsWith('raid-')&&f.endsWith('.json'))){
  const q=JSON.parse(fs.readFileSync(d+f)),L=fs.existsSync(d+f+'l')?fs.readFileSync(d+f+'l','utf8').trim().split('\n').map(x=>JSON.parse(x)):[];
  const kind=j=>j.luck>0?'luck':j.b.ban?'no '+j.b.ban:j.visits[0]>j.visits[1]?(j.luck?'skillVsLuck':'deeper'):'mirror',g={};
  for(const r of L)(g[kind(q.jobs[r.i])]??=[]).push(r);
  for(const k in g){const w=winRate(g[k].filter(r=>!r.error));console.log(k,g[k].length,'games',(w.p*100).toFixed(0)+'%');}
  if(g.mirror){console.log(describe(g.mirror).join('\n'));}
}
process.exit(0);
