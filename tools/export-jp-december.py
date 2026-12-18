"""Build the JP December numeric overlay from pinned public research exports.

Usage: python tools/export-jp-december.py PATH_TO_INPUT_DIRECTORY
Inputs and original public URLs are pinned below. No network or game access is
required at runtime. Run generate-catalog.mjs and the rating exporter afterward.
"""
import argparse
import collections
import copy
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MEE = 'https://raw.githubusercontent.com/mee1080/umasim/38c8759a5d4a24f9485d6c36d15eb5edbf7b66bc/data/'
GT = 'https://gametora.com/data/umamusume/'
ALPHA = 'https://raw.githubusercontent.com/alpha123/uma-tools/'
INPUTS = {
    'gt-skills.json': (GT+'skills.f2ab2c39.json', 'f2ab2c3918773f64cc943e5a62328560b38f6102947195f490a28314f5b54b9b'),
    'gt-character-cards.json': (GT+'character-cards.d03a4582.json','d03a4582ece2b073b20f56127f9187dd14fc39b55773d5e22f61149f1916a1fd'),
    'skill_data.txt': (MEE+'skill_data.txt','1a34554cb4af1a05d5528559d49bd00361a144249763b962068cb2db30017f06'),
    'all_skill_info.txt': (MEE+'all_skill_info.txt','423be2f668509b7e010a0e0e62d18e5a51fa22a56bd1408f248d5774c62df86d'),
    'alpha-jp/skill_meta.json': (ALPHA+'376111657974ccbd1e1a245fdd4c57e825a73ad4/skill_meta.json','8570769ffd2513c608a22bbfbef70072837d4c6a4ab28ed5a7292cb58d0d9bd7'),
    'alpha-jp/umas.json': (ALPHA+'376111657974ccbd1e1a245fdd4c57e825a73ad4/umas.json','21e5da08fd51a242a6992b2f1aa2cdf2e323cdcb6741dcfbb683c883e22341c5'),
}
load = lambda p: json.loads(p.read_bytes())
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('inputs', type=Path)
base = parser.parse_args().inputs
for name, (_, sha) in INPUTS.items():
    assert hashlib.sha256((base/name).read_bytes()).hexdigest()==sha, f'Review changed {name} before importing.'
archived = load(ROOT/'simulation/field_jp_data.json')['skills']
balance = load(ROOT/'simulation/jp_balance_data.json')['skills']
vendor = ROOT/'third_party/umalator'
meta = load(base/'alpha-jp/skill_meta.json')
outfits = load(base/'alpha-jp/umas.json')
skill_list = load(base/'gt-skills.json')
skills = {str(v['id']): v for r in skill_list for v in (r, r.get('gene_version')) if v}
measured = {v['id']:v for v in load(base/'skill_data.txt')}
blocks = (base/'all_skill_info.txt').read_text(encoding='utf8').strip().split('\n\n')
# The author's two files use the same display ordering. The simulator subset
# omits some effects. Match name + monotonic order and check overlapping points.
points = {}
index = 0
for i, entry in measured.items():
    while blocks[index].splitlines()[0]!=entry['name']:
        index+=1
    points[i] = int(re.search(r'評価点(-?\d+)',blocks[index]).group(1))
    index+=1
    if i in meta:
        assert points[i]==meta[i]['score'], (i,'score')
assert index == len(blocks)

def expr(branches):
    return '@'.join('&'.join(c['type']+c['operator']+str(c['value']) for c in branch) for branch in branches)

def definition(row):
    alts = []
    for g in row['condition_groups']:
        effects=[]
        for e in g['effects']:
            effect={'type':e['type'],'target':e.get('target',1),'modifier':e['value']}
            for dst,src in [('scaling','value_scale'),('targetValue','target_details'),('additionalActivate','additional_activation')]:
                if src in e: effect[dst]=e[src]
            effects.append(effect)
        alt={'baseDuration':g['base_time'],'precondition':g.get('precondition',''),'condition':g['condition'],'effects':effects}
        if 'time_scale' in g: alt['durationScaling']=g['time_scale']
        alts.append(alt)
    return {'rarity':row['rarity'],'wisdomCheck':row['activation'],'alternatives':alts}

