# AO Direct stock integration — preview review

## Changes

The marketplace reads the existing public `https://www.automation-outlet.co.uk/api/stock` endpoint through `api/ao-stock.mjs`. It never receives shop GitHub, inventory, Stripe or administrative credentials. No shop API, inventory record, checkout code, product URL, sitemap or production environment has been changed.

AO Direct cards show current public price, quantity, condition and approved public images alongside independent adverts. Their buttons link directly to the shop's existing canonical `/stock/…` pages. Legacy products without a stored slug use the shop's existing fallback algorithm. AO stock gets no marketplace detail page or sitemap entry. VAT and delivery remain confirmed in the shop. Category mapping affects marketplace filtering only; exact shop condition text is preserved.

The seller filter offers All listings, AO Direct and Independent sellers. The existing browse data does not distinguish private and trade sellers, so the integration does not invent that distinction. Independent seller data cannot impersonate the AO Direct source, and AO items are never inserted into the seller database or editor.

## Refresh and failure behaviour

Out-of-stock items are excluded entirely, not displayed as sold cards. This applies to both seller types, catalogue groups, sitemap entries and independent equipment detail routes. Missing, invalid, zero or negative quantities and explicit sold/unavailable statuses are excluded. Independent availability is also refreshed every minute; an open advert disappears if it is no longer available.

Each page load, search, visible-tab return and 60-second visible-tab interval reads the stock adapter. It replaces the AO stock set, so removed, sold, inactive and zero-quantity items disappear after the source updates. Price and image changes replace the previous values. AO refreshes preserve an open independent advert.

The upstream shop endpoint already deducts reservations and sales. Its existing cache allows 60 seconds plus up to 300 seconds of stale-while-revalidate; with the marketplace refresh, a change can take approximately seven minutes to appear. The shop remains authoritative and rechecks availability during its checkout. This integration does not reserve stock or promise availability.

Feed failure, invalid JSON, non-JSON responses, timeouts and oversized responses remove AO cards and show an availability notice. Independent adverts continue through their existing data source. No stale AO snapshot is stored in a database, local storage or persistent cache. The adapter uses a fixed HTTPS URL, GET only, no credentials, no redirects, a five-second timeout and a two-megabyte response limit. Browser text is rendered with textContent; server HTML is escaped. Image URLs are limited to HTTPS on the shop or i.ebayimg.com, without URL credentials.

## Switch and release

`AO_DIRECT_STOCK_ENABLED` defaults to off and must equal `true` to make any stock requests. It is enabled only in the isolated `ao-marketplace-preview` project's Preview environment. To disable it, set it to `false` and redeploy that preview. Existing deployments retain their environment snapshot; this is a deployment switch, not an instantaneous remote control.

The development branch is `feature/ao-direct-stock-readonly`, based on `feature/ao-marketplace`. Review it against that branch, not main: the existing account app deliberately has preview-only host and development-database guards. Do not merge into main, change production settings or deploy to production before the user reviews this preview. A production release still needs the existing marketplace's separate launch and authentication review.

## Stock synchronisation checks

35 marketplace tests pass locally and during the isolated Vercel build. They cover stock mapping, live updates, deletion, sold/draft/zero-quantity filtering, duplicate records, unsafe images, malformed/oversized responses, the default-off switch, failure handling, independent/AO merging, seller filtering, part-number search, sorting, HTML escaping, canonical links and sitemap exclusion. Existing authentication, CSV, listing validation, catalogue and QR tests also pass.

The deployed adapter returned 122 available AO products on 2 December 2026. This is a live read, not a seeded stock snapshot.

## Shop regression checks

All 128 existing shop tests pass after generating the site and sitemap. They include checkout, shipping, reservation ledger, orders, webhooks, refunds, stock delivery and SEO coverage. The Windows build generated the pages successfully but its Python subprocess could not launch Node for the final verification step; those tests were run directly and passed. Generated shop files were excluded from this change.

Browser navigation from the preview to Allen-Bradley 1769-IQ16 opened the existing shop URL, showed £30.00, the expected canonical tag and Product structured data, and retained the Add to basket control. No payment, stock reservation or real order was created. Production remained deployment `dpl_FqXLb7RNTMrvDtXDYWrSFrxUqzRy`, commit `9677e139f9876e64db7dd35429ba5fda10291652`.

## Security checks

The stock adapter rejects POST, PATCH, PUT, DELETE and OPTIONS without fetching upstream. Its responses use no-store, nosniff and noindex. The preview retains Vercel access protection and noindex/nofollow/noarchive headers. No service key or shop administrative credential is copied into the preview. There are no database migrations, permission changes or write calls in this integration.

Automatic approval review rejected creating an anyone-with-the-link preview share URL. The preview remains protected; reviewers should use their existing Vercel access. Browser checks used the existing authenticated browser session.

## Mobile checks

Deployed preview checked at 320, 390, 768 and 1440-pixel viewport widths. No horizontal card overflow was observed. Public stock photographs loaded. Seller filtering and punctuation-insensitive search worked; `1769IQ16` returned one matching AO Direct card with the canonical shop destination.

## Remaining limits

There are currently no published independent adverts visible anonymously in this development database. Mixed listing and independent-survival behaviour were therefore tested with fixtures, not by creating or publishing synthetic customer adverts. Real purchases and signed-in customer message flows were not exercised. Production rollout remains awaiting user review and the existing marketplace release gates.
