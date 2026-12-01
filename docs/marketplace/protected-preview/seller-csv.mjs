import {validateListing} from './listing-client.mjs';
export const headers=['manufacturer','part_number','title','category','condition','price','quantity','vat_treatment','delivery','region','description'];
export const template=headers.join(',')+'\r\nSiemens,TEST-CSV-001,Example test PLC,PLC / CPU,New sealed,250.00,1,Not applicable,Courier only,Cambridgeshire,Example test stock only\r\n';
export function parseStockCsv(text){
 if(typeof text!=='string'||text.length>400000)throw Error('CSV must be under 400 KB.');
 text=text.replace(/^\uFEFF/,'');const rows=[];let row=[],field='',quoted=false,closed=false;
 function push(){row.push(field);field='';closed=false}
 function end(){push();if(row.some(x=>x.trim()))rows.push(row);row=[];if(rows.length>101)throw Error('Maximum 100 stock rows per import.')}
 for(let i=0;i<text.length;i++){const c=text[i];if(quoted){if(c==='"'){if(text[i+1]==='"'){field+='"';i++}else{quoted=false;closed=true}}else field+=c;continue}
 if(c===','){push();continue}if(c==='\r'||c==='\n'){if(c==='\r'&&text[i+1]==='\n')i++;end();continue}
 if(closed)throw Error('Unexpected character after quoted CSV field.');if(c==='"'){if(field!=='')throw Error('Invalid CSV quotation.');quoted=true}else field+=c;
 }
 if(quoted)throw Error('Unclosed quoted CSV field.');if(field||row.length||closed)end();
 if(rows.length<2)throw Error('Include the template header and at least one stock row.');
 const actual=rows.shift().map(s=>s.trim().toLowerCase());if(actual.length!==headers.length||new Set(actual).size!==headers.length||!headers.every(h=>actual.includes(h)))throw Error('Use the exact CSV template column names.');
 return rows.map((r,i)=>{if(r.length!==actual.length)throw Error('Row '+(i+2)+': incorrect number of columns.');try{return validateListing(Object.fromEntries(actual.map((h,j)=>[h,r[j].trim()])))}catch(e){throw Error('Row '+(i+2)+': '+e.message)}});
}
