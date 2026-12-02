import {randomBytes,createHash} from "node:crypto";
const base="app60WbULZ9PbuKQv",table="tblHBZoi0FQix1mtp",version="marketplace-launch-v1";
const endpoint="https://api.airtable.com/v0/"+base+"/"+table;
const home="https://www.automation-outlet.co.uk/";
const marketplaceUrl=home+"marketplace.html";
const hash=s=>createHash("sha256").update(s).digest("hex");
const interests=["Buying","Selling","Both"];
export function normaliseMarketplace(raw){const email=String(raw?.email||"").trim().toLowerCase();if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||email.length>200||/[\x00-\x1f\x7f]/.test(email)||!interests.includes(raw.interest)||raw.consent!==true)throw Error("Enter a valid email, interest and consent to receive marketplace updates.");return {email,interest:raw.interest};}
function json(res,status,body){res.setHeader("Cache-Control","no-store");return res.status(status).json(body)}
async function airtable(path="",options={}){const key=process.env.AIRTABLE_ACCESS_TOKEN;if(!key)throw Error("storage_not_configured");const r=await fetch(endpoint+path,{...options,headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},signal:AbortSignal.timeout(7000)});const data=await r.json();if(!r.ok)throw Error("storage_"+r.status);return data}
async function find(field,value){const q=new URLSearchParams({maxRecords:"1",filterByFormula:"{"+field+"}="+JSON.stringify(value)});const d=await airtable("?"+q);return d.records?.[0]||null}
async function patch(id,fields){return airtable("/"+encodeURIComponent(id),{method:"PATCH",body:JSON.stringify({fields})})}
async function sendConfirm(email,token){const key=process.env.RESEND_API_KEY;if(!key)throw Error("mail_not_configured");const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"ao-marketplace-"+hash(token)},body:JSON.stringify({from:"Automation Outlet <info@automation-outlet.co.uk>",to:[email],reply_to:"info@automation-outlet.co.uk",subject:"Confirm your Automation Outlet Marketplace early access",text:"Thank you for registering your interest in the Automation Outlet Marketplace. We're developing a dedicated place to buy, sell and discover surplus industrial automation equipment.\n\nConfirm your interest: "+marketplaceUrl+"#marketplace-confirm="+token+"\n\nWe'll email you about early access and launch updates once confirmed. No commitment. If you didn't request this, ignore the email.\n\nUnsubscribe: "+marketplaceUrl+"#marketplace-unsubscribe="+token+"\nPrivacy: "+home+"privacy.html\nAutomation Outlet"}),signal:AbortSignal.timeout(7000)});if(!r.ok)throw Error("email_"+r.status)}
export default async function marketplace(request,response){
 if(request.method!=="POST"){response.setHeader("Allow","POST");return json(response,405,{error:"Method not allowed"})}
 if(process.env.VERCEL_ENV==="preview")return json(response,503,{error:"Early-access registration is available on the live website."});
 const origin=request.headers?.origin;if(origin&& !["https://www.automation-outlet.co.uk","https://automation-outlet.co.uk"].includes(origin))return json(response,403,{error:"Invalid origin"});
 let raw;try{raw=typeof request.body==="string"?JSON.parse(request.body):request.body||{}}catch{return json(response,400,{error:"Invalid request"})}
 if(!raw||typeof raw!=="object")return json(response,400,{error:"Invalid request"});
 if(raw.action==="register"){
  if(raw.website)return json(response,200,{ok:true});
  let s;try{s=normaliseMarketplace(raw)}catch(e){return json(response,400,{error:e.message})}
  try{
   const old=await find("Email",s.email);
   if(old?.fields?.Status==="Confirmed")return json(response,200,{ok:true});
   if(old?.fields?.Status==="Pending"&&Date.now()-Date.parse(old.fields["Registered At"])<86400000)return json(response,200,{ok:true});
   const token=randomBytes(32).toString("hex"),fields={Email:s.email,Interest:s.interest,Consent:true,"Registered At":new Date().toISOString(),"Consent Version":version,Status:"Pending","Token Hash":hash(token)};
   const record=old?await patch(old.id,fields):(await airtable("",{method:"PATCH",body:JSON.stringify({performUpsert:{fieldsToMergeOn:["Email"]},records:[{fields}]})})).records?.[0];
   if(!record?.id)throw Error("registration_not_recorded");
   try{await sendConfirm(s.email,token)}catch(e){await patch(record.id,{"Registered At":""}).catch(()=>{});throw e}
   return json(response,200,{ok:true});
  }catch(e){console.error("Marketplace signup failed",e.message);return json(response,503,{error:"Registration could not be completed. Please try again later."})}
 }
 if(!["confirm","unsubscribe"].includes(raw.action)||!/^[a-f0-9]{64}$/.test(String(raw.token||"")))return json(response,400,{error:"Invalid request"});
 try{const record=await find("Token Hash",hash(raw.token));if(!record)return json(response,404,{error:"This link is no longer valid. Please register again if you wish."});
 if(raw.action==="confirm"){if(record.fields.Status==="Unsubscribed")return json(response,409,{error:"You have unsubscribed. Please register again if you wish."});if(record.fields.Status==="Pending")await patch(record.id,{Status:"Confirmed","Confirmed At":new Date().toISOString()});}
 else if(record.fields.Status!=="Unsubscribed")await patch(record.id,{Status:"Unsubscribed",Consent:false});
 return json(response,200,{ok:true});
 }catch(e){console.error("Marketplace preference failed",e.message);return json(response,503,{error:"Please try again later."})}
}
