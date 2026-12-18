/** Reproducible diagnostic, not an official-game win-rate calibration.
 * node simulation/review_traffic.mjs --output builds/traffic-before.json
 */
import fs from 'node:fs';
import vm from 'node:vm';
import {createHash} from 'node:crypto';
const bundle=fs.readFileSync('simulation/umalator_global.js','utf8'),ctx={console};
vm.runInNewContext(bundle,ctx);
const catalog=JSON.parse(fs.readFileSync('data/catalog_global.json','utf8'));
const base={name:'Example',strategy:0,speed:1200,stamina:1100,power:1200,guts:900,wisdom:1000,mood:2,
  distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:[]};
const rows=[];
for(const distance of [1600,2400])for(const scenario of ['equal-stats','strong-backline','strong-front'])for(let seed=1;seed<=16;seed++) {
  const course=catalog.courses.find(c=>c.track_name==='Tokyo'&&c.distance===distance&&c.surface==='Turf');
  const roster=Array.from({length:9},(_,id)=>({...base,id,name:'Runner '+id,strategy:id<2?0:id<4?1:id<7?2:3,
    ...(scenario==='strong-backline'&&id>=4?{speed:1600,power:1500,guts:1100}:{}),
    ...(scenario==='strong-backline'&&id<2?{speed:950,power:850}:{}),
    ...(scenario==='strong-front'&&id<2?{speed:2000,stamina:1300,power:1800,guts:1200}:{}),
    gate:(id+seed-1)%9+1}));
  const result=ctx.UmalatorBridge.run_field({roster,course:{...course,race_options:{simulation_mode:'field'}},condition:'Good',seed:seed*1237});
  if(result.error)throw Error(result.error);
  const blocked=roster.map((r,i)=>({strategy:r.strategy,seconds:result.trace.blocked_by[i].filter(x=>x>=0).length/15,
    late:result.trace.blocked_by[i].filter((x,f)=>x>=0&&result.trace.p[i][f]>=distance*2/3).length/15}));
  rows.push({distance,scenario,seed,winner_strategy:result.results[0].strategy,finish:result.results[0].finish_time,blocked});
}
const summaries=[];
for(const distance of [1600,2400])for(const scenario of ['equal-stats','strong-backline','strong-front']) {
  const cases=rows.filter(r=>r.distance===distance&&r.scenario===scenario),totals=cases.flatMap(r=>r.blocked);
  summaries.push({distance,scenario,races:cases.length,wins:[0,1,2,3].map(s=>cases.filter(r=>r.winner_strategy===s).length),
    mean_blocked_seconds:[0,1,2,3].map(s=>{const a=totals.filter(r=>r.strategy===s);return a.reduce((n,r)=>n+r.seconds,0)/a.length;}),
    mean_late_blocked_seconds:[0,1,2,3].map(s=>{const a=totals.filter(r=>r.strategy===s);return a.reduce((n,r)=>n+r.late,0)/a.length;})});
}
const report={bundle_sha256:createHash('sha256').update(bundle).digest('hex'),limits:'Synthetic lobbies and fixed seeds; no desired win rate is imposed.',summaries,rows};
const outputIndex=process.argv.indexOf('--output');
const output=outputIndex>=0?process.argv[outputIndex+1]:'builds/traffic-review.json';
if(!output||!/^builds[\/\\]/.test(output))throw Error('Traffic report must stay under builds/.');
fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(summaries,null,2));
