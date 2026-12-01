import marketplace from "../lib/marketplace-signup.mjs";
import quickCheckHandler from "../lib/obsolescence-check.mjs";
import quickCheckAdmin from "../lib/quick-check-admin.mjs";
import quickCheckUnsubscribe from "../lib/quick-check-unsubscribe.mjs";
import pilotRegistrationHandler from "../lib/pilot-registration.mjs";
const AIRTABLE_API = "https://api.airtable.com/v0";
const DEFAULT_FORMSPREE_ENDPOINT = "https://formspree.io/f/xqevvvll";

const SIGNUP_CONFIG = {
  "buyer-network": {
    tableEnv: "AIRTABLE_BUYERS_TABLE_ID",
    source: "Website Buyer Alerts",
    allowed: {
      buyer_type: ["End user / manufacturer", "Controls / systems integrator", "Maintenance / engineering company", "Industrial reseller / dealer", "Machine builder / OEM", "Other"],
      buying_volume: ["Individual replacement parts", "Small quantities", "Job lots / bulk stock", "Both individual parts and bulk lots"],
      categories: ["PLC / CPU", "HMI", "Drives", "Servo", "I/O", "Job lots"],
      condition: ["New or used", "New / unused only", "Used tested is fine", "Untested considered", "Faulty / repair stock considered"],
      preferred_contact: ["Email", "WhatsApp", "Phone", "Email or WhatsApp"],
      spend_band: ["Under £500", "£500–£2,000", "£2,000–£5,000", "£5,000–£15,000", "£15,000+", "Depends on the stock"],
    },
  },
  "supplier-network": {
    tableEnv: "AIRTABLE_SUPPLIERS_TABLE_ID",
    source: "Website Supplier Network",
    allowed: {
      supplier_type: ["Manufacturer / end user", "Electrical / controls contractor", "Machine builder / OEM", "Panel builder", "Maintenance / engineering company", "Liquidator / auctioneer", "Industrial reseller / dealer", "Other"],
      stock_types: ["PLC / CPU", "HMI", "Drives", "Servo", "Panels", "Clearances"],
      frequency: ["Occasionally / ad hoc", "A few times a year", "Monthly", "Regularly / ongoing", "Planning a one-off future clearance"],
      preferred_route: ["Open to the best option", "Outright cash purchase", "Selective purchase", "Managed resale / consignment"],
    },
  },
};

function json(response, status, body) {
  response.setHeader("Content-Type", "application/json; charset=utf-8");
  response.setHeader("Cache-Control", "no-store");
  return response.status(status).json(body);
}

function clean(value, max = 500) {
  return String(value ?? "").replace(/\0/g, "").trim().slice(0, max);
}

function cleanList(value, maxItems = 20, maxLength = 100) {
  const items = Array.isArray(value) ? value : value ? [value] : [];
  return [...new Set(items.map((item) => clean(item, maxLength)).filter(Boolean))].slice(0, maxItems);
}

function parseBody(body) {
  if (body && typeof body === "object") return body;
  if (typeof body === "string") return JSON.parse(body);
  return {};
}

function isEmail(value) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value) && value.length <= 200;
}

function allowedValue(value, choices) {
  return choices.includes(value) ? value : "";
}

function allowedList(values, choices) {
  return values.filter((value) => choices.includes(value));
}

