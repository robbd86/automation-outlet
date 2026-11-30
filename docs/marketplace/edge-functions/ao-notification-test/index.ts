const project='https://hsitmryzukpldqenfhcu.supabase.co';
const preview=/^https:\/\/ao-marketplace-preview-[a-z0-9-]+\.vercel\.app$/;
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get('origin')||'';
 const cors=preview.test(origin)?{'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS','Vary':'Origin'}:{};
 const out=(status:number,body:object)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json','Cache-Control':'no-store'}});
 if(req.method==='OPTIONS')return out(preview.test(origin)?200:403,{});
 if(req.method!=='POST'||!preview.test(origin))return out(403,{error:'Protected preview only'});
 const auth=req.headers.get('authorization')||'',anon=Deno.env.get('SUPABASE_ANON_KEY')||'',service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
 if(Deno.env.get('SUPABASE_URL')!==project||!auth.startsWith('Bearer ')||!anon||!service)return out(403,{error:'Not authorised'});
 const rpc=async(name:string,body:object,key:string,authorization:string)=>fetch(project+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:key,Authorization:authorization,'Content-Type':'application/json','Content-Profile':'marketplace','Accept-Profile':'marketplace'},body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
 try{
 const who=await fetch(project+'/auth/v1/user',{headers:{apikey:anon,Authorization:auth},signal:AbortSignal.timeout(10000)});
 if(!who.ok)return out(403,{error:'Not authorised'});
 const admin=await rpc('admin_access',{},anon,auth);if(!admin.ok||await admin.json()!==true)return out(403,{error:'Admin access required'});
 const apiKey=(Deno.env.get('AO_RESEND_TEST_KEY')||'').trim(),from=(Deno.env.get('AO_EMAIL_FROM')||'').trim(),allow=(Deno.env.get('AO_EMAIL_TEST_ALLOWLIST')||'').split(',').map(s=>s.trim().toLowerCase()).filter(Boolean);
 const problems:string[]=[];
 if(Deno.env.get('AO_EMAIL_TEST_ENABLED')?.trim()!=='true')problems.push('AO_EMAIL_TEST_ENABLED must be true');
 if(!apiKey.trim().startsWith('re_'))problems.push('AO_RESEND_TEST_KEY is missing or not a Resend key');
 if(from.trim()!=='marketplace@automation-outlet.co.uk')problems.push('AO_EMAIL_FROM must match the approved sender');
 if(allow.length<1||allow.length>2||allow.some(s=>!/^\S+@\S+\.\S+$/.test(s)))problems.push('AO_EMAIL_TEST_ALLOWLIST must contain one or two comma-separated email addresses');
 if(problems.length)return out(503,{error:'Configuration: '+problems.join('; ')});

 const input=await req.json();const target=input?.notification_id;if(typeof target!=='string'||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(target)))return out(400,{error:'Select one notification'});
 const srv='Bearer '+service;const claim=await rpc('claim_notification_test',{target,allowed_emails:allow},service,srv);if(!claim.ok)return out(409,{error:'Notification not eligible, already attempted or test limit reached'});
 const [n]=await claim.json();if(!n||!allow.includes(n.recipient_email.toLowerCase()))return out(500,{error:'Recipient guard rejected claim'});
 let result='uncertain',provider=null;
 try{
 const response=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+apiKey,'Content-Type':'application/json','Idempotency-Key':'ao-internal-'+target},body:JSON.stringify({from:'AO Marketplace <'+from+'>',to:[n.recipient_email],subject:n.subject_line,text:n.body_text+'\n\nInternal test only. No action required.'}),signal:AbortSignal.timeout(10000)});
 if(response.ok){const data=await response.json();if(typeof data.id==='string'){result='accepted';provider=data.id}}else if(response.status<500)result='failed';
 }catch{/* unknown provider result; never automatically retry */}
 const finish=await rpc('finish_notification_test',{target,result_status:result,provider},service,srv);if(!finish.ok)return out(500,{error:'Delivery result could not be recorded. Do not retry this notification.'});
 return out(result==='accepted'?200:502,{status:result,message:result==='accepted'?'Accepted by Resend; check inbox and delivery logs.':'Test send not confirmed; inspect provider logs before another test.'});
 }catch{return out(500,{error:'Request failed. No automatic retry.'})}
});