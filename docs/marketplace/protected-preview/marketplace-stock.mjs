export const isDirect = r => r.seller_type === 'ao-direct' && r.id.startsWith('ao-direct:');
export function mergeListings(independent, direct) {
  // Ignore source identity supplied by independent adverts; no new inventory records.
  return [...independent.filter(r=>!r.id.startsWith('ao-direct:')&&r.quantity>0).map(r=>({...r,seller_type:'independent'})), ...direct.filter(isDirect)];
}
export function filterListings(rows,{query='',manufacturer='',category='',condition='',maxPrice='',seller='',sort='new'}={}) {
  const t=query.trim().toUpperCase(),part=t.replace(/[^A-Z0-9]/g,'');
  const results=rows.filter(r=>(!seller||r.seller_type===seller)&&(!t||[r.title,r.part_number,r.manufacturer].some(s=>s.toUpperCase().includes(t))||(part&&r.part_number.toUpperCase().replace(/[^A-Z0-9]/g,'').includes(part)))&&(!manufacturer||r.manufacturer===manufacturer)&&(!category||r.category===category)&&(!condition||r.condition===condition)&&(!maxPrice||r.price_pence<=Math.round(Number(maxPrice)*100)));
  return results.sort(sort==='low'?(a,b)=>a.price_pence-b.price_pence:sort==='high'?(a,b)=>b.price_pence-a.price_pence:(a,b)=>String(b.created_at||'').localeCompare(String(a.created_at||'')));
}
