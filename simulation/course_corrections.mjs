/** Correct a pinned course export error without modifying the original vendor.
 * The raw asset identifies ordinary corners1–4 and a special event90. The
 * exporter discarded that identifier and appended event90 as a fifth corner.
 * Source: TheCing/uma-tools@5ce95905, umalator-global/courseeventparams/10613.json
 * Git blob d2bb871c2f20a2351c79c9aeec4200696c114a0a
 * SHA256 00cb11049439e06afa4ebe54f45bb73ff4d96c836e56bb9ed4208c1da8bc9a00
 * JRA confirms the Tokyo dirt home stretch is501.6m, not a bend at the finish:
 * https://www.jra.go.jp/facilities/race/tokyo/course/index.html
 */
const tokyoCorners=[{length:250,start:500},{length:250,start:750},{length:225,start:1450},{length:225,start:1675}];
export function reviewedCourse(id,course) {
  if(String(id)!=='10613')return course;
  if(course.distance!==2400||course.raceTrackId!==10006||course.surface!==2)throw new Error('Tokyo dirt course correction needs review: identity changed.');
  const same=(a,b)=>a?.length===b.length&&a.every((x,i)=>x.start===b[i].start&&x.length===b[i].length);
  if(same(course.corners,tokyoCorners))return course;
  if(!same(course.corners,[...tokyoCorners,{length:500,start:2348}])||!course.straights.some(s=>s.start===1900&&s.end===2400))
    throw new Error('Tokyo dirt course correction needs review: source sections changed.');
  return {...course,corners:course.corners.slice(0,4)};
}
export function reviewedCourses(courses) {
  return Object.fromEntries(Object.entries(courses).map(([id,course])=>[id,reviewedCourse(id,course)]));
}
export function courseWarnings(course) {
  const overlaps=[];
  for(const bend of course.corners)for(const straight of course.straights) {
    const start=Math.max(bend.start,straight.start,0),end=Math.min(bend.start+bend.length,straight.end,course.distance);
    if(end-start>.01)overlaps.push(`${start.toFixed(2)}–${end.toFixed(2)} m`);
  }
  return overlaps.length?[`Course data conflict: corner and straight overlap at ${overlaps.join(', ')}. Skill timing in these sections is not verified. The replay follows the corner record; original calculation records are retained.`]:[];
}
