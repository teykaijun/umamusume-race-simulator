/** Field-only effects that the pinned one-runner solver cannot express.
 * Equations/targeting: KuromiAK, Uma Musume Race Mechanics, pinned at
 * https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/docs/Uma%20Musume%20Race%20Mechanics.md
 * Rushed forced end: original reverse-engineering report, 2021-04-09,
 * https://threadreaderapp.com/thread/1380522212411645956.html and independent
 * https://umamusumeschool.com/skill_special_conditions/ (2023-01-16).
 * This module has no shared mutable state or random stream of its own.
 */
const HORSE_LANE=1/18;
const clamp=(v:number,lo:number,hi:number)=>Math.max(lo,Math.min(hi,v));
type Effect={type:number,modifier:number,duration:number,skillId?:string};
type TargetOptions={condition?:string,strategy?:number,time?:number,effect?:Partial<Effect>,
  isDebuff?:boolean,recoveryIds?:Iterable<number>,targetLimit?:number,horseLane?:number,
  position?:number,umaId?:string|number,rankThreshold?:number};

/** Use the immutable frame snapshot, not another solver's partly advanced state. */
function snapshot(r:any,owner:any) {
  const field=owner.context?.field;
  return field?.length?field.find((s:any)=>s.id===r.id):r.context?.self;
}
function team(r:any,s:any) {return s?.teamId??s?.team_id??r.team_id??r.source?.team_id??r.entry?.team_id;}
export function fieldTeammates(a:any,b:any,as:any=a.context?.self,bs:any=b.context?.self):boolean {
  const at=team(a,as),bt=team(b,bs);
  return Number.isInteger(at)&&at>0&&Number.isInteger(bt)&&bt>0&&at===bt;
}
export function strategyMatchesField(a:number,b:number):boolean {
  return a===b||((a===1||a===5)&&(b===1||b===5));
}
export function targetStrategy(condition:string):number|undefined {
  const match=condition.match(/running_style_(?:temptation_opponent_count|count)_(nige|senko|senkou|sashi|sasi|oikomi)(?:\b|_)/);
  return match?({nige:1,senko:2,senkou:2,sashi:3,sasi:3,oikomi:4} as any)[match[1]]:undefined;
}

/** A skill changes cone depth, while the maximum cone width stays constant.
 * Lane coordinates are normalized course widths, longitudinal distance is metres.
 */
export function isFieldVisible(self:any,other:any,visibleDistance=20,horseLane=HORSE_LANE):boolean {
  if(!self||!other||self.id===other.id||other.finished||visibleDistance<=0)return false;
  const gap=Math.fround(Math.fround(other.pos)-Math.fround(self.pos));
  const lateral=Math.abs(Math.fround(Math.fround(other.lane)-Math.fround(self.lane)));
  return gap>=0&&gap<=visibleDistance&&
    lateral<=Math.fround((Math.fround(gap/visibleDistance)*Math.fround(11.5*horseLane)+Math.fround(2*horseLane))/2);
}

/** Select first, then exclude allied debuff recipients. Teammates can satisfy
 * trigger predicates and occupy target slots, but cannot receive a debuff.
 */
export function selectFieldTargets(owner:any,targetType:number,runners:any[],options:TargetOptions={}):any[] {
  if(![1,2,4,7,9,10,11,18,19,20,21,22,23].includes(targetType))
    throw new Error(`Unsupported field target ${targetType}.`);
  const self=snapshot(owner,owner);
  if(!self)throw new Error('Field targeting needs an owner frame snapshot.');
  const desired=options.strategy??targetStrategy(options.condition||'');
  if((targetType===18||targetType===21)&&desired===undefined)
    throw new Error('Strategy-target effect is missing its strategy condition.');
  const recoveries=options.recoveryIds===undefined?null:new Set(options.recoveryIds);
  const vision=self.visionMeters??fieldVision(owner,options.time??0);
  const ahead=(s:any)=>s.pos>self.pos||(s.pos===self.pos&&s.rank<self.rank);
  const behind=(s:any)=>s.pos<self.pos||(s.pos===self.pos&&s.rank>self.rank);
  let selected=runners.filter(r=>{
    const s=snapshot(r,owner);if(!s||s.finished)return false;
    if(targetType===1)return r.id===owner.id;
    if(targetType===2)return true;
    if(targetType===11)return r.id===owner.id||fieldTeammates(owner,r,self,s);
    if(r.id===owner.id)return false;
    switch(targetType) {
      case 4:return isFieldVisible(self,s,vision,options.horseLane??HORSE_LANE);
      case 7:
        if(Number.isInteger(options.rankThreshold))return s.rank<=options.rankThreshold!;
        if(!Number.isFinite(options.position))throw new Error('Position-target effect is missing its position.');
        return s.pos>Number(options.position);
      case 9:return ahead(s);
      case 10:return behind(s);
      case 18:return strategyMatchesField(s.strategy,desired!);
      case 19:return Boolean(s.isRushed??s.rushed)&&ahead(s);
      case 20:return Boolean(s.isRushed??s.rushed)&&behind(s);
      case 21:return Boolean(s.isRushed??s.rushed)&&strategyMatchesField(s.strategy,desired!);
      case 22:
        if(options.umaId===undefined)throw new Error('Character-target effect is missing its character ID.');
        return String(s.umaId??s.character_id??r.umaId)===String(options.umaId);
      case 23:return recoveries?recoveries.has(r.id):Boolean(s.recoveredNow);
      default:throw new Error(`Unsupported field target ${targetType}.`);
    }
  }).sort((a,b)=>a.id-b.id);
  if(options.targetLimit!==undefined) {
    if(!Number.isInteger(options.targetLimit)||options.targetLimit<0)throw new Error('Invalid field target count.');
    selected=selected.slice(0,options.targetLimit);
  }
  const debuff=options.isDebuff??(options.effect?.type===13||(options.effect?.modifier??0)<0);
  return debuff?selected.filter(r=>r.id===owner.id||!fieldTeammates(owner,r,self,snapshot(r,owner))):selected;
}

