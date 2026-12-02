#!/usr/bin/env python3
"""Generates the Automation Outlet multi-page site.
Run:  python3 build.py
Edit content here, not in the generated .html files.
"""
import os
from pathlib import Path

_agent_file = Path("lib/agents-handler.mjs")
if _agent_file.exists():
    _agent_source = _agent_file.read_text(encoding="utf-8")
    _agent_source = _agent_source.replace(
        '      environment: { type: "none" },',
        '      environment: { type: "none" },\n      input: task,',
        1,
    )

    _event_start = _agent_source.find('  await openai(`/agents/sessions/${encodeURIComponent(session.id)}/events`, {')
    _event_end_marker = '\n\n  return json(response, 202, {'
    if _event_start >= 0:
        _event_end = _agent_source.find(_event_end_marker, _event_start)
        if _event_end >= 0:
            _agent_source = _agent_source[:_event_start] + _agent_source[_event_end + 2:]

    _agent_source = _agent_source.replace(
        '    status: "in_progress",',
        '    status: session.status || "in_progress",',
        1,
    )
    _agent_file.write_text(_agent_source, encoding="utf-8")


WA = "447849506371"
NOINDEX = ''
BLOCK = lambda n: open(f'_blocks/{n}.html').read()

NAV = [
    ("Sell to us", "/sell-surplus.html"),
    ("Consignment", "/consignment.html"),
    ("Buy stock", "/buy-stock.html"),
    ("Obsolete parts", "/obsolete-parts-sourcing.html"),
    ("Services", "/services.html"),
    ("Marketplace", "/marketplace.html"),
    ("Contact", "/contact.html"),
]

FOOTER_LINKS = [
    ("Consignment / managed resale", "/consignment.html"),
    ("Sell surplus PLCs", "/sell-surplus-plcs.html"),
    ("Sell control panels", "/sell-control-panels.html"),
    ("Factory clearance", "/factory-clearance.html"),
    ("Obsolete parts sourcing", "/obsolete-parts-sourcing.html"),
    ("PLC &amp; HMI programming", "/plc-programming.html"),
    ("Bench testing", "/bench-testing.html"),
    ("Stock valuation", "/surplus-stock-valuation.html"),
    ("Terms of sale", "/terms.html"),
    ("Returns &amp; refunds", "/returns.html"),
    ("Marketplace", "/marketplace.html"),
    ("Privacy notice", "/privacy.html"),
]

WA_SVG = '<svg viewBox="0 0 32 32"><path d="M16.004 3C9.383 3 4 8.383 4 15.004c0 2.65.867 5.107 2.334 7.096L4.06 28.939l7.05-2.23a11.94 11.94 0 0 0 4.895 1.042C22.625 27.75 28 22.367 28 15.746 28 8.383 22.625 3 16.004 3zm0 21.938a9.9 9.9 0 0 1-5.045-1.377l-.361-.214-3.742 1.184 1.207-3.65-.235-.375a9.88 9.88 0 0 1-1.516-5.256c0-5.47 4.452-9.922 9.926-9.922 5.47 0 9.922 4.452 9.922 9.926 0 5.47-4.452 9.684-10.156 9.684zm5.443-7.403c-.298-.15-1.765-.87-2.039-.969-.273-.1-.472-.149-.671.149-.198.298-.77.968-.944 1.166-.174.199-.348.224-.646.075-.298-.15-1.259-.464-2.398-1.48-.887-.79-1.485-1.767-1.66-2.065-.173-.298-.018-.459.131-.607.134-.134.298-.348.447-.522.15-.174.199-.298.298-.497.1-.198.05-.372-.025-.521-.074-.15-.67-1.617-.919-2.214-.242-.58-.487-.501-.67-.51l-.571-.01c-.198 0-.521.074-.794.372-.273.298-1.042 1.018-1.042 2.484 0 1.465 1.067 2.881 1.216 3.08.149.198 2.099 3.205 5.085 4.494.71.307 1.264.49 1.696.628.712.226 1.36.194 1.873.118.571-.085 1.765-.722 2.014-1.42.248-.696.248-1.293.173-1.418-.074-.124-.272-.198-.57-.347z"/></svg>'


