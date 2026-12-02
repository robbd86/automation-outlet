import {stockResult} from '../ao-stock.mjs';
export default async function handler(req,res) {
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Robots-Tag','noindex, nofollow, noarchive');
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Content-Type','application/json; charset=utf-8');
  if(!['GET','HEAD'].includes(req.method)){res.setHeader('Allow','GET, HEAD');res.statusCode=405;return res.end(JSON.stringify({error:'Method not allowed'}));}
  const result=await stockResult();res.statusCode=200;
  return res.end(req.method==='HEAD'?undefined:JSON.stringify(result));
}
