/** Activation-time value/duration scaling for the Global shared field.
 * Sources: pinned KuromiAK race-mechanics research (TheCing/uma-tools docs),
 * https://umamusumeschool.com/skill_special_conditions/ (training/fan thresholds),
 * https://umamusumelabo.com/chara_support/inarione-alternative (Firelight).
 * Historical community reconstruction; not verified official Global engine code.
 */
import skillData from '../third_party/umalator/uma-skill-tools/data/skill_data.json';

const statKeys=['speed','stamina','power','guts','wisdom'];
const tier=(value:number,thresholds:number[],multipliers:number[])=>
  multipliers[thresholds.filter(threshold=>value>=threshold).length];
const standard=[.8,.9,1,1.1,1.2];

export function teamBaseTotal(roster:any[],owner:any,stat:string):number {
  // Team 0 is free-for-all; it must never group all unassigned runners together.
  return roster.filter(r=>r.id===owner.id||(owner.team_id>0&&r.team_id===owner.team_id))
    .reduce((sum,r)=>{
      const raw=r[stat],adjusted=raw>1200?1200+Math.floor((raw-1200)/2):raw;
      return sum+adjusted*(1+.02*r.mood);
    },0);
}

export function activatedParamSkills(solver:any):number {
  const ids=Array.from(solver.usedSkills||[]) as string[];
  return ids.filter(id=>(skillData as any)[id]?.tags?.some((tag:number)=>tag>=601&&tag<=615)||
    (skillData as any)[id]?.alternatives?.some((a:any)=>a.baseDuration===-1&&a.effects.some((e:any)=>e.type>=1&&e.type<=5||e.type===32))).length;
}

export function fieldValueMultiplier(rule:number,args:any):number {
  const {solver,context,runner,request}=args;
  const source=runner.source||runner;
  switch(rule||1) {
    case 1:return 1;
    case 2:return Math.min(1+.01*source.skills.length,1.2);
    case 3:case 4:case 5:case 6:case 7:
      return tier(teamBaseTotal(request.roster,source,statKeys[rule-3]),[1200,1800,2600,3600],standard);
    case 10:return tier(source.training_wins??0,[6,14,18,25],standard);
    case 11:return tier(context.lateCornerPasses||0,[2,3,4],[1,1.1,1.2,1.25]);
    case 12:return tier(source.fan_count??0,[20000,50000,100000,160000],standard);
    case 13:return tier(Math.max(...statKeys.map(k=>source[k])),[600,800,1000,1100],standard);
    case 14: {
      const count=activatedParamSkills(solver);
      return tier(count,[3,5,6],[0,1,2,3]);
    }
    case 19:return 1; // Flat addition after multiplication below.
    case 20:return tier(context.maxMidSideTime||0,[2,4,6],[1,2,3,4]);
    case 22:return tier(solver.horse.speed,[1700,1800,1900,2000],[0,1,2,3,4]);
    case 23:return tier(solver.horse.speed,[1400,1600],[1,2,3]);
    case 24:return tier(source.arc_potential??0,[10,20],[1,1.1,1.2]);
    case 25:return tier(context.maxEarlyLead||0,[10,25],[1,1.4,1.8]);
    case 32:return source.legendary_inn?1.2:1;
    case 34:return (context.distanceToLeader??0)>=20?1.8:1;
    case 35:
      if(solver.course.distanceType===2)return 4500/3500;
      return solver.course.raceTrackId===10005&&solver.course.distance===2500&&source.fan_count>=146738?5500/3500:1;
    case 36:return solver.course.distanceType===3?6500/4500:1;
    case 37:return source.team_rank_s?1.2:1;
    case 41:return source.performance_levels>=30?1.2:1;
    case 42:return [2,3].includes(solver.course.distanceType)?1+500/(args.rawModifier||3500):1;
    // Rules 8/9 use the reference solver's seeded 60/30/10 lottery, not an average.
    case 8:case 9:return 1;
    default:throw new Error(`Field value scaling ${rule} is not implemented.`);
  }
}

export function fieldDurationMultiplier(rule:number,args:any):number {
  const {solver,context}=args,hp=solver.hp?.hp??0;
  switch(rule||1) {
    case 1:case 4:return 1; // Rule 4 extends active timers on each pass, in field_race.
    case 2:return Math.min(.8+Math.max(0,context.distanceToLeader||0)/62.5,1.6);
    case 3:return tier(hp,[2000,2400,2600,2800,3000,3200,3500],[1,1.5,2,2.2,2.5,3,3.5,4]);
    case 5:return tier(context.maxMidSideTime||0,[2,4,6],[1,2,3,4]);
    case 7:return tier(hp,[1500,1800,2000,2100],[1,1.5,2,2.5,3]);
    default:throw new Error(`Field duration scaling ${rule} is not implemented.`);
  }
}

export function applyFieldScaling(effects:any[],args:any):any[] {
  const id=String(args.context.currentSkillId||args.skillId||'');
  return effects.map(effect=>{
    const scaling=effect.valueScaling||1,duration=effect.durationScaling||1;
    // The pinned make_skill_data.pl has already multiplied scenario modifiers by
    // the maximum 1.2. Undo that export convention before using actual inputs.
    const exportFactor=!effect.unflattened&&/^2100[1-8][12]$/.test(id)&&scaling>=3&&![8,9].includes(scaling)?1.2:1;
    return {...effect,modifier:effect.modifier/exportFactor*fieldValueMultiplier(scaling,{...args,rawModifier:effect.rawModifier})+(scaling===19&&(args.context.distanceToLeader||0)>=20?.1:0),
      baseDuration:effect.baseDuration*fieldDurationMultiplier(duration,args),
      valueScaling:[8,9].includes(scaling)?scaling:1,durationScaling:duration===4?4:1};
  });
}