def nav_html(active):
    links = "".join(
        f'<a href="{href}"{" style=\"color:var(--white)\"" if href == active else ""}>{label}</a>'
        for label, href in NAV)
    mob = "".join(f'<a href="{href}">{label}</a>' for label, href in NAV)
    engineering = active == "/services.html"
    cta_href = "/engineering-quote.html" if engineering else "/sell-surplus.html"
    cta_label = "Discuss engineering work" if engineering else "Get a surplus offer"
    return f'''<header>
  <div class="wrap nav">
    <a href="/" class="logo"><span class="gear">&#9881;</span>Automation <span>Outlet</span></a>
    <nav class="nav-links">
      {links}
      <a href="{cta_href}" class="btn">{cta_label}</a>
    </nav>
    <button class="nav-toggle" id="navToggle" aria-label="Open menu" aria-expanded="false">
      <span></span><span></span><span></span>
    </button>
  </div>
  <nav class="mobile-menu" id="mobileMenu">
    {mob}
    <a href="{cta_href}" class="btn big">{cta_label}</a>
  </nav>
</header>'''


def footer_html():
    links = " &middot; ".join(f'<a href="{h}">{l}</a>' for l, h in FOOTER_LINKS)
    return f'''<footer>
  <div class="wrap foot">
    <div>
      <div class="logo"><span class="gear">&#9881;</span>Automation <span>Outlet</span></div>
      <p style="margin-top:.5rem">Industrial automation solutions &middot; Cambridgeshire, UK</p>
      <p style="margin-top:.4rem;font-size:.82rem">Areas we cover: Cambridgeshire, Bedfordshire &amp; East Anglia &mdash; with collection and remote support available UK-wide.</p>
      <p style="margin-top:.6rem">&#128241; <a href="https://wa.me/{WA}">07849 506371 (WhatsApp)</a> &nbsp;&middot;&nbsp; &#9993; <a href="mailto:info@automation-outlet.co.uk">info@automation-outlet.co.uk</a></p>
    </div>
    <div class="foot-badges">
      <span>&#128222; Fast response</span>
      <span>&#9993; No obligation</span>
      <span>&#127468;&#127463; UK wide service</span>
    </div>
  </div>
  <div class="wrap" style="margin-top:1.4rem;padding-top:1.2rem;border-top:1px solid var(--line);font-size:.82rem;color:var(--grey)">
    {links}
  </div>
</footer>'''


def page(slug, title, desc, body, active=None, wa_text="Hi%2C%20I%27d%20like%20a%20quote", extra_js=""):
    canonical = "https://www.automation-outlet.co.uk/" + ("" if slug == "index" else slug + ".html")
    html = f'''<!DOCTYPE html>
<html lang="en-GB">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>{title}</title>
<meta name="description" content="{desc}">
<link rel="canonical" href="{canonical}">
{NOINDEX}
<meta property="og:type" content="website">
<meta property="og:site_name" content="Automation Outlet">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
<meta property="og:url" content="{canonical}">
<meta property="og:locale" content="en_GB">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700;800&family=Barlow:wght@400;500;600;700&family=IBM+Plex+Mono:wght@400;500&display=swap" rel="stylesheet">
<link rel="stylesheet" href="/styles.css">
</head>
<body>

{nav_html(active or ("/" if slug == "index" else "/" + slug + ".html"))}

<main>
{body}
</main>

{footer_html()}

<a class="wa-float" href="https://wa.me/{WA}?text={wa_text}" target="_blank" rel="noopener" aria-label="Chat on WhatsApp">
  {WA_SVG}
</a>

<script>
const navToggle = document.getElementById("navToggle");
const mobileMenu = document.getElementById("mobileMenu");
navToggle.addEventListener("click", () => {{
  const open = mobileMenu.classList.toggle("open");
  navToggle.setAttribute("aria-expanded", open ? "true" : "false");
}});
const FORM_ENDPOINT = "https://formspree.io/f/xqevvvll";
{extra_js}
</script>
</body>
</html>
'''
    fname = ("index" if slug == "index" else slug) + ".html"
    open(fname, "w").write(html)
    return fname


