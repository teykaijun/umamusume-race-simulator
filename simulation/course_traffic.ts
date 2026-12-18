import data from './course_traffic_data.json';

type TrafficCourse={firstMove:number, automatic:boolean, initialWidth:number, widths:number[][], metric:Float64Array};
const cache=new Map<string,TrafficCourse>();
const alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

// QuickJS and the offline Node test harness both support typed arrays. Decode
// only the course being raced, once per VM. Each row stores changes to five
// local distance coefficients. Unchanged segments inherit the preceding row.
export function trafficCourse(id:string):TrafficCourse|undefined {
  if(cache.has(id))return cache.get(id);
  const source=(data.courses as any)[id];
  if(!source)return undefined;
  const bytes:number[]=[];
  let bits=0,buffer=0;
  for(const char of source.segments){
    if(char==='=')break;
    const value=alphabet.indexOf(char);
    if(value<0)throw Error('Invalid course travel data');
    buffer=(buffer<<6)|value;bits+=6;
    if(bits>=8){bits-=8;bytes.push((buffer>>bits)&255);}
  }
  let at=0;
  function delta(){
    let value=0,shift=0,byte:number;
    do{
      if(at>=bytes.length||shift>28)throw Error('Incomplete course travel data');
      byte=bytes[at++];value+=(byte&127)*2**shift;shift+=7;
    }while(byte&128);
    return value%2===0?value/2:-(value+1)/2;
  }
  const metric=new Float64Array(5000),coefficients=[0,0,0,0,0];
  let index=-1;
  function fill(start:number,end:number){
    for(let i=start;i<end;i++)for(let k=0;k<5;k++)metric[5*i+k]=coefficients[k]/data.precision;
  }
  while(at<bytes.length){
    const next=index+delta();
    if(next<=index||next>=1000||(index===-1&&next!==0))throw Error('Invalid course travel segment');
    fill(Math.max(0,index),next);index=next;
    for(let k=0;k<5;k++)coefficients[k]+=delta();
  }
  fill(index,1000);
  const course={firstMove:source.firstMove,automatic:source.automatic,initialWidth:source.initialWidth,widths:source.widths,metric};
  cache.set(id,course);return course;
}

export function laneLimit(course:TrafficCourse,position:number){
  let width=course.initialWidth;
  for(const [start,next] of course.widths){
    if(position<start)break;
    width=next;
  }
  return width/10000;
}

/** Approximate the previous tick's horizontal chord in local track coordinates.
 * Longitudinal speed is a physical travel budget. Moving out on a bend or
 * crossing lanes can spend part of it without gaining the same course distance.
 * Split across metric boundaries so a straight/turn transition is continuous. */
export function courseTravel(metric:Float64Array,length:number,previous:number,previousLane:number,
  position:number,lane:number,budget:number):number {
  const gain=position-previous,side=lane-previousLane;
  if(budget<=0||(gain<=0&&side===0))return budget;
  const step=length/1000;
  let index=Math.min(999,Math.max(0,Math.floor(previous/step))),fraction=0,along=0,across=0;
  while(fraction<1){
    const end=gain>0&&index<999?Math.min(1,((index+1)*step-previous)/gain):1;
    const share=end-fraction,midLane=previousLane+(fraction+end)*.5*side,k=index*5;
    along+=share*(gain*(metric[k]+midLane*metric[k+1])+side*metric[k+3]);
    across+=share*(gain*midLane*metric[k+2]+side*metric[k+4]);
    fraction=end;index++;
  }
  const cost=Math.sqrt(along*along+across*across);
  return cost>budget?budget*(budget/cost):budget;
}