export function normaliseSignup(raw) {
  const signupType = clean(raw?.signup_type, 40);
  const config = SIGNUP_CONFIG[signupType];
  if (!config) return { signupType, error: "Invalid signup type" };

  const signup = {
    signupType,
    website: clean(raw?.website, 200),
    name: clean(raw?.name, 120),
    company: clean(raw?.company, 160),
    email: clean(raw?.email, 200).toLowerCase(),
    phone: clean(raw?.phone, 50),
    consent: raw?.consent === true || clean(raw?.consent, 10).toLowerCase() === "yes",
  };

  if (signupType === "buyer-network") {
    Object.assign(signup, {
      buyerType: allowedValue(clean(raw?.buyer_type, 80), config.allowed.buyer_type),
      buyingVolume: allowedValue(clean(raw?.buying_volume, 100), config.allowed.buying_volume),
      categories: allowedList(cleanList(raw?.categories), config.allowed.categories),
      brands: clean(raw?.brands, 500),
      wantedParts: clean(raw?.wanted_parts, 2000),
      condition: allowedValue(clean(raw?.condition, 100), config.allowed.condition),
      preferredContact: allowedValue(clean(raw?.preferred_contact, 50), config.allowed.preferred_contact),
      countryRegion: clean(raw?.country_region, 160),
      spendBand: allowedValue(clean(raw?.spend_band, 80), config.allowed.spend_band),
    });
  } else {
    Object.assign(signup, {
      supplierType: allowedValue(clean(raw?.supplier_type, 100), config.allowed.supplier_type),
      region: clean(raw?.region, 160),
      stockTypes: allowedList(cleanList(raw?.stock_types), config.allowed.stock_types),
      brands: clean(raw?.brands, 500),
      frequency: allowedValue(clean(raw?.frequency, 100), config.allowed.frequency),
      preferredRoute: allowedValue(clean(raw?.preferred_route, 100), config.allowed.preferred_route),
      notes: clean(raw?.notes, 2000),
    });
  }
  return signup;
}

export function validateSignup(signup) {
  if (signup.error) return signup.error;
  if (!signup.name) return "Name is required";
  if (!isEmail(signup.email)) return "A valid email is required";
  if (!signup.consent) return "Consent is required";
  if (signup.signupType === "buyer-network" && (!signup.buyerType || !signup.buyingVolume || !signup.condition || !signup.preferredContact || !signup.spendBand)) {
    return "One or more buyer selections are invalid";
  }
  if (signup.signupType === "supplier-network" && (!signup.supplierType || !signup.frequency || !signup.preferredRoute)) {
    return "One or more supplier selections are invalid";
  }
  return "";
}

function airtableFields(signup) {
  const common = {
    Name: signup.name,
    Company: signup.company,
    Email: signup.email,
    "Phone / WhatsApp": signup.phone,
    Consent: true,
  };
  if (signup.signupType === "buyer-network") {
    return {
      ...common,
      "Buyer Type": signup.buyerType,
      "Typical Requirement": signup.buyingVolume,
      Categories: signup.categories,
      "Preferred Brands": signup.brands,
      "Wanted Parts / Ranges": signup.wantedParts,
      Condition: signup.condition,
      "Preferred Contact": signup.preferredContact,
      "Country / Region": signup.countryRegion,
      "Typical Opportunity Size": signup.spendBand,
      Source: "Website Buyer Alerts",
    };
  }
  return {
    ...common,
    "Supplier Type": signup.supplierType,
    Region: signup.region,
    "Stock Types": signup.stockTypes,
    Brands: signup.brands,
    "Availability Frequency": signup.frequency,
    "Preferred Route": signup.preferredRoute,
    Notes: signup.notes,
    Source: "Website Supplier Network",
  };
}

function airtableSettings(signupType) {
  const config = SIGNUP_CONFIG[signupType];
  return {
    token: process.env.AIRTABLE_ACCESS_TOKEN,
    baseId: process.env.AIRTABLE_BASE_ID,
    tableId: process.env[config.tableEnv],
  };
}

function airtableError(data, status) {
  const error = new Error(data?.error?.message || data?.error?.type || `Airtable request failed (${status})`);
  error.status = status >= 500 ? 502 : 500;
  error.airtableStatus = status;
  error.airtableType = data?.error?.type || "";
  return error;
}