def hero(eyebrow, h1, intro, ctas, note=""):
    btns = "".join(
        f'<a href="{h}" class="btn big{" ghost" if i else ""}"{" target=_blank rel=noopener" if h.startswith("http") else ""}>{l}</a>'
        for i, (l, h) in enumerate(ctas))
    n = f'<div class="hero-note">{note}</div>' if note else ""
    return f'''<div class="hero" style="padding:3.8rem 0 3.2rem">
  <div class="wrap">
    <div class="eyebrow">{eyebrow}</div>
    <h1 style="font-size:clamp(2.2rem,6vw,3.9rem)">{h1}</h1>
    <p>{intro}</p>
    <div class="hero-ctas">{btns}</div>
    {n}
  </div>
</div>'''


def steps(items, heading=None):
    head = f'<div class="sec-head"><h2>{heading}</h2></div>' if heading else ""
    cards = "".join(f'<div class="step"><div class="n">{n}</div><h3>{h}</h3><p>{p}</p></div>' for n, h, p in items)
    return f'<section style="padding:3.2rem 0"><div class="wrap">{head}<div class="steps">{cards}</div></div></section>'


def prose(heading, paras):
    body = "".join(f'<p style="color:var(--grey);max-width:720px;margin-bottom:1rem">{p}</p>' for p in paras)
    return f'<section style="padding:2.6rem 0"><div class="wrap"><div class="sec-head"><h2>{heading}</h2></div>{body}</div></section>'


def faq(qas):
    items = "".join(f'<div class="step"><h3 style="font-size:1.15rem">{q}</h3><p>{a}</p></div>' for q, a in qas)
    return f'<section style="padding:2.6rem 0"><div class="wrap"><div class="sec-head"><h2>Common <span>questions</span></h2></div><div class="steps">{items}</div></div></section>'


def cta_band(h2, p, label, href):
    return f'''<section class="quote" style="padding:3.2rem 0">
  <div class="wrap">
    <div class="sec-head"><h2>{h2}</h2><p>{p}</p></div>
    <a href="{href}" class="btn big">{label}</a>
    <p class="services-note" style="margin-top:1.2rem">Or message us on <a href="https://wa.me/{WA}">WhatsApp &mdash; 07849 506371</a> &middot; <a href="mailto:info@automation-outlet.co.uk">info@automation-outlet.co.uk</a></p>
  </div>
</section>'''


def cards(items):
    """items: (title, blurb, link_label, href)"""
    c = "".join(
        f'<div class="path"><h3>{t}</h3><p>{b}</p><a class="link" href="{h}">{l} &rarr;</a></div>'
        for t, b, l, h in items)
    return f'<section style="padding:2.8rem 0"><div class="wrap"><div class="paths" style="margin:0">{c}</div></div></section>'


# ---------------------------------------------------------------- PAGES

TICKER = '''<div class="ticker" aria-hidden="true">
  <div class="ticker-track mono">
    <b>6ES7 315-2AG10</b> SIEMENS S7-300 CPU &nbsp;&middot;&nbsp; <b>NX1P2-1140DT</b> OMRON MACHINE CONTROLLER &nbsp;&middot;&nbsp; <b>1756-L61</b> ALLEN-BRADLEY CONTROLLOGIX &nbsp;&middot;&nbsp; <b>FX5U-32MT/ESS</b> MITSUBISHI IQ-F &nbsp;&middot;&nbsp; <b>6AV2 124-0GC01</b> SIMATIC HMI TP700 &nbsp;&middot;&nbsp; <b>ACS580-01</b> ABB DRIVE &nbsp;&middot;&nbsp; <b>25B-D010N104</b> POWERFLEX 525 &nbsp;&middot;&nbsp; <b>CJ2M-CPU31</b> OMRON CJ2 &nbsp;&middot;&nbsp; <b>6ES7 315-2AG10</b> SIEMENS S7-300 CPU &nbsp;&middot;&nbsp; <b>NX1P2-1140DT</b> OMRON MACHINE CONTROLLER &nbsp;&middot;&nbsp; <b>1756-L61</b> ALLEN-BRADLEY CONTROLLOGIX &nbsp;&middot;&nbsp; <b>FX5U-32MT/ESS</b> MITSUBISHI IQ-F &nbsp;&middot;&nbsp; <b>6AV2 124-0GC01</b> SIMATIC HMI TP700 &nbsp;&middot;&nbsp; <b>ACS580-01</b> ABB DRIVE &nbsp;&middot;&nbsp; <b>25B-D010N104</b> POWERFLEX 525 &nbsp;&middot;&nbsp; <b>CJ2M-CPU31</b> OMRON CJ2 &nbsp;&middot;&nbsp;
  </div>
</div>'''

