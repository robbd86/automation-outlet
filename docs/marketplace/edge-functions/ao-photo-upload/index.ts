import jpeg from "npm:jpeg-js@0.4.4";
const url="https://hsitmryzukpldqenfhcu.supabase.co",max=2097152,dim=1200;
const uuid=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
Deno.serve(async(req)=>{
 const origin=req.headers.get("origin")||"", allowed=/^https:\/\/ao-marketplace-preview-[a-z0-9-]+\.vercel\.app$/.test(origin);
 const headers={"Content-Type":"application/json","Cache-Control":"no-store","Vary":"Origin",...(allowed?{"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS"}:{})};
 const send=(status:number,message:string)=>new Response(JSON.stringify({message}),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:allowed?204:403,headers});
 if(req.method!=="POST"||!allowed)return send(403,"Unavailable");
 const auth=req.headers.get("authorization")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"",anon=Deno.env.get("SUPABASE_ANON_KEY")||"";
 if(Deno.env.get("SUPABASE_URL")!==url||!key||!anon)return send(503,"Upload unavailable");
 if(!/^Bearer [^ ]+$/.test(auth))return send(401,"Sign in required");
 const u=new URL(req.url),target=u.searchParams.get("listing")||"",slot=Number(u.searchParams.get("slot"));
 if(!uuid.test(target)||!Number.isInteger(slot)||slot<1||slot>8||req.headers.get("content-type")!=="image/jpeg")return send(400,"Invalid upload");
 const len=Number(req.headers.get("content-length")||"0");if(len>max)return send(413,"Image too large");
 const rpc=async(name:string,body:object)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json","Content-Profile":"marketplace"},body:JSON.stringify(body),signal:AbortSignal.timeout(12000)});
 let lease="",writeStarted=false;
 const finish=async(outcome:string)=>{const r=await rpc("finish_photo_upload",{lease,outcome});if(!r.ok)throw Error("Reservation unavailable")};
 try{
 const userRes=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth},signal:AbortSignal.timeout(10000)});if(!userRes.ok)return send(401,"Sign in required");
 const user=await userRes.json();if(!uuid.test(user.id)||!user.email_confirmed_at||user.is_anonymous)return send(403,"Verified account required");
 const reserved=await rpc("reserve_photo_upload",{owner_id:user.id,target,photo_slot:slot});if(!reserved.ok)return send(409,"Draft or photo slot unavailable, or upload limit reached");
 lease=await reserved.json();if(!uuid.test(lease))return send(503,"Upload unavailable");
 const reader=req.body?.getReader();if(!reader){await finish("rejected");return send(400,"Missing image");}
 const chunks:Uint8Array[]=[];let n=0;for(;;){const {done,value}=await reader.read();if(done)break;n+=value.length;if(n>max){await reader.cancel();await finish("rejected");return send(413,"Image too large");}chunks.push(value);}
 const input=new Uint8Array(n);let pos=0;for(const chunk of chunks){input.set(chunk,pos);pos+=chunk.length}
 let output:Uint8Array;
 try{
 if(n<4||input[0]!==255||input[1]!==216||input[n-2]!==255||input[n-1]!==217)throw Error("Invalid JPEG");
 const raw=jpeg.decode(input,{useTArray:true,formatAsRGBA:true,tolerantDecoding:false,maxResolutionInMP:1.44,maxMemoryUsageInMB:64});
 if(raw.width<1||raw.height<1||raw.width>dim||raw.height>dim)throw Error("Invalid dimensions");
 // Re-encode pixel data only; no EXIF, comments, ICC or original metadata copied.
 output=jpeg.encode({width:raw.width,height:raw.height,data:raw.data},82).data;
 if(output.length>max)throw Error("Encoded image too large");
 }catch{await finish("rejected");return send(422,"Invalid or oversized JPEG");}
 writeStarted=true;
 const stored=await fetch(url+"/storage/v1/object/ao-listing-photos/"+user.id+"/"+target.toLowerCase()+"/"+slot+".jpg",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"image/jpeg","Cache-Control":"no-store","x-upsert":"false"},body:output,signal:AbortSignal.timeout(20000)});
 if(!stored.ok){if(stored.status<500){await finish("rejected");return send(409,"Photo could not be stored");}return send(503,"Upload state uncertain; contact administrator");}
 await finish("stored");return send(200,"Photo validated and stored");
 }catch{if(lease&&!writeStarted){try{await finish("rejected")}catch{}}return send(503,"Upload unavailable; contact administrator if draft remains locked");}
});