/** Runaway affects all strategy coefficients, so promotion must happen before
 * HP, phase speed, acceleration and position-keeping tables are constructed.
 * Front-runner condition matching still treats strategies1 and5 as equivalent.
 */
export function prepareFieldHorse(desc:any,selectedDefinitions:Iterable<any>):any {
  const front=desc.strategy===1||desc.strategy==='Nige';
  if(!front)return {...desc};
  const hasRunaway=Array.from(selectedDefinitions).some(item=>{
    const definition=Array.isArray(item)?item[1]:(item.definition??item);
    return definition?.alternatives?.some((alt:any)=>!alt.precondition&&
      ['running_style==1','always==1'].includes(String(alt.condition).replace(/\s/g,''))&&
      alt.effects?.some((effect:any)=>effect.type===6&&effect.target===1));
  });
  return {...desc,strategy:hasRunaway?(typeof desc.strategy==='string'?'Oonige':5):desc.strategy};
}

export function fieldVision(runner:any,time:number):number {
  const buffs=(runner.fieldVisionEffects||[]).filter((effect:any)=>time+1e-10<effect.expires);
  runner.fieldVisionEffects=buffs;
  const vision=Math.max(0,(runner.baseVisionMeters??20)+buffs.reduce((sum:number,e:any)=>sum+e.modifier,0));
  runner.visionMeters=vision;
  return vision;
}

/** modifier and duration are already normalized/scaled by the activating owner.
 * Return false for standard effects; caller delegates those to RaceSolver once.
 */
export function applyFieldSpecialEffect(runner:any,effect:Effect,time:number):boolean {
  const s=runner.solver;
  switch(effect.type) {
    case 48:
      (s.jpThrottleEffects??=[]).push({accel:effect.modifier/10,end:effect.duration<0?Infinity:time+effect.duration});
      return true;
    case 6:
      if(s.horse.strategy!==5)throw new Error('Runaway must be prepared before solver construction.');
      s.posKeepStrategy=5;
      return true;
    case 8:
      if(!Number.isFinite(effect.modifier)||!Number.isFinite(effect.duration))throw new Error('Invalid vision effect.');
      (runner.fieldVisionEffects??=[]).push({skillId:effect.skillId,modifier:effect.modifier,
        expires:effect.duration<0?Infinity:time+effect.duration});
      fieldVision(runner,time);
      return true;
    case 13:
      if(!Number.isFinite(effect.modifier)||effect.modifier<0)throw new Error('Invalid Rushed forced duration.');
      // Frenzied can shorten a naturally long Rushed episode. It replaces its
      // recovery schedule with a forced deadline, rather than adding duration.
      if(s.isRushed)runner.fieldRushedForceEnd=time+effect.modifier;
      return true;
    case 29:
      if(runner.fieldRushedConfigured)throw new Error('Rushed probability effects must precede its pre-race lottery.');
      if(!Number.isFinite(effect.modifier))throw new Error('Invalid Rushed probability modifier.');
      runner.rushedProbabilityDeltaPoints=(runner.rushedProbabilityDeltaPoints??0)+effect.modifier;
      return true;
    default:return false;
  }
}

/** Builder must disable its constructor Rushed lottery. Run exactly once after
 * gate/green effects, including Restraint's +60 wisdom and -3 percentage points.
 * Do not invoke upstream initRushedState, which hardcodes a second ID discount.
 */
export function configureFieldRushed(runner:any,enabled:boolean,probabilityDeltaPoints=0):number {
  if(runner.fieldRushedConfigured)return runner.fieldRushedProbability;
  const s=runner.solver;
  runner.fieldRushedConfigured=true;s.rushedKakari=enabled;
  s.rushedSection=-1;s.rushedEnterPosition=-1;
  // The game draws one integer 0-99 and rushes when the percentage exceeds it,
  // so a fractional chance acts as its ceiling (9.74% behaves as 10%).
  // Source: kachi-dev/uma-race-simulator src/sim/ai/temptation.rs lot_temptation.
  const points=enabled?clamp((6.5/Math.log10(.1*s.horse.wisdom+1))**2+
    (runner.rushedProbabilityDeltaPoints??0)+probabilityDeltaPoints,0,100):0;
  const chance=enabled?Math.min(100,Math.ceil(points))/100:0;
  runner.fieldRushedProbability=chance;
  if(enabled&&points>s.rushedRng.uniform(100)) {
    s.rushedSection=2+s.rushedRng.uniform(8);
    s.rushedEnterPosition=s.sectionLength*s.rushedSection;
  }
  return chance;
}

/** Called in place of the solver's Rushed update, with the same simulation clock.
 * Forced duration suppresses natural 3-second lotteries and the 12-second cap.
 */
export function updateFieldRushed(runner:any,time:number,originalUpdate:()=>void):void {
  const s=runner.solver;
  if(!s.rushedKakari)return;
  if(runner.fieldRushedForceEnd!==undefined) {
    if(!s.isRushed){delete runner.fieldRushedForceEnd;return;}
    if(time+1e-10>=runner.fieldRushedForceEnd){delete runner.fieldRushedForceEnd;s.endRushedState();}
    return;
  }
  originalUpdate.call(s);
}