TRUST = '''<section style="padding:2.4rem 0">
  <div class="wrap">
    <div class="trust">
      <div><h4>Engineer-run</h4><p>Industrial controls experience behind every stock and sourcing enquiry.</p></div>
      <div><h4>Clear test status</h4><p>Tested, untested and parts-or-repair equipment is labelled clearly.</p></div>
      <div><h4>UK stock + sourcing</h4><p>Buy AO-held stock or ask us to check our wider supplier network.</p></div>
      <div><h4>Fast human response</h4><p>Send a part number and deal with someone who understands the equipment.</p></div>
    </div>
  </div>
</section>'''

# ---- HOME (landing page, not a scroll) ----
home_body = (
    BLOCK('marketplace_banner')
    + TICKER
    + hero("Industrial Automation Parts &middot; Obsolescence Support &middot; UK Wide",
           "Find the <em>automation part</em> you need. Fast.",
           "<strong>Search AO stock or send us the exact part number.</strong> We supply new, used and obsolete PLCs, HMIs, drives and controls from our own stock and a growing supplier network. Engineer-run, with clear condition and test status on every item.",
           [("Browse stock", "/buy-stock.html"), ("Source a part", "/obsolete-parts-sourcing.html")],
           '''<form action="/buy-stock.html#stock" method="get" role="search" style="margin-top:1rem"><label for="homePartSearch">Search by part number</label><div style="display:flex;flex-wrap:wrap;gap:.6rem;margin-top:.5rem"><input id="homePartSearch" name="q" type="search" placeholder="e.g. 6ES7, 1756, CJ2M, PowerFlex..." style="flex:1;min-width:0;max-width:30rem" required><button class="btn" type="submit">Search AO stock</button></div></form>''')
    + cards([
        ("Buying <span>parts?</span>",
         "Search current AO stock with clear condition, test status and pricing. If it is on our shelf, move straight to purchase or enquiry.",
         "Search AO stock", "/buy-stock.html"),
        ("Can't find <span>the part?</span>",
         "Send us the exact part number. We check our own stock, supplier network and surplus channels for obsolete and hard-to-find automation equipment.",
         "Source a part", "/obsolete-parts-sourcing.html"),
        ("Selling <span>surplus?</span>",
         "Turn redundant PLCs, HMIs, drives and control stock into cash or let us market suitable items through our managed resale routes.",
         "Sell surplus", "/sell-surplus.html"),
    ])
    + BLOCK('home_featured')
    + TRUST
    + cards([
        ("Stock <span>alerts</span>",
         "Tell us the manufacturers and part numbers you buy. When suitable stock reaches AO or our network, you can hear about it without relying on marketplace searches.",
         "Join buyer alerts", "/buyer-alerts.html"),
        ("Critical spares <span>planning</span>",
         "Remote reviews of PLC, HMI, drive and controls inventories to identify obsolete, difficult-to-source and production-critical gaps.",
         "Critical spares audit", "/critical-spares-audit.html"),
        ("Engineering <span>services</span>",
         "PLC and HMI programming, bench testing, obsolescence reviews and controls support from an engineer-run business.",
         "See our services", "/services.html"),
    ])
    + cta_band("Need a part that is <span>not listed?</span>",
               "Send the manufacturer and exact part number. We'll check AO stock and our sourcing network and come back with the best route we can find.",
               "Request a part", "/obsolete-parts-sourcing.html")
)
page("index",
     "Industrial Automation Parts &amp; Obsolete PLC Sourcing UK | Automation Outlet",
     "Buy or source new, used and obsolete industrial automation parts in the UK. Search Automation Outlet stock or request hard-to-find Siemens, Allen-Bradley, Omron, Mitsubishi and drive parts.",
     home_body, active="/", wa_text="Hi%2C%20I%27d%20like%20to%20talk%20about%20automation%20equipment")

