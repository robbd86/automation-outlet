const pounds = new Intl.NumberFormat("en-GB", {style: "currency", currency: "GBP"});
const normalise = value => String(value ?? "").toUpperCase().replace(/[\s\-–—]+/g, "");
const slugify = value => String(value ?? "").toLowerCase()
  .replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 120);

export function exactMatches(products, part) {
  const key = normalise(part);
  if (!key || !/[A-Z0-9]/.test(key)) return [];
  const seen = new Set();
  const matches = [];
  for (const product of products) {
    if (!product || product.status !== "active" ||
        !Number.isSafeInteger(product.quantity) || product.quantity < 1 ||
        normalise(product.partNumber) !== key) continue;
    const slug = slugify(product.slug) || slugify([product.brand, product.partNumber].filter(Boolean).join("-"));
    if (!slug || seen.has(slug)) continue;
    seen.add(slug);
    matches.push({
      title: product.title || [product.brand, product.partNumber].filter(Boolean).join(" "),
      condition: product.condition || "See listing for condition",
      price: Number.isFinite(product.priceGbp) && product.priceGbp > 0 ? pounds.format(product.priceGbp) : "See listing for price",
      href: "/stock/" + slug
    });
  }
  return matches;
}

export function bindPartFinder(doc, {load = fetch, go = url => location.assign(url), timeoutMs = 3500} = {}) {
  const form = doc.getElementById("growthPartFinder");
  const input = doc.getElementById("growthPartNumber");
  const status = doc.getElementById("growthPartStatus");
  const results = doc.getElementById("growthPartResults");
  if (!form || !input || !status || !results) return;
  let pending;
  function reset() {
    pending?.abort();
    pending = undefined;
    status.textContent = "";
    results.replaceChildren();
    results.hidden = true;
  }
  input.addEventListener("input", reset);
  form.addEventListener("submit", async event => {
    event.preventDefault();
    reset();
    const part = input.value.trim();
    if (!part || part.length > 100) {
      status.textContent = "Enter the full manufacturer part number.";
      input.focus();
      return;
    }
    const request = new AbortController();
    pending = request;
    status.textContent = "Checking AO stock…";
    const timer = setTimeout(() => request.abort(), timeoutMs);
    const sourcing = () => go("/obsolete-parts-sourcing.html?part=" + encodeURIComponent(part) + "#find-part");
    try {
      const response = await load("/api/stock", {signal: request.signal, cache: "no-store"});
      if (!response.ok) throw new Error("Stock lookup unavailable");
      const data = await response.json();
      if (!Array.isArray(data?.products)) throw new Error("Stock lookup unavailable");
      if (pending !== request) return;
      if (request.signal.aborted) throw new Error("Stock lookup timed out");
      const matches = exactMatches(data.products, part);
      if (!matches.length) {
        status.textContent = "No exact match in AO stock. Opening the sourcing enquiry…";
        sourcing();
        return;
      }
      for (const match of matches) {
        const row = doc.createElement("li");
        const title = doc.createElement("strong");
        const details = doc.createElement("p");
        const link = doc.createElement("a");
        title.textContent = match.title;
        details.textContent = match.price + " · " + match.condition + " · Listed in stock";
        link.href = match.href;
        link.textContent = "View buying options";
        link.setAttribute("aria-label", "View buying options for " + match.title);
        row.append(title, details, link);
        results.append(row);
      }
      results.hidden = false;
      status.textContent = matches.length === 1 ? "1 exact match in AO stock." : matches.length + " exact matches in AO stock.";
    } catch {
      if (pending !== request) return;
      status.textContent = "Couldn’t check AO stock. Opening the sourcing enquiry…";
      sourcing();
    } finally {
      clearTimeout(timer);
      if (pending === request) pending = undefined;
    }
  });
}

if (typeof document !== "undefined") bindPartFinder(document);
