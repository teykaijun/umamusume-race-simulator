import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const destination=path.join(root,'builds/verification-v0.6.1');
const escape=value=>String(value).replace(/[&<>"']/g,char=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const titles={
 '01-tokyo-course.png':'Tokyo · 2,400 m',
 '02-corner-recovery.png':'Corner recovery · natural activation',
 '03-straightaway-speed.png':'Straightaway speed · natural activation',
 '04-shooting-star.png':'Shooting Star · natural overtake trigger',
 '05-activation-evidence.png':'Race review · recorded activation details',
 '06-niigata-straight-course.png':'Niigata · 1,000 m straight course',
 '07-niigata-race.png':'Niigata · race view',
 '08-nakayama-course.png':'Nakayama · 2,500 m',
 '09-nakayama-corner.png':'Nakayama · race view'
};
const layouts=['desktop','touch'];
const sections=layouts.map(layout=>{
 const manifest=JSON.parse(fs.readFileSync(path.join(destination,layout,'verification-capture-info.json'),'utf8'));
 if(manifest.races.some(r=>r.race_options.skill_wisdom_check!==true))throw new Error('Review requires normal Wit lottery in all races.');
 if(manifest.screenshots.length!==9)throw new Error('Review requires all nine captures.');
 return `<section id="${layout}"><h2>${layout==='desktop'?'Desktop · 1440 × 900':'Touch layout · 1280 × 720'}</h2><p>${layout==='touch'?'Touch interface captured in the Windows app; this is not an Android device capture.':'Native app captures with example builds.'} <a href="${layout}/verification-capture-info.json">Race settings and event evidence</a></p><div class="grid">${manifest.screenshots.map(shot=>{
  const context=shot.activation?.activation_context;
  const detail=context?`${Number(shot.activation.time).toFixed(2)} s · ${Number(context.distance).toFixed(1)} m · position ${context.rank} · ${shot.activation.runner}`:`Replay time ${Number(shot.time).toFixed(2)} s`;
  const rule=context?`<details><summary>Recorded trigger</summary><p><code>${escape(context.condition)}</code></p>${context.precondition?`<p>Earlier requirement: <code>${escape(context.precondition)}</code></p>`:''}<p>${context.forced_by?'Forced by '+escape(context.forced_by):'Normal trigger · no activation forced'}</p></details>`:'';
  return `<article><a class="image" href="${layout}/${shot.file}" target="_blank" rel="noopener"><img src="${layout}/${shot.file}" alt="${escape(titles[shot.file])}" loading="lazy"></a><div class="caption"><h3>${escape(titles[shot.file])}</h3><p>${escape(detail)}</p>${rule}</div></article>`;
 }).join('')}</div></section>`;
}).join('');
const html=`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Uma / Race Studio · verification review</title><style>
:root{color-scheme:dark;font:16px/1.5 system-ui,sans-serif;background:#101e24;color:#e9f1eb}*{box-sizing:border-box}body{margin:0}header,main,footer{max-width:1540px;margin:auto;padding:32px}header{padding-top:48px}h1{font-size:clamp(30px,4vw,52px);line-height:1.1;margin:12px 0 18px;letter-spacing:-1.5px}h2{margin:38px 0 4px;font-size:27px}h3{margin:0 0 8px;font-size:19px}p{margin:8px 0;color:#b9cbc9}a{color:#d3e78c}nav{display:flex;gap:12px;margin:22px 0 0}nav a{padding:10px 20px;border:1px solid #506969;border-radius:10px;text-decoration:none}.eyebrow{font-size:13px;letter-spacing:2px;color:#c5df7e}.note{padding:18px 22px;background:#193139;border:1px solid #36565d;border-radius:12px;max-width:1040px}.grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px;margin-top:22px}article{background:#183038;border:1px solid #34535a;border-radius:14px;overflow:hidden}img{width:100%;height:auto;display:block}.caption{padding:18px 20px}.caption p{font-size:14px}details{margin-top:12px;color:#c5df7e}code{overflow-wrap:anywhere;font-size:13px;color:#d4e6df}summary{cursor:pointer}footer{padding-top:0;font-size:14px}@media(max-width:800px){header,main,footer{padding:22px}.grid{grid-template-columns:1fr}}
</style><header><div class="eyebrow">UMA / RACE STUDIO · V0.6.1 VERIFICATION</div><h1>Skills and courses, in context.</h1><p>18 captures from three complete simulated races in each layout. Open any image for the full-resolution view.</p><div class="note"><strong>Normal Wit activation lottery is on.</strong><p>These examples use seed 24680 and learned Maestro, Straightaway Adept and inherited Shooting Star. Screenshots seek to recorded events; they do not force skills to activate. The event files include every runner's stats, skills and activation evidence.</p><p>Course sections and slopes follow reviewed source data. The 3D layout is a reconstruction, not official game scenery or a verified reproduction of every bend. Shared race interactions remain an approximation.</p></div><nav><a href="#desktop">Desktop</a><a href="#touch">Touch layout</a></nav></header><main>${sections}</main><footer><p>Captured from the application, not concept art. A passed check verifies the tested behavior; it does not establish complete parity with the proprietary game engine.</p></footer></html>`;
fs.writeFileSync(path.join(destination,'review.html'),html);
console.log('Wrote '+path.join(destination,'review.html'));