# ---- SELL TO US (hosts the multi-line sell form) ----
sell_body = (
    hero("Sell to us &middot; UK wide",
         "Sell your <em>surplus automation equipment</em>",
         "PLCs, HMIs, drives, control panels and spares-store stock &mdash; working, untested or faulty. Tell us what you have and the price you want, then choose an outright trade sale, managed consignment or brokerage route.",
         [("List your items", "#sell-form"), ("Consignment", "/consignment.html"), ("WhatsApp us", f"https://wa.me/{WA}?text=Hi%2C%20I%27ve%20got%20surplus%20equipment%20to%20sell")])
    + BLOCK('buygrid')
    + BLOCK('how')
    + BLOCK('sell_form_section')
    + BLOCK('brands')
    + cards([
        ("Sell surplus <span>PLCs</span>", "Siemens, Allen-Bradley, Omron, Mitsubishi and more &mdash; any condition.", "PLC buying guide", "/sell-surplus-plcs.html"),
        ("Sell control <span>panels</span>", "We price on the kit inside, not scrap weight &mdash; and we collect.", "Panel buying guide", "/sell-control-panels.html"),
        ("Factory <span>clearance</span>", "Site closing or line decommissioned? One price for the lot.", "Clearance service", "/factory-clearance.html"),
    ])
)
page("sell-surplus",
     "Sell Surplus Automation Equipment UK &mdash; Cash Paid, Free Collection | Automation Outlet",
     "Sell surplus PLCs, HMIs, drives and control panels to Automation Outlet. Submit your stock details and required price for outright trade purchase, consignment or brokerage.",
     sell_body, wa_text="Hi%2C%20I%27ve%20got%20surplus%20equipment%20to%20sell",
     extra_js=BLOCK('sellform_js'))