async function upsertAirtable(signup) {
  const { token, baseId, tableId } = airtableSettings(signup.signupType);
  if (!token || !baseId || !tableId) {
    const missing = [
      !token && "AIRTABLE_ACCESS_TOKEN",
      !baseId && "AIRTABLE_BASE_ID",
      !tableId && (signup.signupType === "buyer-network" ? "AIRTABLE_BUYERS_TABLE_ID" : "AIRTABLE_SUPPLIERS_TABLE_ID"),
    ].filter(Boolean).join(", ");
    const error = new Error(`Network signup storage is not configured${missing ? `: missing ${missing}` : ""}`);
    error.status = 503;
    throw error;
  }
  const result = await fetch(`${AIRTABLE_API}/${encodeURIComponent(baseId)}/${encodeURIComponent(tableId)}`, {
    method: "PATCH",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      performUpsert: { fieldsToMergeOn: ["Email"] },
      records: [{ fields: airtableFields(signup) }],
    }),
  });
  const data = await result.json().catch(() => ({}));
  if (!result.ok) throw airtableError(data, result.status);
  return data;
}

async function initialiseCreatedRecord(signup, stored) {
  const recordId = stored.createdRecords?.[0];
  if (!recordId) return;

  const { token, baseId, tableId } = airtableSettings(signup.signupType);
  const result = await fetch(`${AIRTABLE_API}/${encodeURIComponent(baseId)}/${encodeURIComponent(tableId)}`, {
    method: "PATCH",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      records: [{
        id: recordId,
        fields: {
          Status: "New",
          "Signup Date": new Date().toISOString(),
        },
      }],
    }),
  });
  const data = await result.json().catch(() => ({}));
  if (!result.ok) throw airtableError(data, result.status);
}

async function notifyFormspree(raw, signup) {
  const endpoint = process.env.FORMSPREE_NETWORK_ENDPOINT || DEFAULT_FORMSPREE_ENDPOINT;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 4000);
  try {
    const result = await fetch(endpoint, {
      method: "POST",
      headers: { Accept: "application/json", "Content-Type": "application/json" },
      body: JSON.stringify({ ...raw, email: signup.email, signup_type: signup.signupType }),
      signal: controller.signal,
    });
    if (!result.ok) console.warn("Formspree notification failed", result.status);
  } catch (error) {
    console.warn("Formspree notification failed", error.message);
  } finally {
    clearTimeout(timeout);
  }
}


function adminAllowed(request) {
  const expected = clean(process.env.AO_DEAL_DESK_KEY, 500);
  const supplied = clean(request.headers?.["x-deal-desk-key"], 500);
  return Boolean(expected && supplied && expected === supplied);
}