# GameTora displays the strongest inherited version under the native entry.
# Three ordinary inherited versions also exist in the other source.
for i in sorted(set(measured)-set(skills)):
    s=measured[i]
    assert s['rarity']=='inherit'
    skill_groups=[]
    for alt in s['invokes']:
        effects=[{'type':{'targetSpeed':27,'acceleration':31,'speedWithDecel':22}[e['type']],'value':e['value']} for e in alt['effects']]
        skill_groups.append({'condition':expr(alt['conditions']),'precondition':expr(alt.get('preConditions',[])),
                             'base_time':round(alt['duration']*10000),'effects':effects})
    skills[i]={'id':int(i),'rarity':1,'activation':s.get('activateLot',1),'condition_groups':skill_groups,
               'jpname':s['name'],'iconid':meta[i]['iconId'] if i in meta else 20011}
# Derive the family group from the parent skill. The display-order field only
# affects sorting. Rating and activation code use separate master facts.
def family(i,row):
    if row['rarity']!=6:return None
    if 'pre_evo' in row:
        pre=row['pre_evo']
        return [str(pre['old']),str(pre.get('card_id',''))]
    assert row.get('inherited'), i
    return ['9'+str(row['parent_skills'][0])[1:],'']

def grade(i,r):
    # The Japanese text publishes aptitude restrictions inside full-width tags.
    desc=measured[i]['info'][0]
    tags=' '.join(re.findall('＜([^＞]+)＞',desc))
    return {'points':points[i],'group':str(measured[i]['group']),'rarity':r['rarity'],
            'style':any(s in tags for s in ['逃げ','先行','差し','追込']),
            'distance':any(s in tags for s in ['短距離','マイル','中距離','長距離'])}

def normalized(d):
    v=copy.deepcopy(d)
    for alt in v['alternatives']:
        alt.setdefault('precondition','')
        if alt.get('durationScaling') in (0,1):alt.pop('durationScaling')
        for e in alt['effects']:
            if e.get('scaling') in (0,1):e.pop('scaling')
            if not e.get('targetValue'):e.pop('targetValue',None)
    return v

out,excluded={},{}
for i,r in skills.items():
    if i in balance:continue
    # The public reference includes limited event effects, opponent skills and
    # hidden race-state records. Only a sourced acquisition path (or the
    # withheld ordinary inherited rows above) qualifies for a new build entry.
    acquisition=('cost','pre_evo','parent_skills','char','sce_e','char_e','sup_hint','sup_e')
    if i not in archived and i not in ('901351','901411') and not any(r.get(k) for k in acquisition):
        excluded[i]='Event, opponent or hidden record without a trained-build acquisition path.'
        continue
    if i not in measured:
        if i not in archived: excluded[i]='Outside independent race-skill extract.'
        continue
    m=measured[i]
    d=definition(r)
    # These older records have independently reviewed target and Career data.
    # Preserve existing behavior unless both sources confirm changed definitions.
    if i in archived and archived[i]['verified']:
        if normalized(archived[i]['effective'])==normalized(d):continue
        if any('Career value rule' in note for note in archived[i]['notes']):continue
    def matching(i,g):
        return (g['condition']==expr(i['conditions']) and g.get('precondition','')==expr(i.get('preConditions',[]))
                and [e['value'] for e in g['effects']]==[e['value'] for e in i['effects']])
    if (len(d['alternatives'])!=len(m['invokes']) or r['activation']!=m.get('activateLot',1)
            or not all(matching(me,g) for me,g in zip(m['invokes'],r['condition_groups']))):
        if i not in archived or not archived[i]['verified']:excluded[i]='Source definitions or stage counts differ.'
        continue
    cds=[q.get('cd',500) for q in m['invokes']]
    for ii,(q,g) in enumerate(zip(m['invokes'],r['condition_groups'])):
        if 'cd' in g: assert g['cd']/10000==cds[ii], (i,'cooldown')
        assert round(q.get('duration',0)*10000)==max(0,g['base_time']) or (g['base_time']==-1 and q.get('duration')==1000), (i,'duration')
    raw=copy.deepcopy(d)
    for alt in raw['alternatives']:
        for e in alt['effects']:
            e.pop('targetValue',None);e.pop('additionalActivate',None)
    record={'definition':raw,'effective':d,'cooldowns':cds}
    if i not in archived or not archived[i]['verified']:
        record['rating']=grade(i,r)
    if i not in archived:
        record['names']=list(dict.fromkeys(s for s in [m['name'],r.get('name_en') or r.get('enname')] if s))
        ev=family(i,r)
        if ev: record['evolution']=ev
        record['meta']=meta.get(i) or {'baseCost':r.get('cost',0),'groupId':str(m['group']),'order':0,
              'score':points[i],'iconId':str(r.get('iconid') or 0)}
        # All inherited rarities use their own family, distinct from native uniques.
        if i.startswith('9') and i not in meta: record['meta']['groupId']='9'+str(m['group'])[1:]
    out[i]=record