# ---- CONSIGNMENT / MANAGED RESALE ----
consignment_body = (
    hero("Consignment &middot; managed resale &middot; UK wide",
         "Get more from <em>surplus automation stock</em>",
         "Keep ownership of suitable PLCs, HMIs, drives and controls while Automation Outlet markets them to industrial buyers. Our standard arrangement gives the seller <strong>80% of net sale proceeds</strong> and Automation Outlet 20%.",
         [("Submit stock for review", "#consignment-form"), ("Sell outright instead", "/sell-surplus.html")],
         "No upfront listing fee. In many cases the stock can remain at your premises until it sells.")
    + cards([
        ("Keep <span>80%</span>", "Our standard consignment share gives you 80% of net sale proceeds. AO earns 20% for marketing, buyer handling and managing the transaction.", "Start a consignment", "#consignment-form"),
        ("Keep the <span>stock</span>", "Seller-held consignment means suitable stock can stay with you until a buyer is secured, avoiding unnecessary collection and storage.", "How it works", "#consignment-how"),
        ("We do the <span>selling</span>", "We create listings, handle enquiries, negotiate with buyers and market suitable stock through AO, eBay and direct trade contacts.", "Send your stock", "#consignment-form"),
        ("No sale, no <span>commission</span>", "There is no upfront AO commission. We earn our share when an item sells. Any unusual third-party costs are agreed before listing.", "Review the terms", "#consignment-terms"),
    ])
    + '<div id="consignment-how"></div>'
    + steps([
        ("STEP 01", "Send the stock", "Upload a spreadsheet, add a few part numbers or send photos. We first identify what is genuinely worth marketing."),
        ("STEP 02", "We review the market", "AO checks realistic resale values, demand and likely selling times rather than relying on optimistic asking prices."),
        ("STEP 03", "Agree the arrangement", "We confirm the stock, listing approach and seller share before anything is marketed."),
        ("STEP 04", "AO markets it", "We handle listings, buyer enquiries and negotiation. Suitable stock can remain at your premises while it is for sale."),
        ("STEP 05", "Get paid", "When cleared buyer funds are received, the seller is paid their agreed share. Our standard seller share is 80% of net sale proceeds."),
    ], "How consignment <span>works</span>")
    + prose("Why use <span>consignment?</span>", [
        "An outright trade purchase has to leave enough margin for testing, storage, selling fees, warranty risk and slow-moving stock. Consignment removes much of that upfront resale risk, so suitable equipment can often target a stronger seller return.",
        "It works particularly well for genuine industrial automation stock with identifiable part numbers: PLCs, HMIs, drives, servo equipment, safety hardware, I/O, power supplies and obsolete spares.",
        "Not every item is suitable. We would rather decline weak or extremely slow-moving stock than fill your consignment list with equipment that is unlikely to sell."
    ])
    + BLOCK('consignment_form_section')
    + '<section id="consignment-terms" style="padding:3.2rem 0"><div class="wrap"><div class="sec-head"><h2>Simple <span>commercial terms</span></h2><p>The exact scope is agreed before listings go live.</p></div><div class="steps"><div class="step"><div class="n">OWNERSHIP</div><h3>You retain ownership</h3><p>The stock remains yours until it sells. Seller-held stock can stay at your premises where practical.</p></div><div class="step"><div class="n">COMMISSION</div><h3>Standard 80 / 20 split</h3><p>The seller receives 80% of net sale proceeds and Automation Outlet receives 20%. Any unavoidable third-party costs are agreed in advance.</p></div><div class="step"><div class="n">PAYMENT</div><h3>Paid after cleared funds</h3><p>Seller payment is made after cleared buyer funds are received, within up to 10 business days. This allows for payment-provider settlement, buyer issues and transaction checks where applicable.</p></div><div class="step"><div class="n">FULFILMENT</div><h3>Ship within 2 business days</h3><p>For seller-held stock, dispatch is expected within 2 business days of sale unless a different timescale is agreed in advance. AO can arrange a carrier where agreed.</p></div><div class="step"><div class="n">LISTING PERIOD</div><h3>30-day rolling exclusivity</h3><p>Our standard arrangement uses a 30-day rolling exclusive marketing period so AO is not being undercut while actively selling the stock.</p></div></div></div></section>'
    + faq([
        ("Do I have to send the stock to Automation Outlet?", "Not necessarily. For suitable consignments, the stock can remain with you and ship directly to the buyer or via an agreed AO carrier once sold."),
        ("Can I send a spreadsheet instead of entering every item?", "Yes. Upload an existing Excel, CSV or PDF list. A rough list is fine as long as part numbers and quantities can be identified."),
        ("What if I also want a cash offer?", "Use our Sell to us page instead. We can compare an immediate trade purchase with managed resale when both routes make commercial sense."),
        ("Does every item get listed?", "No. AO reviews demand, resale value and likely selling time first. We focus on stock with a realistic route to a buyer.")
    ])
)
page("consignment",
     "Industrial Automation Consignment UK | Sell PLCs, HMIs & Drives | Automation Outlet",
     "Consign surplus PLCs, HMIs, drives and industrial automation stock with Automation Outlet. Standard 80/20 managed resale, seller-held stock available and no upfront commission.",
     consignment_body, wa_text="Hi%2C%20I%27d%20like%20to%20discuss%20consigning%20automation%20stock",
     extra_js=BLOCK('consignmentform_js'))

# ---- BUY STOCK ----
buy_body = (
    hero("Buy &middot; new, used &amp; surplus",
         "Buy <em>automation</em> parts",
         "Browse PLCs, HMIs, drives and industrial automation spares currently available. Every listing states exactly what has been tested, the condition and what is included.",
         [("Browse current stock", "#stock"), ("Ask us to source a part", "/obsolete-parts-sourcing.html")])
    + steps([
        ("CONDITION", "Know what you are buying", "Each listing states its condition and test status. Untested and parts-or-repair equipment is labelled separately from tested working stock."),
        ("PRICED", "A fraction of list", "Surplus and used kit at sensible money, without OEM lead times or new-build pricing."),
        ("OBSOLETE", "The stuff nobody stocks", "Legacy processors, discontinued HMIs and end-of-life drives &mdash; the parts that keep older lines running."),
    ], "Why buy <span>from us</span>")
    + BLOCK('brands')
    + cta_band("Can't see what you <span>need?</span>",
               "Most of our stock never makes it to a listing. Tell us the part number and we'll check the shelf and our network.",
               "Ask us to source it", "/obsolete-parts-sourcing.html")
)
page("buy-stock",
     "Buy Used &amp; Surplus PLCs, HMIs and Drives UK | Automation Outlet",
     "Buy new, used and surplus industrial automation parts &mdash; PLCs, HMIs, drives. Obsolete and hard-to-find parts a speciality. UK despatch.",
     buy_body, wa_text="Hi%2C%20I%27m%20looking%20for%20a%20part")

