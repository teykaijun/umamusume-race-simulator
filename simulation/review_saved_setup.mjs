/** Compare a workspace copy of an existing setup; never writes game/user data. */
import fs from 'node:fs';
import vm from 'node:vm';
import {createHash} from 'node:crypto';
const save=JSON.parse(fs.readFileSync('.tools/research-jp/user-setup-readonly.json','utf8'));
if(save.region!=='global')throw Error('This historical baseline is Global only.');
const catalog=JSON.parse(fs.readFileSync('data/catalog_global.json','utf8'));
const course=catalog.courses.find(c=>c.id===save.course_id);if(!course)throw Error('Saved course not found.');
const summaries=[];
for(const [version,file]of [['0.6.1','.tools/research-jp/umalator_global_v061.js'],['0.7.0','simulation/umalator_global.js']]) {
  const bundle=fs.readFileSync(file,'utf8'),ctx={console};vm.runInNewContext(bundle,ctx);
  const rows=[];
  for(let i=0;i<24;i++) {
    const seed=i===0?save.seed:(save.seed+i*1237)>>>0;
    const result=ctx.UmalatorBridge.run_field({roster:save.roster,course:{...course,race_options:{...save.race_options,simulation_mode:'field'}},condition:save.condition,seed});
    if(result.error)throw Error(version+': '+result.error);
    const blocked=save.roster.map((r,j)=>({id:r.id,strategy:r.strategy,seconds:result.trace.blocked_by[j].filter(x=>x>=0).length/15,
      late:result.trace.blocked_by[j].filter((x,f)=>x>=0&&result.trace.p[j][f]>=course.distance*2/3).length/15}));
    rows.push({seed,winner_id:result.results[0].id,winner_strategy:result.results[0].strategy,blocked,
      finish_order:result.results.map(r=>r.id),finish_times:result.results.map(r=>r.finish_time)});
  }
  const byStyle=[0,1,2,3,4].map(strategy=>{
    const a=rows.flatMap(r=>r.blocked).filter(b=>b.strategy===strategy);
    return {strategy,entrants:save.roster.filter(r=>r.strategy===strategy).length,wins:rows.filter(r=>r.winner_strategy===strategy).length,
      mean_blocked_seconds:a.length?a.reduce((n,r)=>n+r.seconds,0)/a.length:null,
      mean_late_blocked_seconds:a.length?a.reduce((n,r)=>n+r.late,0)/a.length:null};
  });
  summaries.push({version,bundle_sha256:createHash('sha256').update(bundle).digest('hex'),races:rows.length,by_style:byStyle,rows});
}
const output={course_id:course.id,distance:course.distance,entrant_count:save.roster.length,
  limits:'Read-only copy; runner IDs only. Fixed saved seed plus23 variations. These model comparisons do not establish official-game win rates.',summaries};
fs.writeFileSync('builds/saved-setup-traffic-v0.7.0.json',JSON.stringify(output,null,2)+'\n');
console.log(JSON.stringify(summaries.map(({rows,...summary})=>summary),null,2));
