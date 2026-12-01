const API_VERSION="2022-11-28";
const DEFAULT_REPO="robbd86/automation-outlet-orders";
const LABEL="ao-order";

function cfg(repoOverride){return{token:process.env.AO_GITHUB_TOKEN,repo:repoOverride||process.env.AO_ORDERS_REPO||DEFAULT_REPO,assignee:process.env.AO_ORDER_ASSIGNEE||"robbd86"};}

export function orderRepoName(){return cfg().repo;}

async function gh(path,options={},repoOverride){
  const {token,repo}=cfg(repoOverride);
  if(!token){const e=new Error("Order notifications are not configured");e.status=503;throw e;}
  const r=await fetch(`https://api.github.com/repos/${repo}${path}`,{
    ...options,
    headers:{Accept:"application/vnd.github+json",Authorization:`Bearer ${token}`,"X-GitHub-Api-Version":API_VERSION,"User-Agent":"automation-outlet-orders",...(options.headers||{})},
  });
  const data=await r.json().catch(()=>({}));
  if(!r.ok){const e=new Error(data.message||"GitHub request failed");e.status=r.status;throw e;}
  return data;
}

const money=(p,c="gbp")=>new Intl.NumberFormat("en-GB",{style:"currency",currency:String(c||"gbp").toUpperCase()}).format((Number(p)||0)/100);
const clean=(v,f="—")=>String(v??"").trim()||f;
const marker=id=>`<!-- AO_ORDER_SESSION:${id} -->`;

function rows(session){
  const lines=Array.isArray(session.line_items?.data)?session.line_items.data:[];
  return lines.map(line=>{
    const product=line.price?.product&&typeof line.price.product==="object"?line.price.product:{};
    const part=product.metadata?.part_number||line.description||"Automation Outlet item";
    return `| ${clean(part)} | ${Number(line.quantity)||0} | ${money(line.amount_total,line.currency||session.currency)} |`;
  }).join("\n")||"| — | — | — |";
}

function address(session){
  const s=session.collected_information?.shipping_details||session.shipping_details||{};
  const a=s.address||{};
  return [s.name,a.line1,a.line2,a.city,a.postal_code,a.country].filter(Boolean).join("\n")||"No delivery address supplied.";
}

async function ensureLabel(){
  try{await gh("/labels",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({name:LABEL,color:"1677ff",description:"Automation Outlet paid website order"})});}
  catch(e){if(e.status!==422)throw e;}
}

async function findExisting(id){
  const issues=await gh(`/issues?state=all&labels=${encodeURIComponent(LABEL)}&per_page=100&sort=created&direction=desc`);
  return issues.find(i=>!i.pull_request&&String(i.body||"").includes(marker(id)))||null;
}

export async function createOrFindOrderNotification(session){
  const existing=await findExisting(session.id);
  if(existing)return existing;
  await ensureLabel();
  const customer=session.customer_details||{};
  const valuation=session.metadata?.ao_service==="valuation";
  const inventory=Object.entries(session.metadata||{}).filter(([k])=>/^ao_inventory_\d+$/.test(k)).sort(([a],[b])=>a.localeCompare(b)).map(([,v])=>String(v).replace(/[\r\n]/g," ")).join("\n");
  const body=valuation ? `# Paid Automation Outlet valuation
- **Total paid:** ${money(session.amount_total,session.currency)}
- **Status:** Paid · awaiting valuation
- **Stripe session:** ${session.id}
- **Customer:** ${clean(customer.name)}
- **Email:** ${clean(customer.email)}
- **Package:** ${session.metadata.ao_valuation_tier}
- **Early start requested and acknowledged:** ${session.metadata.ao_early_start==="true"?"Yes":"No — do not start before cancellation period ends"}
- **Booking confirmation:** Automatically submitted to Resend (ID: ${session.metadata.ao_confirmation_email_id||"not recorded — check before work"}).\n- **Action before work:** Confirm no email delivery failure; if early start was not requested, wait until the applicable cancellation period ends. Target delivery is 5 working days for single/batch/small packages or 10 working days for medium/large packages after work can begin.

## Inventory
\`\`\`
${inventory.replace(/\x60/g,"'")}
\`\`\`

${marker(session.id)}
` : `# New Automation Outlet order

## Payment
- **Total paid:** ${money(session.amount_total,session.currency)}
- **Products:** ${money(session.amount_subtotal,session.currency)}
- **Shipping:** ${money(session.total_details?.amount_shipping,session.currency)}
- **Status:** Paid · awaiting dispatch
- **Stripe session:** \`${session.id}\`

## Items
| Part / item | Qty | Line total |
|---|---:|---:|
${rows(session)}

## Customer
- **Name:** ${clean(customer.name)}
- **Email:** ${clean(customer.email)}
- **Phone:** ${clean(customer.phone)}

## Delivery
${address(session)}

${marker(session.id)}
`;
  const {assignee}=cfg();
  return gh("/issues",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({title:`${valuation?"PAID AO VALUATION":"NEW AO ORDER"} · ${money(session.amount_total,session.currency)} · ${clean(customer.name,"Customer")}`,body,labels:[LABEL],assignees:assignee?[assignee]:[]})});
}

