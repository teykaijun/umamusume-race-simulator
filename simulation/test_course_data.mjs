import assert from 'node:assert/strict';
import fs from 'node:fs';
import {reviewedCourse,reviewedCourses,courseWarnings} from './course_corrections.mjs';
let checks=0;
function check(value,message){assert.ok(value,message);checks++;}
for(const region of ['global','jp']) {
 const raw=JSON.parse(fs.readFileSync(new URL(region==='global'?'../third_party/umalator/umalator-global/course_data.json':'../third_party/umalator/uma-skill-tools/data/course_data.json',import.meta.url)));
 const before=JSON.stringify(raw),fixed=reviewedCourses(raw);
 check(raw['10613'].corners.length===5,'Control reproduces special-event90 export defect');
 check(fixed['10613'].corners.length===4,'Only the four numbered race corners remain');
 assert.deepEqual(fixed['10613'].corners.at(-1),{length:225,start:1675});checks++;
 check(fixed['10613'].straights.at(-1).start===1900,'The500m home straight remains intact');
 check(courseWarnings(fixed['10613']).length===0,'Corrected Tokyo sections no longer contradict one another');
 check(courseWarnings(fixed['11102']).length===1,'Ooi source overlaps remain explicitly flagged, not silently invented');
 check(JSON.stringify(raw)===before,'Original pinned data is untouched');
 for(const id in raw)if(id!=='10613'){assert.deepEqual(fixed[id],raw[id]);checks++;}
 const wrong=structuredClone(raw['10613']);wrong.corners.at(-1).start=2349;
 assert.throws(()=>reviewedCourse('10613',wrong),/needs review/);checks++;
 assert.deepEqual(reviewedCourse('10613',fixed['10613']),fixed['10613']);checks++;
}
console.log(`PASS: ${checks} reviewed course data checks`);
