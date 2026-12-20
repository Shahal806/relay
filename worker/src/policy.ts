export function admit(roles:string[],role:string,start:number,now:number){
 return now-start<300000 && (role==='host' ? roles.length===0 :
 role==='guest' && roles.length===1 && roles[0]==='host')
}
export function limit(count:number,max:number){return count<max}
export function parse(raw:string){
 if(raw.length>65536)return null
 try{
 const {type,sdp,candidate,mid,index,generation=0}=JSON.parse(raw)
 if(generation!==0&&generation!==1)return null
 const route=generation===1?{generation:1}:{}
 if((type==='offer'||type==='answer')&&typeof sdp==='string')return {type,sdp,...route}
 if(type==='ice'&&typeof candidate==='string'&&candidate.length<4096&&
 (mid===null||typeof mid==='string')&&Number.isInteger(index))return {type,candidate,mid,index,...route}
 if(type==='retry'||type==='turn'||type==='ready')return {type,...route}
 }catch{}
 return null
}
export async function credentials(key:string|undefined,room:string,ip:string,request:typeof fetch=fetch){
 if(!key)return []
 try {
 const res=await request('https://turnix.io/api/v1/credentials/ice',{
 method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','X-TURN-CLIENT-IP':ip},
 body:JSON.stringify({ttl:3600,room}),signal:AbortSignal.timeout(10000)})
 if(!res.ok)return []
 const data=await res.json() as {iceServers?:RTCIceServerShape[]}
 return (data.iceServers??[]).map(({urls,username,credential})=>({urls,username,credential}))
 }catch{return []}
}
type RTCIceServerShape={urls:string[],username?:string,credential?:string}
