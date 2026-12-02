import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {normaliseMarketplace} from '../lib/marketplace-signup.mjs';
const read=f=>readFileSync(new URL('../'+f,import.meta.url),'utf8');
test('homepage banner and navigation lead to standalone landing, not inline signup',()=>{
 const home=read('index.html'),page=read('marketplace.html');
 assert.match(home,/<a href="\/marketplace\.html"[^>]*id="marketOpen"/);
 assert.doesNotMatch(home,/id="marketForm"/);
 assert.match(home,/<a href="\/marketplace\.html"[^>]*>Marketplace<\/a>/);
 assert.match(page,/id="marketForm" method="post"/);
 assert.match(page,/data-interest="Buying"/);assert.match(page,/data-interest="Selling"/);
 assert.match(page,/id="marketConsent"[^>]*required/);
 assert.match(read('sitemap.xml'),/https:\/\/www\.automation-outlet\.co\.uk\/marketplace\.html/);
});
test('old homepage confirmation and unsubscribe links redirect with token preserved',()=>{
 for(const action of ['confirm','unsubscribe']){
  const hash='#marketplace-'+action+'='+'a'.repeat(64);let result;
  vm.runInNewContext(read('marketplace-banner.js'),{location:{hash,replace:v=>result=v}});
  assert.equal(result,'/marketplace.html'+hash);
 }
});
test('new email links target the dedicated page and preview remains send-disabled',()=>{
 const source=read('lib/marketplace-signup.mjs');
 assert.match(source,/marketplaceUrl=home\+"marketplace.html"/);
 assert.match(source,/marketplaceUrl\+"#marketplace-confirm="/);
 assert.match(source,/marketplaceUrl\+"#marketplace-unsubscribe="/);
 assert.match(source,/VERCEL_ENV==="preview"/);
 assert.match(read('marketplace-landing.js'),/if\(!live\)throw Error/);
 assert.deepEqual(normaliseMarketplace({email:' TEST@example.com ',interest:'Selling',consent:true}),{email:'test@example.com',interest:'Selling'});
 assert.throws(()=>normaliseMarketplace({email:'test@example.com',interest:'Selling',consent:false}));
});