// Accept only provider SVG data; never request a third-party QR generation service.
export function authenticatorQrSource(value){
 if(typeof value!=='string'||value.length>500000)return null;
 let svg=value.trim();
 const m=svg.match(/^data:image\/svg\+xml(?:;charset=utf-8|;utf-8)?,([\s\S]+)$/i);
 if(m){svg=m[1];if(!svg.trimStart().startsWith('<')){try{svg=decodeURIComponent(svg)}catch{return null}}}
 else if(!svg.startsWith('<svg')&&!svg.startsWith('<?xml'))return null;
 if(!/<svg(?:\s|>)/i.test(svg)||!/<\/svg>\s*$/i.test(svg))return null;
 return 'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(svg);
}
