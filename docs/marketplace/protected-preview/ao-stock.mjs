// Public shop data only. No shop credentials, database access, or write operations.
export const stockSource = 'https://www.automation-outlet.co.uk/api/stock';
export const shopOrigin = 'https://www.automation-outlet.co.uk';
const clean = (v, n = 180) => typeof v === 'string' ? v.trim().slice(0, n) : '';
// Matches the existing shop product-page slug algorithm, including legacy stock.
const slug = v => String(v || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 120);
export function safeImage(v) {
  try { const u = new URL(v); return u.protocol === 'https:' && !u.username && !u.password && (u.hostname === 'i.ebayimg.com' || u.origin === shopOrigin) ? u.href : ''; } catch { return ''; }
}
export function normalizeStock(data) {
  if (!data || !Array.isArray(data.products) || data.products.length > 2000) throw Error('Invalid stock response');
  const seen = new Set();
  return data.products.flatMap(p => {
    if (!p || p.status !== 'active' || !Number.isSafeInteger(p.quantity) || p.quantity < 1 || typeof p.priceGbp !== 'number' || !Number.isFinite(p.priceGbp) || p.priceGbp <= 0 || p.priceGbp > 10000000) return [];
    const id = clean(p.id, 120), part = clean(p.partNumber, 120), maker = clean(p.brand, 80), title = clean(p.title);
    const path = slug(p.slug) || slug([maker, part].filter(Boolean).join('-'));
    if (!id || !part || !maker || !title || !path || seen.has(id) || seen.has(path)) return [];
    seen.add(id); seen.add(path);
    const category = clean(p.category, 80);
    const group = /\bi\/o\b|input|output/i.test(category) ? 'I/O modules' : /cpu|plc/i.test(category) ? 'PLC / CPU' : /hmi|interface panel/i.test(category) ? 'HMI' : /drive|servo|inverter/i.test(category) ? 'Drives' : /safety/i.test(category) ? 'Safety' : /sensor/i.test(category) ? 'Sensors' : 'Other';
    return [{id:'ao-direct:'+id, seller_type:'ao-direct', title, manufacturer:maker, part_number:part, category:group, shop_category:category, condition:clean(p.condition,100), price_pence:Math.round(p.priceGbp*100), quantity:p.quantity, image_url:safeImage(p.imageUrl), canonical_url:shopOrigin+'/stock/'+path, vat_treatment:'Check VAT and delivery in AO shop', region:'Automation Outlet', created_at:clean(p.createdAt,40), updated_at:clean(p.updatedAt,40)}];
  });
}
export async function fetchStock(fetcher = fetch) {
  const r = await fetcher(stockSource, {method:'GET', redirect:'error', headers:{Accept:'application/json'}, signal:AbortSignal.timeout(5000)});
  if (!r.ok || !r.headers.get('content-type')?.includes('application/json')) throw Error('Stock unavailable');
  // Bound response size even when Content-Length is absent.
  const reader=r.body.getReader(), chunks=[]; let size=0;
  try { while(true) {const {done,value}=await reader.read(); if(done)break; size+=value.byteLength; if(size>2000000)throw Error('Stock too large');chunks.push(value);} }
  finally { await reader.cancel().catch(()=>{}); }
  return normalizeStock(JSON.parse(Buffer.concat(chunks).toString('utf8')));
}
export async function stockResult(env=process.env, fetcher=fetch) {
  if(env.AO_DIRECT_STOCK_ENABLED!=='true')return {state:'disabled',products:[]};
  try {return {state:'available',checked_at:new Date().toISOString(),products:await fetchStock(fetcher)};}
  catch {return {state:'unavailable',products:[]};}
}
