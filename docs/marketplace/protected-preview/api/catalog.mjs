import {inStock} from '../marketplace-stock.mjs';
import {stockResult} from '../ao-stock.mjs';
import {uuid,targetId,listingPath,wantedPath,listingPage,wantedPage,browsePage,sitemap,frame} from '../catalog-render.mjs';
const edge='https://hsitmryzukpldqenfhcu.supabase.co/functions/v1/ao-catalog-preview';
export default async function handler(req,res){
 const host=process.env.VERCEL_URL||'',token=process.env.AO_CATALOG_PREVIEW_TOKEN||'';
 res.setHeader('Cache-Control','no-store');res.setHeader('X-Robots-Tag','noindex, nofollow, noarchive');res.setHeader('X-Content-Type-Options','nosniff');res.setHeader('X-Frame-Options','DENY');res.setHeader('Referrer-Policy','no-referrer');
 res.setHeader('Content-Security-Policy',"default-src 'none'; img-src 'self' https://i.ebayimg.com https://www.automation-outlet.co.uk; style-src 'unsafe-inline'; script-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
 const send=(status,type,body)=>{res.statusCode=status;res.setHeader('Content-Type',type);res.end(req.method==='HEAD'?undefined:body)};
 if(process.env.VERCEL_ENV!=='preview'||!/^ao-marketplace-preview-[a-z0-9-]+\.vercel\.app$/.test(host)||!/^[a-f0-9]{64}$/.test(token))return send(503,'text/plain; charset=utf-8','Protected catalogue is not configured.');
 if(!['GET','HEAD'].includes(req.method))return send(405,'text/plain','Method not allowed');
 const origin='https://'+host,url=new URL(req.url,origin);
 const val=k=>{const v=req.query?.[k]??url.searchParams.get(k);return typeof v==='string'?v:''};
 let kind=val('kind'),arg=val('arg'),slot=Number(val('slot'));
 const html=(status,body)=>send(status,'text/html; charset=utf-8',body);
 const missing=()=>html(404,frame({title:'Advert not found | AO Marketplace',description:'This advert is no longer available.',origin,path:'/catalogue',body:'<h1>Advert not found</h1><p>The listing or request is unavailable, expired or withdrawn.</p><a href="/catalogue">Browse current equipment</a>'}));
 const call=async body=>fetch(edge,{method:'POST',headers:{'Content-Type':'application/json','x-ao-catalog-token':token},body:JSON.stringify(body),signal:AbortSignal.timeout(12000)});
 try{
 if(kind==='robots')return send(200,'text/plain; charset=utf-8','User-agent: *\nDisallow: /\n');
 if(kind==='photo'){
 if(!uuid.test(arg)||!Number.isInteger(slot)||slot<1||slot>8)return send(404,'text/plain','Not found');
 const r=await call({kind:'photo',target:arg.toLowerCase(),slot});if(!r.ok)return send(r.status===404?404:503,'text/plain','Photo unavailable');
 if(r.headers.get('content-type')!=='image/jpeg')return send(503,'text/plain','Photo unavailable');
 const b=Buffer.from(await r.arrayBuffer());if(b.length>2097152||b[0]!==255||b[1]!==216)return send(404,'text/plain','Photo unavailable');return send(200,'image/jpeg',b);
 }
 if(kind==='listing'||kind==='wanted'){
 const id=targetId(arg);if(!id)return missing();
 const r=await call({kind,target:id});if(r.status===404)return missing();if(!r.ok)throw Error('upstream');
 const data=await r.json();if(data.id!==id||(kind==='listing'&&!inStock(data)))return missing();
 const path=kind==='listing'?listingPath(data):wantedPath(data);
 if(arg!==path.split('/').at(-1)){res.statusCode=308;res.setHeader('Location',path);return res.end()}
 return html(200,kind==='listing'?listingPage(data,origin):wantedPage(data,origin));
 }
 if(!['catalogue','manufacturer','category','wanted-index','sitemap'].includes(kind))return missing();
 const [independent,direct]=await Promise.all([call({kind:'index'}).then(async r=>{if(!r.ok)throw Error('upstream');return r.json()}).catch(()=>null),kind==='sitemap'||kind==='wanted-index'?Promise.resolve({state:'disabled',products:[]}):stockResult()]);
 if(!independent&&direct.state!=='available')throw Error('upstream');const data=independent||{listings:[],wanted:[]};data.direct=direct.products;data.stockState=direct.state;data.independentUnavailable=!independent;
 if(kind==='sitemap')return send(200,'application/xml; charset=utf-8',sitemap(data,origin));
 const body=browsePage(data,origin,kind,arg);return body?html(200,body):missing();
 }catch{return send(503,'text/plain; charset=utf-8','Catalogue temporarily unavailable.')}
}
