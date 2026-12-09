import { orderRepoName } from "./order-notification.mjs";
import { packages } from "./valuation.mjs";
const marker=/<!-- AO_ORDER_SESSION:(cs_live_[A-Za-z0-9_]+) -->/;
const adminMarker=/<!-- AO_VALUATION_ADMIN:([A-Za-z0-9+/=]+) -->/;
const statuses=["paid","awaiting-info","in-progress","report-delivered"];
const str=(v,n=2000)=>String(v??"").trim().slice(0,n);
const fail=(message,status=400)=>Object.assign(new Error(message),{status});
const dateOnly=v=>/^\d{4}-\d{2}-\d{2}$/.test(v)&&!Number.isNaN(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
const field=(body,name)=>body.split("\n").find(l=>l.startsWith("- **"+name+":** "))?.split(":** ").slice(1).join(":** ").trim()||"";
export function parsePaidValuation(issue){
 const body=String(issue.body||"");
 const sessionId=body.match(marker)?.[1];
 if(issue.pull_request||!sessionId||!body.startsWith("# Paid Automation Outlet valuation\n"))return null;
 const tier=field(body,"Package");
 if(!Object.hasOwn(packages,tier))return null;
 const fence=String.fromCharCode(96).repeat(3);
 const inventory=(body.split("## Inventory\n")[1]||"").split(fence)[1]?.trim().split("\n").filter(Boolean).map(v=>{const [part,qty,condition]=v.split("|").map(x=>x.trim());return {part,qty,condition};})||[];
 let a={};try{a=JSON.parse(Buffer.from(body.match(adminMarker)?.[1]||"","base64").toString("utf8"))||{}}catch{}
 const payment=field(body,"Status"),refunded=/refund/i.test(payment)||/refund/i.test(String(issue.title||""));
 return {issueNumber:issue.number,sessionId,customer:field(body,"Customer"),email:field(body,"Email"),amount:field(body,"Total paid"),tier,package:packages[tier].label,inventory,bookedAt:issue.created_at,earlyStart:field(body,"Early start requested and acknowledged")==="Yes",confirmation:field(body,"Booking confirmation"),payment,refunded,workingDays:["single","batch","small"].includes(tier)?5:10,status:statuses.includes(a.status)?a.status:"paid",startDate:dateOnly(a.startDate||"")?a.startDate:"",dueDate:dateOnly(a.dueDate||"")?a.dueDate:"",notes:str(a.notes,10000)};
}
async function gh(path,options={},send=fetch){
 const token=process.env.AO_GITHUB_TOKEN;
 if(!token)throw fail("Order storage is not configured",503);
 const r=await send("https://api.github.com/repos/"+orderRepoName()+path,{...options,headers:{Authorization:"Bearer "+token,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28","Content-Type":"application/json"},signal:AbortSignal.timeout(8000)});
 if(!r.ok)throw fail("Order storage unavailable",502);
 return r.json();
}
async function assertPrivate(send){if((await gh("",{},send)).private!==true)throw fail("Private order storage required",503);}
export async function listPaidValuations(send=fetch){
 await assertPrivate(send);
 const rows=[];
 for(let page=1;page<=10;page++){
  const issues=await gh("/issues?state=all&labels=ao-order&per_page=100&page="+page,{},send);
  if(!Array.isArray(issues))throw fail("Invalid order response",502);
  rows.push(...issues.map(parsePaidValuation).filter(Boolean));
  if(issues.length<100)return rows;
 }
 throw fail("Order history exceeds listing limit",503);
}
export function updatedValuationBody(issue,input,now=new Date()){
 const row=parsePaidValuation(issue);
 if(!row||row.refunded)throw fail("Active paid valuation required",409);
 const status=str(input.status,50),startDate=str(input.startDate,10),dueDate=str(input.dueDate,10);
 if(!statuses.includes(status))throw fail("Invalid valuation status");
 if((startDate&&!dateOnly(startDate))||(dueDate&&!dateOnly(dueDate)))throw fail("Invalid date");
 if((startDate&&!dueDate)||(!startDate&&dueDate)||(startDate&&dueDate<startDate))throw fail("Enter start and target dates together");
 if(startDate){
  const earliest=new Date(String(row.bookedAt||"").slice(0,10)+"T12:00:00Z");
  if(!Number.isFinite(earliest.getTime()))throw fail("Booking date unavailable",409);
  if(!row.earlyStart)earliest.setUTCDate(earliest.getUTCDate()+15);
  if(startDate<earliest.toISOString().slice(0,10))throw fail("Start date precedes permitted start");
 }
 if(["in-progress","report-delivered"].includes(status)&&!startDate)throw fail("Set actual start and target dates first");
 const encoded=Buffer.from(JSON.stringify({status,startDate,dueDate,notes:str(input.notes,10000),updatedAt:now.toISOString()}),"utf8").toString("base64");
 return String(issue.body).replace(adminMarker,"").trimEnd()+"\n\n<!-- AO_VALUATION_ADMIN:"+encoded+" -->\n";
}
export async function updatePaidValuation(input,send=fetch){
 const n=Number(input.issueNumber);
 if(!Number.isSafeInteger(n)||n<1)throw fail("Invalid order number");
 await assertPrivate(send);
 const issue=await gh("/issues/"+n,{},send);
 return parsePaidValuation(await gh("/issues/"+n,{method:"PATCH",body:JSON.stringify({body:updatedValuationBody(issue,input)})},send));
}
export function ownerAlertPayload(session,issueNumber){
 const m=session.metadata||{};
 if(!/^cs_live_[A-Za-z0-9_]+$/.test(session.id||"")||session.livemode!==true||session.status!=="complete"||session.payment_status!=="paid"||m.ao_service!=="valuation"||m.ao_environment!=="live"||!Object.hasOwn(packages,m.ao_valuation_tier)||session.currency!=="gbp"||session.amount_total!==packages[m.ao_valuation_tier].pence||!m.ao_confirmation_email_id||/refund/.test(m.ao_order_status||"")||!Number.isSafeInteger(Number(issueNumber))||Number(issueNumber)<1)throw fail("Verified paid valuation required",409);
 const inventory=Object.entries(m).filter(([k])=>/^ao_inventory_\d+$/.test(k)).sort(([a],[b])=>a.localeCompare(b)).map(([,v])=>String(v)).join("\n");
 const price=new Intl.NumberFormat("en-GB",{style:"currency",currency:"GBP"}).format(session.amount_total/100);
 return {from:"Automation Outlet <info@automation-outlet.co.uk>",to:[process.env.AO_VALUATION_OWNER_EMAIL||"info@automation-outlet.co.uk"],subject:"[AO] Paid valuation — "+price+" — order #"+issueNumber,text:["New paid valuation — internal fulfilment alert only.","Customer: "+(session.customer_details?.name||"Not supplied"),"Email: "+(session.customer_details?.email||session.customer_email||"Not supplied"),"Package: "+packages[m.ao_valuation_tier].label+" | Paid: "+price,"Early start requested: "+(m.ao_early_start==="true"?"Yes":"No — wait until cancellation period expires"),"Inventory:\n"+inventory,"Customer confirmation accepted by Resend: "+m.ao_confirmation_email_id,"Open Deal Desk: https://www.automation-outlet.co.uk/deal-desk.html","Private order: https://github.com/"+orderRepoName()+"/issues/"+issueNumber,"Confirm sufficient information and email delivery before starting; record the start date and target in Deal Desk."].join("\n\n")};
}
export async function ensureValuationOwnerAlert(session,issueNumber,secret,send=fetch){
 const payload=ownerAlertPayload(session,issueNumber);
 if(session.metadata.ao_owner_alert_id)return session.metadata.ao_owner_alert_id;
 const key=process.env.RESEND_API_KEY;
 if(!key||!String(secret||"").startsWith("sk_live_"))throw fail("Owner alert is not configured",503);
 const r=await send("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"ao-valuation-owner-v1-"+session.id},body:JSON.stringify(payload),signal:AbortSignal.timeout(8000)});
 const d=await r.json().catch(()=>({}));
 if(!r.ok||typeof d.id!=="string"||!d.id)throw fail("Owner alert failed",502);
 const u=await send("https://api.stripe.com/v1/checkout/sessions/"+encodeURIComponent(session.id),{method:"POST",headers:{Authorization:"Bearer "+secret,"Content-Type":"application/x-www-form-urlencoded","Idempotency-Key":"ao-valuation-owner-record-v1-"+session.id},body:new URLSearchParams({"metadata[ao_owner_alert_id]":d.id}).toString(),signal:AbortSignal.timeout(8000)});
 const saved=await u.json().catch(()=>({}));
 if(!u.ok||saved.metadata?.ao_owner_alert_id!==d.id)throw fail("Owner alert not recorded",502);
 return d.id;
}
export async function backfillValuationAlert(input,send=fetch){
 const n=Number(input.issueNumber);
 if(!Number.isSafeInteger(n)||n<1)throw fail("Invalid order number");
 await assertPrivate(send);
 const row=parsePaidValuation(await gh("/issues/"+n,{},send));
 if(!row||row.refunded||row.status==="report-delivered")throw fail("Active paid valuation required",409);
 const secret=process.env.STRIPE_LIVE_SECRET_KEY;
 if(!String(secret||"").startsWith("sk_live_"))throw fail("Live Stripe not configured",503);
 const r=await send("https://api.stripe.com/v1/checkout/sessions/"+encodeURIComponent(row.sessionId),{headers:{Authorization:"Bearer "+secret},signal:AbortSignal.timeout(8000)});
 if(!r.ok)throw fail("Stripe verification failed",502);
 const session=await r.json();
 if(session.id!==row.sessionId||String(session.metadata?.ao_order_issue)!==String(n)||session.metadata?.ao_order_repo!==orderRepoName())throw fail("Order reference mismatch",409);
 const alreadySent=Boolean(session.metadata.ao_owner_alert_id);
 const id=await ensureValuationOwnerAlert(session,n,secret,send);
 return {alreadySent,id};
}
