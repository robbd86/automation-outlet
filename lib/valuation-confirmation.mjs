import { packages } from "./valuation.mjs";

export function valuationConfirmation(session, paidAt) {
  const m=session.metadata||{};
  const pack=Object.hasOwn(packages,m.ao_valuation_tier)?packages[m.ao_valuation_tier]:null;
  const email=String(session.customer_details?.email||session.customer_email||"").trim();
  if(!pack||!/^\S+@\S+\.\S+$/.test(email)||session.payment_status!=="paid"||session.currency!=="gbp"||session.amount_total!==pack.pence)throw new Error("invalid_valuation_confirmation");
  const date=new Date(Number(paidAt)*1000);
  if(!Number.isFinite(date.getTime()))throw new Error("invalid_payment_date");
  const fmt=new Intl.DateTimeFormat("en-GB",{day:"numeric",month:"long",year:"numeric",timeZone:"Europe/London"});
  const localDate=new Intl.DateTimeFormat("en-CA",{year:"numeric",month:"2-digit",day:"2-digit",timeZone:"Europe/London"}).format(date);
  const cutoff=new Date(localDate+"T12:00:00Z");cutoff.setUTCDate(cutoff.getUTCDate()+14);
  const early=m.ao_early_start==="true";
  const inventory=Object.entries(m).filter(([k])=>/^ao_inventory_\d+$/.test(k)).sort(([a],[b])=>a.localeCompare(b)).map(([,v])=>String(v)).join("\n");
  const price=new Intl.NumberFormat("en-GB",{style:"currency",currency:"GBP"}).format(session.amount_total/100);
  const timing=["single","batch","small"].includes(m.ao_valuation_tier)?"5 working days":"10 working days";
  const address=String(process.env.AO_VALUATION_BUSINESS_ADDRESS||"").trim();
  const text=[
    "Thank you for booking your Automation Outlet stock valuation. Your payment has been received.",
    "Booking reference: "+session.id,
    "Booking date: "+fmt.format(date),
    "Package: "+pack.label,
    "Total paid: "+price+" (one-off payment; no delivery charges)",
    "Inventory submitted:\n"+inventory,
    "What is included: a concise desktop market assessment with indicative trade and resale ranges, demand, confidence in the available evidence and suggested selling route. Estimates are not guaranteed offers or sale prices, and no buyer sourcing, formal insurance/accounting valuation or extensive report is included.",
    "Delivery: by email. Our target is "+timing+" from the point we can start (after payment, receipt of sufficient equipment information, and any applicable waiting period). If additional information or more time is needed, we will contact you. Reply to this email with supporting photographs or a spreadsheet if needed.",
    "Early start requested and acknowledged: "+(early?"Yes. You requested performance before the cancellation period ends and acknowledged that, if you are a consumer, the right to cancel ends once the service is fully performed.":"No. We will not begin until the 14-day cancellation period has expired."),
    "Consumer cancellation terms: if buying mainly for personal purposes, you normally have the right to cancel within 14 days beginning the day after the contract is made, without giving a reason. For this booking the normal cancellation deadline is "+fmt.format(cutoff)+". To cancel, email info@automation-outlet.co.uk with a clear statement that you wish to cancel. You may use the form below but it is not compulsory.",
    "If you cancel before work begins, you will receive a full refund. If you expressly requested work to begin early and cancel before completion, we may charge a proportionate amount for work already supplied, where permitted by law. If you expressly requested early performance and acknowledged the loss of cancellation rights, the cancellation right ends once the service is fully performed. Any refund due will be issued without undue delay, normally within 14 days of receiving your cancellation, using the original payment method unless you agree otherwise. Your statutory rights, including rights in relation to service quality, remain unaffected.",
    "MODEL CANCELLATION FORM\nTo: Automation Outlet, info@automation-outlet.co.uk"+(address?"\n"+address:"")+"\nI/We give notice that I/we cancel my/our contract for the following service: ______\nOrdered on: ______\nName: ______\nAddress: ______\nSignature (only if submitted on paper): ______\nDate: ______",
    "If your stock is subsequently accepted for managed resale, the valuation fee may be credited against commission by agreement. The fee does not guarantee an offer or acceptance for consignment.",
    "Questions or complaints: reply to this email or contact info@automation-outlet.co.uk / 07849 506371. We will work with you to resolve any issue.",
    "Automation Outlet | "+(address||"Cambridgeshire, UK")+"\nhttps://www.automation-outlet.co.uk\nTerms: https://www.automation-outlet.co.uk/terms.html\nPrivacy: https://www.automation-outlet.co.uk/privacy.html"
  ].join("\n\n");
  return {from:"Automation Outlet <info@automation-outlet.co.uk>",to:[email],reply_to:"info@automation-outlet.co.uk",subject:"Automation Outlet — valuation booking confirmed",text};
}

export async function sendValuationConfirmation(session,paidAt,send=fetch){
  const key=process.env.RESEND_API_KEY;
  if(!key)throw new Error("valuation_email_not_configured");
  const payload=valuationConfirmation(session,paidAt);
  const r=await send("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"ao-valuation-confirmation-v1-"+session.id},body:JSON.stringify(payload),signal:AbortSignal.timeout(8000)});
  const data=await r.json().catch(()=>({}));
  if(!r.ok||typeof data.id!=="string"||!data.id)throw new Error("valuation_email_send_failed");
  return data.id;
}
