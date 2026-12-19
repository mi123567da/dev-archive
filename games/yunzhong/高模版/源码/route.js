export const spots=[
 {name:'渡云钟',area:'渡云台',x:-4.7,z:41,poem:'云开一线，山门初见。',note:164.81},
 {name:'松涛钟',area:'听松院',x:11.5,z:2,poem:'松风穿廊，群峰相应。',note:220},
 {name:'日照钟',area:'照心阶',x:-10.7,z:-31,poem:'三声合鸣，山门已开。',note:277.18},
 {name:'金莲',area:'望佛台',x:0,z:-70,poem:'万籁归于一心。',note:329.63}];
export const ROUTE={start:[0,53],height:1.78,walk:5.55,run:10.4,guide:8.4,interact:3.45};
export function terrain(z){
 if(z>35)return 5.8;
 if(z>=12)return 5.8+3.8*(35-z)/23;
 if(z>=-9)return 9.6;
 if(z>=-23)return 9.6+6*(-9-z)/14;
 if(z>=-41)return 15.6;
 if(z>=-62)return 15.6+3*(-41-z)/21;
 return 18.6
}
export function bounds(z){
 return z>=35?8.65:z>12?2.87:z>=-9?16:z>-23?4.46:z>=-41?15.4:z>-62?3.46:12.3
}
export function region(z){
 return z>=35?'渡云台':z>12?'悬云桥':z>=-9?'听松院':z>-23?'登天阶':z>=-41?'照心阶':z>-62?'金霞桥':'望佛台'
}

// Walkable mask shared by keyboard movement and auto guidance.
export function valid(x,z,open,obstacles){
 if(z>57.32||z< -77.38||Math.abs(x)>bounds(z))return false;
 if(!open&&z< -39.47)return false;
 if(z< -39.47&&z> -44.4&&Math.abs(x)>2.55)return false;
 for(const [bx,bz,r] of obstacles)if((x-bx)**2+(z-bz)**2<r*r)return false;
 return true;
}
export function navPath(x,z,i,obstacles){
 const target=[[-4.3,44],[10.6,4.9],[-9.9,-28.1],[0,-67]][i];
 if(!target)return [];
 const allowed=(x,z)=>valid(x,z,i>=3,obstacles);
 function line(a,b){
  const parts=Math.ceil(Math.hypot(a[0]-b[0],a[1]-b[1])/.11);
  for(let k=1;k<=parts;k++)if(!allowed(a[0]+(b[0]-a[0])*k/parts,a[1]+(b[1]-a[1])*k/parts))return false;
  return true
 }
 const origin=[x,z];
 const simple=[origin,[0,z],[0,target[1]],target];
 if(simple.every((a,j)=>!j||line(simple[j-1],a)))return simplify(simple);
 function simplify(a){
  let out=[],j=0;
  while(j<a.length-1){let k=a.length-1;while(k>j+1&&!line(a[j],a[k]))k--;out.push(a[k]);j=k}
  return out
 }
 // Fallback search for a player behind the bell, a gate column or the lotus.
 const q=[origin],prev=[-1],seen=new Set();
 for(let j=0;j<q.length&&j<24500;j++){
  const a=q[j];
  if(Math.hypot(target[0]-a[0],target[1]-a[1])<3&&line(a,target)){
   let path=[target];for(let n=j;n!==-1;n=prev[n])path.push(q[n]);return simplify(path.reverse())
  }
  for(let [dx,dz] of [[0,-1],[0,1],[1,0],[-1,0],[1,1],[1,-1],[-1,-1],[-1,1]]){
   let u=Math.round(a[0]*2)+dx,v=Math.round(a[1]*2)+dz,k=(v+160)*75+u+37;
   if(seen.has(k)||!allowed(u*.5,v*.5))continue;
   if(!line(a,[u*.5,v*.5]))continue;
   seen.add(k);q.push([u*.5,v*.5]);prev.push(j);
  }
 }
 return []
}