# ---- SERVICES hub ----
services_body = (
    hero("Engineering services",
         "PLC programming, HMI &amp; <em>control panels</em>",
         "Industrial controls engineering for manufacturers and machine builders. PLC programming, HMI upgrades, fault diagnosis and control panel builds — with project scope agreed by an experienced factory-floor engineer.",
         [("Discuss a job", "/engineering-quote.html"), ("WhatsApp us", f"https://wa.me/{WA}?text=Hi%2C%20I%27d%20like%20to%20discuss%20a%20job")])
    + BLOCK('services').replace('<a href="#quote">Get in touch</a>', '<a href="/engineering-quote.html">Get in touch</a>')
    + cards([
        ("PLC <span>programming</span>", "Defined PLC changes and diagnostics using TIA Portal, Sysmac Studio, CX-One, GX Works2/3 and Studio 5000 where appropriate.", "View PLC services", "/plc-programming.html"),
        ("HMI <span>development</span>", "Operator screens, diagnostics and upgrades for industrial machinery.", "View HMI services", "/hmi-programming.html"),
        ("Control panel <span>design &amp; build</span>", "New panels, machine modifications, wiring, testing and agreed documentation.", "View panel builds", "/control-panel-design-build.html"),
        ("PLC <span>fault finding</span>", "Structured diagnostics for machine stops, network problems and PLC alarms.", "View fault finding", "/plc-fault-finding.html"),
    ])
    + cta_band("Got a controls <span>problem?</span>",
               "Describe the machine, the platform and the symptom &mdash; we'll tell you honestly whether it's a quick fix or a proper job.",
               "Get in touch", "/engineering-quote.html")
)
page("services",
     "PLC Programming, HMI &amp; Control Panel Builds UK | Automation Outlet",
     "PLC programming, Siemens TIA Portal, HMI upgrades, control panel design and build, and industrial fault finding. Cambridgeshire-based engineering support.",
     services_body, wa_text="Hi%2C%20I%27d%20like%20to%20discuss%20a%20job")

