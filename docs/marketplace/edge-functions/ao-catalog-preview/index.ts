const project='https://hsitmryzukpldqenfhcu.supabase.co';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
Deno.serve(async(req:Request)=>{
 const out=(status:number,body:object)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store','X-Robots-Tag':'noindex, nofollow, noarchive'}});
 const token=req.headers.get('x-ao-catalog-token')||'',service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
 if(req.method!=='POST'||!/^[a-f0-9]{64}$/.test(token)||!service||Deno.env.get('SUPABASE_URL')!==project)return out(403,{error:'Not authorised'});
 try{
 const input=await req.json();const {kind,target=null,slot=null}=input;
 if(!['index','listing','wanted','photo'].includes(kind)||(kind!=='index'&&!uuid.test(target))||(kind==='photo'&&(!Number.isInteger(slot)||slot<1||slot>8)))return out(400,{error:'Invalid request'});
 const r=await fetch(project+'/rest/v1/rpc/catalog_preview',{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json','Content-Profile':'marketplace','Accept-Profile':'marketplace'},body:JSON.stringify({token,kind,target,slot}),signal:AbortSignal.timeout(8000)});
 if(!r.ok)return out(r.status===401||r.status===403?403:503,{error:'Catalogue unavailable'});
 const data=await r.json();if(data===null)return out(404,{error:'Not found'});
 if(kind!=='photo')return out(200,data);
 if(typeof data!=='string'||!new RegExp('^[0-9a-f-]{36}/'+target+'/'+slot+'\\.jpg$','i').test(data))return out(404,{error:'Not found'});
 const photo=await fetch(project+'/storage/v1/object/authenticated/ao-listing-photos/'+data,{headers:{apikey:service,Authorization:'Bearer '+service},signal:AbortSignal.timeout(8000)});
 if(!photo.ok)return out(photo.status===404?404:503,{error:'Photo unavailable'});
 const bytes=await photo.arrayBuffer(),view=new Uint8Array(bytes);if(view.length>2097152||view[0]!==255||view[1]!==216)return out(404,{error:'Photo unavailable'});
 return new Response(bytes,{headers:{'Content-Type':'image/jpeg','Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow, noarchive'}});
 }catch{return out(503,{error:'Catalogue unavailable'})}
});