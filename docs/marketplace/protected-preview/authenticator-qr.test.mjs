import test from 'node:test';import assert from 'node:assert/strict';import {authenticatorQrSource} from './authenticator-qr.mjs';
const svg='<svg xmlns="http://www.w3.org/2000/svg"><path fill="#000" d="M0 0"/></svg>';
test('provider raw SVG is encoded locally',()=>assert.equal(decodeURIComponent(authenticatorQrSource(svg).split(',')[1]),svg));
test('provider SVG data URL supports raw and encoded forms',()=>{for(const v of ['data:image/svg+xml;utf-8,'+svg,'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(svg)])assert.equal(decodeURIComponent(authenticatorQrSource(v).split(',')[1]),svg)});
test('external URLs and invalid data are rejected',()=>{for(const v of ['https://example.com/qr','data:text/html,<svg></svg>','data:image/svg+xml,%xx','',null])assert.equal(authenticatorQrSource(v),null)});