async function listBuyerRecords() {
  const { token, baseId, tableId } = airtableSettings("buyer-network");
  if (!token || !baseId || !tableId) {
    const error = new Error("Buyer network storage is not configured");
    error.status = 503;
    throw error;
  }

  const buyers = [];
  let offset = "";
  do {
    const params = new URLSearchParams({ pageSize: "100" });
    if (offset) params.set("offset", offset);
    const result = await fetch(
      `${AIRTABLE_API}/${encodeURIComponent(baseId)}/${encodeURIComponent(tableId)}?${params.toString()}`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    const data = await result.json().catch(() => ({}));
    if (!result.ok) throw airtableError(data, result.status);

    for (const record of data.records || []) {
      const fields = record.fields || {};
      buyers.push({
        id: record.id,
        createdTime: record.createdTime || "",
        name: clean(fields.Name, 120),
        company: clean(fields.Company, 160),
        email: clean(fields.Email, 200),
        phone: clean(fields["Phone / WhatsApp"], 60),
        buyerType: clean(fields["Buyer Type"], 100),
        buyingVolume: clean(fields["Typical Requirement"], 100),
        categories: Array.isArray(fields.Categories) ? fields.Categories.map((value) => clean(value, 100)).filter(Boolean) : [],
        brands: clean(fields["Preferred Brands"], 500),
        wantedParts: clean(fields["Wanted Parts / Ranges"], 2000),
        condition: clean(fields.Condition, 100),
        preferredContact: clean(fields["Preferred Contact"], 60),
        countryRegion: clean(fields["Country / Region"], 160),
        spendBand: clean(fields["Typical Opportunity Size"], 100),
        status: clean(fields.Status, 60),
        signupDate: clean(fields["Signup Date"], 80),
      });
    }

    offset = clean(data.offset, 300);
  } while (offset);

  return buyers;
}

function originAllowed(request) {
  const origin = clean(request.headers?.origin, 500);
  if (!origin) return true;

  let originUrl;
  try {
    originUrl = new URL(origin);
  } catch {
    return false;
  }

  const requestHosts = [request.headers?.host, request.headers?.["x-forwarded-host"]]
    .map((value) => clean(value, 500).toLowerCase())
    .filter(Boolean);
  if (requestHosts.includes(originUrl.host.toLowerCase())) return true;

  const configured = clean(process.env.AO_ALLOWED_ORIGIN, 2000)
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
  const defaults = ["https://automation-outlet.co.uk", "https://www.automation-outlet.co.uk"];
  for (const host of [process.env.VERCEL_URL, process.env.VERCEL_BRANCH_URL, process.env.VERCEL_PROJECT_PRODUCTION_URL]) {
    const value = clean(host, 500);
    if (value) defaults.push(`https://${value}`);
  }

  if (process.env.VERCEL_ENV === "preview" && originUrl.protocol === "https:" && originUrl.hostname.endsWith(".vercel.app")) {
    return true;
  }

  return [...configured, ...defaults].includes(origin);
}

export default async function handler(request, response) {
  if (request.query?.marketplace === '1') return marketplace(request,response);
  if (request.query?.quickCheck === "1") return quickCheckHandler(request,response);
  if (request.query?.quickDesk === "1") return quickCheckAdmin(request,response);
  if (request.query?.quickUnsub === "1") return quickCheckUnsubscribe(request,response);
  response.setHeader("Allow", "GET, POST, OPTIONS");
  if (request.method === "OPTIONS") return response.status(204).end();

  if (request.method === "GET") {
    if (!adminAllowed(request)) return json(response, 401, { ok: false, error: "Invalid admin key" });
    try {
      const buyers = await listBuyerRecords();
      return json(response, 200, { ok: true, buyers });
    } catch (error) {
      console.error("Buyer network admin error", error.message);
      return json(response, error.status || 500, { ok: false, error: error.message || "Could not load buyers" });
    }
  }

  if (request.method !== "POST") return json(response, 405, { ok: false, error: "Method not allowed" });
  if (!originAllowed(request)) return json(response, 403, { ok: false, error: "Origin not allowed" });

  let raw;
  try {
    raw = parseBody(request.body);
  } catch {
    return json(response, 400, { ok: false, error: "Malformed JSON" });
  }

  if (clean(raw?.signup_type,40) === "factory-spares-pilot") return pilotRegistrationHandler(request, response);

  const signup = normaliseSignup(raw);
  if (signup.website) return json(response, 200, { ok: true, message: "Signup received" });
  const problem = validateSignup(signup);
  if (problem) return json(response, 400, { ok: false, error: problem });

  try {
    const stored = await upsertAirtable(signup);
    await initialiseCreatedRecord(signup, stored);
    await notifyFormspree(raw, signup);
    return json(response, 200, {
      ok: true,
      action: stored.createdRecords?.length ? "created" : "updated",
      message: "Signup saved",
    });
  } catch (error) {
    console.error("Network signup error", error.message);
    const preview = process.env.VERCEL_ENV === "preview";
    return json(response, error.status || 500, {
      ok: false,
      error: preview ? error.message : (error.status === 503 ? "Network signup storage is not configured" : "We could not save your signup. Please try again."),
      ...(preview && error.airtableStatus ? { airtableStatus: error.airtableStatus, airtableType: error.airtableType } : {}),
    });
  }
}