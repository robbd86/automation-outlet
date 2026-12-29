import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const page = readFileSync(
  new URL("../feed-admin.html", import.meta.url),
  "utf8",
);
const script = page.match(/<script>([\s\S]*?)<\/script>/)[1];
// Exercise the same projections and templates the standalone page uses.
function setup() {
  return runInNewContext(
    script.slice(0, script.indexOf("function render()")) +
      "\n;({seller,valuation,examples,view,card,rank,today,offset,remember(x,s){states[x.id]={day:today(),rev:x.rev,...s}}})",
    { location: new URL("https://preview.invalid/") },
  );
}

test("paid work, refunds and seller closures are distinct", () => {
  const { seller, valuation, rank, today, view } = setup();
  const paid = valuation({
    issueNumber: 5,
    status: "paid",
    inventory: [],
    dueDate: today(),
  });
  assert.equal(rank(paid), 0);
  assert.notEqual(paid.id, seller({ issueNumber: 5 }).id);
  assert.ok(view(valuation({ refunded: true })).done);
  assert.ok(view(valuation({ status: "report-delivered" })).done);
  assert.ok(view(seller({ admin: { status: "won" } })).done);
  assert.ok(view(seller({ issueState: "closed" })).done);
});
test("a due date limits deferral and overdue work cannot be hidden indefinitely", () => {
  const { seller, view, today, remember, offset, card } = setup();
  const x = seller({ issueNumber: 2, admin: { nextFollowUp: offset(1) } });
  remember(x, { later: offset(3) });
  assert.ok(!view(x).later);
  remember(x, { later: offset(1) });
  assert.equal(view(x).later, offset(1));
  x.due = today();
  assert.doesNotMatch(card(x), /data-act="later"/);
  remember(x, { done: true, day: offset(-1) });
  assert.ok(!view(x).done);
});
test("review marks expire on updated enquiries, bookmarks survive", () => {
  const { examples, view, remember, offset } = setup();
  const [paid, x] = examples();
  remember(x, { done: true, saved: true });
  assert.ok(view(x).done);
  x.rev = "updated";
  assert.ok(!view(x).done);
  assert.ok(view(x).saved);
  remember(paid, { done: true, day: offset(-1) });
  assert.ok(!view(paid).done);
});
test("seller text is escaped and missing prices prompt a request", () => {
  const { seller, card } = setup();
  const x = seller({
    issueNumber: 9,
    contact: { name: "<img onerror=bad>" },
    items: [{ quantity: 2, partNumber: "<svg onload=bad>" }],
  });
  assert.doesNotMatch(card(x), /<img|<svg onload/);
  assert.match(x.draft, /what price/);
  assert.match(page, /noindex, nofollow/);
  assert.doesNotMatch(script, /method:\s*["'](POST|PATCH|DELETE|PUT)["']/i);
});