# ---- CONTACT (general quote form) ----
contact_body = (
    hero("Contact",
         "Parts &amp; stock <em>enquiries</em>",
         "Buying, sourcing or selling automation equipment? Send the relevant part numbers or stock details. For PLC/HMI programming, panels or fault finding, use the dedicated engineering enquiry form.",
         [("WhatsApp us", f"https://wa.me/{WA}?text=Hi%2C%20I%27d%20like%20a%20quote"), ("Email us", "mailto:info@automation-outlet.co.uk")])
    + BLOCK('quoteform')
    + TRUST
)
QUOTE_FORM_JS = '''const form = document.getElementById("quoteForm");
const statusEl = document.getElementById("formStatus");
const serviceQuery = new URLSearchParams(window.location.search).get("enquiry");
const enquiryField = form.querySelector('select[name="enquiry"]');
const formMode = form.dataset.enquiryMode || "stock";
const engineeringEnquiryTypes = new Set([
  "plc programming", "hmi programming", "remote fault-finding",
  "control panel design / build", "bench testing / report",
  "automation obsolescence audit", "critical spares audit",
  "controls disaster recovery audit", "engineering consultancy / audits",
  "other engineering work"
]);
if (formMode === "stock" && serviceQuery && engineeringEnquiryTypes.has(serviceQuery.trim().toLowerCase())) {
  window.location.replace("/engineering-quote.html" + window.location.search + "#quote");
}
const engineeringAlias = {
  "automation obsolescence audit": "Engineering consultancy / audits",
  "critical spares audit": "Engineering consultancy / audits",
  "controls disaster recovery audit": "Engineering consultancy / audits"
};
const effectiveQuery = engineeringAlias[serviceQuery?.trim().toLowerCase()] || serviceQuery;

if (effectiveQuery && enquiryField) {
  const requestedOption = Array.from(enquiryField.options).find(option => option.value.toLowerCase() === effectiveQuery.toLowerCase());
  if (requestedOption) enquiryField.value = requestedOption.value;
}

const submitBtn = form.querySelector("button[type=submit]");

// Keep the hard blocklist deliberately narrow: only identities confirmed as fraudulent.
// Everything else is still delivered, with suspicious procurement/credit wording merely flagged for review.
const blockedDomains = new Set(["danthermgroups.com"]);
const blockedPhones = new Set(["07828705752"]);

function emailDomain(value) {
  const parts = String(value || "").trim().toLowerCase().split("@");
  return parts.length === 2 ? parts[1].replace(/\.$/, "") : "";
}

function normalisePhone(value) {
  let digits = String(value || "").replace(/\D/g, "");
  if (digits.startsWith("44")) digits = "0" + digits.slice(2);
  return digits;
}

function reviewReasons(data) {
  const text = [
    data.get("details") || "",
    data.get("company") || "",
    data.get("enquiry") || ""
  ].join(" ").toLowerCase();

  const reasons = [];
  if (/\bnet\s*(30|45|60|90)\b/.test(text)) reasons.push("credit terms mentioned");
  if (/\b(payment terms?|credit account|upon (satisfactory )?delivery|procurement director|vendor registration|official quotation)\b/.test(text)) {
    reasons.push("procurement / post-delivery payment wording");
  }
  return [...new Set(reasons)];
}

form.addEventListener("submit", async function(e){
  e.preventDefault();

  const data = new FormData(form);
  const domain = emailDomain(data.get("email"));
  const phone = normalisePhone(data.get("phone"));

  // Silently accept known scam submissions so the sender is not encouraged to keep changing details.
  if (blockedDomains.has(domain) || blockedPhones.has(phone)) {
    form.reset();
    statusEl.style.color = "var(--blue-bright)";
    statusEl.textContent = "Thanks — your details are on their way. We'll be in touch, usually the same working day.";
    return;
  }

  const reasons = reviewReasons(data);
  if (reasons.length) {
    data.append("ao_review", "CHECK BEFORE OFFERING CREDIT OR SHIPPING: " + reasons.join("; "));
    const subject = String(data.get("_subject") || "Automation Outlet — general enquiry");
    data.set("_subject", "[REVIEW] " + subject);
  } else {
    data.append("ao_review", "No automated fraud flags");
  }

  statusEl.style.color = "";
  statusEl.textContent = "Sending…";
  submitBtn.disabled = true;

  try {
    const res = await fetch(FORM_ENDPOINT, {method:"POST", body:data, headers:{"Accept":"application/json"}});
    if (res.ok) {
      form.reset();
      statusEl.style.color = "var(--blue-bright)";
      statusEl.textContent = "Thanks — your details are on their way. We'll be in touch, usually the same working day.";
    } else {
      statusEl.style.color = "#ff8080";
      statusEl.textContent = "Something went wrong — please email us directly at info@automation-outlet.co.uk.";
    }
  } catch (err) {
    statusEl.style.color = "#ff8080";
    statusEl.textContent = "Network error — please email us directly at info@automation-outlet.co.uk.";
  } finally {
    submitBtn.disabled = false;
  }
});'''

page("contact",
     "Contact Automation Outlet | Buy, Sell &amp; Source Automation Parts",
     "Contact Automation Outlet about surplus automation equipment, obsolete parts, stock purchasing and consignment. Engineering services have a separate enquiry route.",
     contact_body,
     extra_js=QUOTE_FORM_JS)

# ---- ENGINEERING ENQUIRIES (separate from buying and selling) ----
engineering_quote_body = (
    hero("Engineering services",
         "Discuss a <em>controls job</em>",
         "Need PLC or HMI software changes, a control panel build or help with a machine controls fault? Send a short description and we will review whether the work is suitable.",
         [("WhatsApp an engineer", f"https://wa.me/{WA}?text=Hi%2C%20I%27d%20like%20to%20discuss%20an%20engineering%20job")])
    + BLOCK('engineeringquote')
)
page("engineering-quote",
     "Request an Engineering Quote | PLC, HMI &amp; Control Panels | AO",
     "Enquire about PLC programming, HMI upgrades, control panel builds, Siemens TIA Portal support and factory controls fault finding. Clear, scoped engineering enquiries.",
     engineering_quote_body,
     active="/services.html",
     wa_text="Hi%2C%20I%27d%20like%20to%20discuss%20a%20controls%20job",
     extra_js=QUOTE_FORM_JS)


print("built:", sorted(f for f in os.listdir('.') if f.endswith('.html')))
