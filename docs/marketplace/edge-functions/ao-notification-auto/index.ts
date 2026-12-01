const project='https://hsitmryzukpldqenfhcu.supabase.co';
Deno.serve(async(req:Request)=>{
 const out=(status:number,body:object)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 if(req.method!=='POST')return out(405,{error:'Method not allowed'});
 const token=req.headers.get('x-ao-scheduler-token')||'',service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
 if(token.length!==64||!/^[0-9a-f]+$/.test(token)||Deno.env.get('SUPABASE_URL')!==project||!service)return out(403,{error:'Not authorised'});
 const rpc=async(name:string,body:object)=>fetch(project+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json','Content-Profile':'marketplace','Accept-Profile':'marketplace'},body:JSON.stringify(body),signal:AbortSignal.timeout(8000)});
 try{
 const authorised=await rpc('auto_token_valid',{token});if(!authorised.ok||await authorised.json()!==true)return out(403,{error:'Not authorised'});
 const key=(Deno.env.get('AO_RESEND_TEST_KEY')||'').trim(),from=(Deno.env.get('AO_EMAIL_FROM')||'').trim(),allow=(Deno.env.get('AO_EMAIL_TEST_ALLOWLIST')||'').split(',').map(s=>s.trim().toLowerCase()).filter(Boolean);
 if(Deno.env.get('AO_EMAIL_TEST_ENABLED')?.trim()!=='true'||!key.startsWith('re_')||from!=='marketplace@automation-outlet.co.uk'||allow.length<1||allow.length>2||allow.some(s=>!/^\S+@\S+\.\S+$/.test(s)))return out(503,{error:'Internal email configuration disabled or incomplete'});
 const pending=await rpc('auto_pending',{allowed_emails:allow});if(!pending.ok)return out(500,{error:'Queue unavailable'});
 const rows=await pending.json();let accepted=0,failed=0,skipped=0,uncertain=0;
 for(const row of rows.slice(0,3)){
 const target=row.notification_id;
 const claim=await rpc('claim_notification_test',{target,allowed_emails:allow});if(!claim.ok){skipped++;continue}
 const [n]=await claim.json();
 if(!n||!allow.includes(n.recipient_email.toLowerCase())){uncertain++;continue}
 let result='uncertain',provider=null;
 try{
 const response=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'ao-internal-'+target},body:JSON.stringify({from:'AO Marketplace <'+from+'>',to:[n.recipient_email],subject:n.subject_line,text:n.body_text+'\n\nInternal test only. No action required.\nAutomation Outlet Marketplace'}),signal:AbortSignal.timeout(8000)});
 if(response.ok){const data=await response.json();if(typeof data.id==='string'){result='accepted';provider=data.id}}else if(response.status<500)result='failed';
 }catch{/* ambiguous results require manual review; do not resend */}
 const finish=await rpc('finish_notification_test',{target,result_status:result,provider});if(!finish.ok){uncertain++;continue}
 if(result==='accepted')accepted++;else if(result==='failed')failed++;else uncertain++;
 }
 return out(200,{accepted,failed,skipped,uncertain});
 }catch{return out(500,{error:'Worker request failed; no automatic retry of claimed mail'})}
});