export async function updateOrderNotificationStatus(issueNumber,orderStatus,repoOverride){
  const n=Number(issueNumber);if(!Number.isInteger(n)||n<=0)return null;
  const issue=await gh(`/issues/${n}`,{},repoOverride);
  const tail=String(issue.title||"AO order").replace(/^(NEW AO ORDER|DISPATCHED AO ORDER)\s*·\s*/i,"");
  const dispatched=orderStatus==="dispatched";
  let body=String(issue.body||"");
  body=body.replace(/^# (?:New|Dispatched) Automation Outlet order/im,`# ${dispatched?"Dispatched":"New"} Automation Outlet order`);
  body=body.replace(/^- \*\*Status:\*\* .*$/im,`- **Status:** Paid · ${dispatched?"dispatched":"awaiting dispatch"}`);
  return gh(`/issues/${n}`,{
    method:"PATCH",
    headers:{"Content-Type":"application/json"},
    body:JSON.stringify({
      title:`${dispatched?"DISPATCHED AO ORDER":"NEW AO ORDER"} · ${tail}`,
      body,
      state:dispatched?"closed":"open"
    })
  },repoOverride);
}


export async function updateOrderNotificationRefundStatus(issueNumber,refund={},repoOverride){
  const n=Number(issueNumber);if(!Number.isInteger(n)||n<=0)return null;
  const issue=await gh(`/issues/${n}`,{},repoOverride);
  const eventId=String(refund.eventId||"").trim();
  const eventMarker=eventId?`<!-- AO_REFUND_EVENT:${eventId} -->`:"";
  if(eventMarker&&String(issue.body||"").includes(eventMarker))return issue;

  const full=Boolean(refund.full);
  const restocked=Boolean(refund.restocked);
  const amount=money(refund.amountRefunded,refund.currency||"gbp");
  const tail=String(issue.title||"AO order")
    .replace(/^(?:NEW AO ORDER|DISPATCHED AO ORDER|REFUNDED AO ORDER|PARTIAL REFUND AO ORDER)\s*·\s*/i,"");
  const titlePrefix=full?"REFUNDED AO ORDER":"PARTIAL REFUND AO ORDER";
  const headline=full?"Refunded Automation Outlet order":"Partially refunded Automation Outlet order";
  const status=full
    ?(restocked?"Refunded · stock returned to available inventory":"Refunded · stock return/review required")
    :"Partially refunded · stock unchanged pending review";

  let body=String(issue.body||"");
  body=body.replace(/^# .*Automation Outlet order/im,`# ${headline}`);
  body=body.replace(/^- \*\*Status:\*\* .*$/im,`- **Status:** ${status}`);
  body+=`\n\n## Refund\n- **Refunded:** ${amount}\n- **Inventory:** ${restocked?"Restocked automatically":"Not restocked automatically"}\n${eventMarker}\n`;

  return gh(`/issues/${n}`,{
    method:"PATCH",
    headers:{"Content-Type":"application/json"},
    body:JSON.stringify({
      title:`${titlePrefix} · ${tail}`,
      body,
      state:full?"closed":"open"
    })
  },repoOverride);
}
