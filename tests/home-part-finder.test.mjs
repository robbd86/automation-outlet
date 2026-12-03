import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {bindPartFinder, exactMatches} from "../ao-home-part-finder.mjs";

const cpu = {slug:"siemens-6es7314-1ae04-0ab0", title:"Siemens CPU314", partNumber:"6ES7314-1AE04-0AB0", brand:"Siemens", status:"active", quantity:1, priceGbp:17, condition:"Used - powers up"};
const ok = products => ({ok:true, json:async () => ({products})});
class Element {
  events = {};
  children = [];
  textContent = "";
  addEventListener(name, handler) { this.events[name] = handler; }
  replaceChildren() { this.children = []; }
  append(...children) { this.children.push(...children); }
  setAttribute() {}
  focus() {}
}
function finder(load, part = cpu.partNumber, timeoutMs = 1000) {
  const source = readFileSync(new URL("../_blocks/growth_home.html", import.meta.url), "utf8");
  const nodes = Object.fromEntries([...source.matchAll(/id="(growthPart[^"]+)"/g)].map(match => [match[1], new Element()]));
  const redirects = [];
  const doc = {getElementById:id => nodes[id], createElement:() => new Element()};
  const input = nodes.growthPartNumber;
  input.value = part;
  bindPartFinder(doc, {load, go:url => redirects.push(url), timeoutMs});
  const submit = () => nodes.growthPartFinder.events.submit({preventDefault(){}});
  return {submit, input, results:nodes.growthPartResults, status:nodes.growthPartStatus, redirects};
}
test("homepage markup loads the module and retains a native sourcing fallback", () => {
  const html = readFileSync(new URL("../_blocks/growth_home.html", import.meta.url), "utf8");
  assert.match(html, /id="growthPartFinder" action="\/obsolete-parts-sourcing\.html#find-part" method="get"/);
  assert.match(html, /id="growthPartNumber" name="part"/);
  assert.match(html, /type="module" src="\/ao-home-part-finder\.mjs"/);
});
test("exact matching accepts spaces and hyphens, not partials or changed suffixes", () => {
  assert.equal(exactMatches([cpu], "6es7 314–1ae04 0ab0").length, 1);
  assert.equal(exactMatches([cpu], "6ES7314").length, 0);
  assert.equal(exactMatches([cpu], "6ES7314-1AE04-0AB1").length, 0);
  assert.equal(exactMatches([{...cpu, partNumber:"MR-J4/10B"}], "MR-J410B").length, 0);
  assert.equal(exactMatches([cpu, cpu, {...cpu, slug:"sold", quantity:0}, {...cpu, slug:"draft", status:"draft"}], cpu.partNumber).length, 1);
});
test("buyer sees all matching listings, real price, condition and existing shop links", async () => {
  const view = finder(async (url, options) => {
    assert.equal(url, "/api/stock");
    assert.equal(options.method, undefined);
    return ok([cpu, {...cpu, slug:"second-unit", priceGbp:25.5}]);
  }, "6es73141ae040ab0");
  await view.submit();
  assert.deepEqual(view.redirects, []);
  assert.equal(view.results.hidden, false);
  assert.equal(view.results.children.length, 2);
  const first = view.results.children[0].children;
  assert.equal(first[1].textContent, "£17.00 · Used - powers up · Listed in stock");
  assert.equal(first[2].href, "/stock/" + cpu.slug);
  assert.match(view.status.textContent, /2 exact matches/);
});
test("unknown part goes to existing sourcing form with escaped input", async () => {
  const view = finder(async () => ok([cpu]), "A/B&1");
  await view.submit();
  assert.equal(view.results.hidden, true);
  assert.deepEqual(view.redirects, ["/obsolete-parts-sourcing.html?part=A%2FB%261#find-part"]);
});
test("stock outage and timeout preserve the sourcing option", async () => {
  for (const load of [
    async () => ({ok:false}),
    async () => ({ok:true, json:async () => ({})}),
    (_, {signal}) => new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason)))
  ]) {
    const view = finder(load, cpu.partNumber, 10);
    await view.submit();
    assert.match(view.status.textContent, /Couldn’t check AO stock/);
    assert.equal(view.redirects.length, 1);
  }
});
test("editing a part while waiting discards the outdated response", async () => {
  let resolve;
  const view = finder(() => new Promise(done => { resolve = done; }));
  const previous = view.submit();
  view.input.value = "changed";
  view.input.events.input();
  resolve(ok([cpu]));
  await previous;
  assert.equal(view.results.hidden, true);
  assert.deepEqual(view.redirects, []);
});