# Only release rows with actual live trigger and effect implementations. Print
# all other new IDs and the precise reason so a future engine revision can add them.
script=r"""
import fs from 'node:fs';
import {inspectFieldSkillDefinition} from './simulation/field_support.mjs';
const file=fs.readFileSync('third_party/umalator/uma-skill-tools/ActivationConditions.ts','utf8');
const known=new Set([...file.split('export const Conditions:')[1].matchAll(/^\t([a-zA-Z_]\w*):/gm)].map(m=>m[1]));
const rows=JSON.parse(fs.readFileSync(0,'utf8'));
const errors=Object.fromEntries(Object.entries(rows).map(([id,r])=>[id,inspectFieldSkillDefinition(r.effective,known,'jp').errors]).filter(([id,e])=>e.length));
process.stdout.write(JSON.stringify(errors));
"""
checks=json.loads(subprocess.run(['node','--input-type=module','-e',script],input=json.dumps(out),text=True,
                                 stdout=subprocess.PIPE,check=True,cwd=ROOT).stdout)
for i,errors in checks.items():
    del out[i]
    if i not in archived or not archived[i]['verified']:excluded[i]=' '.join(errors)
ids=set(archived)|set(balance)|set(out)
for i in list(out):
    evo=out[i].get('evolution')
    if evo and evo[0] not in ids:
        excluded[i]='Evolution parent has a pending race rule.';del out[i]
cards=load(base/'gt-character-cards.json')
existing=load(vendor/'umas.json')
new_cards={}
for c in cards:
    cid,oid=str(c['char_id']),str(c['card_id'])
    if oid in existing.get(cid,{}).get('outfits',{}):continue
    native=c['skills_unique'][-1]
    if str(native) not in ids or str(native) in excluded:continue
    entry=new_cards.setdefault(cid,{'name':[c['name_jp'],c['name_en']],'outfits':{}})
    if oid in outfits.get(cid,{}).get('outfits',{}):
        o=copy.deepcopy(outfits[cid]['outfits'][oid])
    else:
        # The source's ordering is surfaces, distances, styles. Our core
        # stores distances, styles, surfaces. An unprovided preferred style
        # defaults to the first highest style aptitude for the editor.
        ap=['GFEDCBAS'.index(x)+1 for x in c['aptitude']]
        o={'aptitudes':ap[2:]+ap[:2],'strategy':1+ap[6:].index(max(ap[6:])),
           'rarity':c['rarity'],'epithet':c['title_jp'],'awakenings':[]}
    o['awakenings']=list(dict.fromkeys(map(str,c['skills_innate']+c['skills_awakening'])))
    entry['outfits'][oid]=o
payload={'reviewed_on':'2026-12-05','sources':{name:dict(url=url,sha256=sha) for name,(url,sha) in INPUTS.items()},
         'skills':out,'outfits':new_cards,'deferred':excluded}
target=ROOT/'simulation/jp_december_data.json'
target.write_text(json.dumps(payload,separators=(',',':'),ensure_ascii=False)+'\n',encoding='utf8')
print(f'{len(out)} reviewed rows, {len(out.keys()-archived.keys())} additional skills, {sum(len(c["outfits"]) for c in new_cards.values())} additional outfits, {len(excluded)} deferred.')
print('Remaining archived cooldown gaps:',[k for k,v in archived.items() if not v['verified'] and k not in out])
