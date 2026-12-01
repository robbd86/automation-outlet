import test from 'node:test';import assert from 'node:assert/strict';import {parseStockCsv,template} from './seller-csv.mjs';
test('stock template creates a valid draft payload',()=>{const [r]=parseStockCsv(template);assert.equal(r.price_pence,25000);assert.equal(r.quantity,1);assert.equal(r.part_number,'TEST-CSV-001');assert.equal(r.status,undefined)});
test('quoted comma, escaped quotation and BOM supported',()=>{const [r]=parseStockCsv('\uFEFF'+template.replace('Example test stock only','"Boxed, says ""new"""'));assert.equal(r.description,'Boxed, says "new"')});
test('invalid asking price rejected',()=>assert.throws(()=>parseStockCsv(template.replace('250.00','0')),/Row 2/));
test('malformed header and quotes rejected',()=>{assert.throws(()=>parseStockCsv(template.replace('manufacturer','wrong')),/column names/);assert.throws(()=>parseStockCsv(template.replace('Example test stock only','"open')),/Unclosed/)});
test('maximum 100 data rows',()=>{const [head,row]=template.trim().split('\r\n');assert.throws(()=>parseStockCsv([head,...Array(101).fill(row)].join('\n')),/Maximum 100/)});
