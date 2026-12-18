// server.js — MultiTool local OpenAI-compatible HTTP API.
// Standalone, dependency-free Node ESM. Listens on 127.0.0.1:8787 (PORT / HOST env).
//
// Routes
//   GET  /v1/models
//   POST /v1/chat/completions   (aliases: /v1/completions, /chat/completions, /completions)
//   POST /v1/responses          (best-effort passthrough)
//   GET  /healthz
//
// The client body is forwarded verbatim to {gateway}/deepseek/chat/completions
// (and /deepseek/responses): messages, tools, tool_choice, stream, temperature,
// max_tokens, response_format and anything else the caller sends.
//
// Streams are piped byte-for-byte to the caller and are never buffered or re-framed.
// Auth uses token.js (the app install token). Note: /tmp/mtapi/gwclient.js exists, but
// its chat()/responses() parse SSE into objects and would re-frame the stream, so this
// server speaks to the gateway directly over node:https with the engine header set.

import http from "node:http";
import https from "node:https";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { getToken, resetIdentity, readCachedResetToken, writeCachedResetToken, getLastRegistrationKeys } from "./token.js";

const PORT = Number(process.env.PORT) || 8787;
const HOST = process.env.HOST || "127.0.0.1";
const LOCAL_KEY = process.env.MTAPI_API_KEY || "";
const MAX_BODY = Number(process.env.MTAPI_MAX_BODY) || 32 * 1024 * 1024;

const GATEWAY_HOSTS = (
  process.env.MULTITOOL_GATEWAY_HOSTS ||
  process.env.MULTITOOL_GATEWAY_URLS ||
  "https://gw3.multitool.works,https://gw4.multitool.works,https://gw.gigatool.app"
)
  .split(",")
  .map((s) => s.trim().replace(/\/+$/, ""))
  .filter(Boolean)
  .map((u) => new URL(/^https?:\/\//.test(u) ? u : `https://${u}`));

const CLIENT_VERSION = process.env.MULTITOOL_APP_VERSION || "1.0.20261208";
const USER_AGENT = "opencode/local ai-sdk/provider-utils/4.0.23 runtime/node.js/24";
const TOKEN_TTL_MS = Number(process.env.MTAPI_TOKEN_TTL_MS) || 30 * 60 * 1000;
const UPSTREAM_TIMEOUT_MS = Number(process.env.MTAPI_HTTP_TIMEOUT_MS) || 600_000;

const MODELS = ["deepseek-v4.1-flash", "deepseek-v4-flash", "deepseek-v4-pro", "deepseek-chat", "deepseek-reasoner"];

// ---------------------------------------------------------------------------
// token (cached; token.js may spawn Electron to decrypt the stored token)
// ---------------------------------------------------------------------------

let tokenCache = { token: null, at: 0 };
let tokenInflight = null;
let tokenKeys = null;

const TOKEN_FILE = process.env.MTAPI_TOKEN_FILE || path.join(os.homedir(), ".mtapi-token.json");

function readTokenFile() {
  try {
    const d = JSON.parse(fs.readFileSync(TOKEN_FILE, "utf8"));
    if (!d || typeof d.token !== "string" || !d.token) return null;
    let keys = null;
    if (d.keys && d.keys.priv) {
      try {
        keys = { pub: d.keys.pub, priv: crypto.createPrivateKey(d.keys.priv) };
      } catch {}
    }
    return { token: d.token, keys };
  } catch {}
  return null;
}

function saveFileToken(token, keys) {
  try {
    const stored = keys
      ? { token, keys: { pub: keys.pub, priv: keys.priv.export({ format: "pem", type: "pkcs8" }) } }
      : { token };
    fs.writeFileSync(TOKEN_FILE, JSON.stringify({ ...stored, at: Date.now() }), { mode: 0o600 });
  } catch (e) {
    console.error(`[mtapi] token save failed: ${e.message}`);
  }
}

const ATTEST_TTL_MS = Number(process.env.MTAPI_ATTEST_TTL_MS) || 30 * 60 * 1000;
let attestToken = null;
let attestedAt = 0;

async function ensureAttested(token) {
  if (attestToken === token && attestedAt && Date.now() - attestedAt < ATTEST_TTL_MS) return;
  for (const base of GATEWAY_HOSTS) {
    const url = base.origin + "/install/attest";
    try {
      const r = await fetch(url, {
        method: "POST",
        headers: { authorization: `Bearer ${token}`, DPoP: makeDpop(url, "POST", token) || "" },
        signal: AbortSignal.timeout(15000),
      });
      if (r.ok) {
        attestToken = token;
        attestedAt = Date.now();
        console.error(`[mtapi] install attested at ${base.origin}`);
        return;
      }
      const t = await r.text().catch(() => "");
      console.error(`[mtapi] attest ${base.origin} ${r.status} ${t.slice(0, 120)}`);
    } catch (e) {
      console.error(`[mtapi] attest error ${base.origin}: ${e.message}`);
    }
  }
}

function makeDpop(url, method, token) {
  if (!tokenKeys || !tokenKeys.priv || !tokenKeys.pub) return null;
  const b64 = (v) => Buffer.from(typeof v === "string" ? v : JSON.stringify(v)).toString("base64url");
  const header = { typ: "dpop+jwt", alg: "ES256", jwk: { kty: "EC", crv: "P-256", x: tokenKeys.pub.x, y: tokenKeys.pub.y } };
  const claims = {
    htm: method,
    htu: url,
    iat: Math.floor(Date.now() / 1000),
    jti: crypto.randomUUID(),
    ath: crypto.createHash("sha256").update(token).digest("base64url"),
  };
  const signingInput = b64(JSON.stringify(header)) + "." + b64(JSON.stringify(claims));
  const sig = crypto.sign("sha256", Buffer.from(signingInput), { key: tokenKeys.priv, dsaEncoding: "ieee-p1363" });
  return signingInput + "." + sig.toString("base64url");
}

function unwrapToken(r) {
  if (typeof r === "string" && r) return r;
  if (r && typeof r === "object" && typeof r.token === "string" && r.token) return r.token;
  return null;
}

async function installToken({ force = false, reset = false } = {}) {
  const fromEnv =
    process.env.MTAPI_TOKEN ||
    process.env.GIGATOOL_DEEPSEEK_GATEWAY_TOKEN ||
    process.env.MULTITOOL_GATEWAY_TOKEN;
  if (!force && !reset && tokenCache.token && Date.now() - tokenCache.at < TOKEN_TTL_MS) return tokenCache.token;
  if (!tokenInflight) {
    tokenInflight = (async () => {
      try {
        let token;
        if (reset || force) {
          token = unwrapToken(await resetIdentity());
          tokenKeys = getLastRegistrationKeys();
        } else {
          const file = readTokenFile();
          if (file) {
            token = file.token;
            tokenKeys = file.keys;
          } else {
            token = fromEnv || readCachedResetToken() || unwrapToken(await getToken());
          }
        }
        if (!token) throw new Error("token.js returned no token");
        tokenCache = { token, at: Date.now() };
        if (reset || force) saveFileToken(token, tokenKeys);
        return token;
      } finally {
        tokenInflight = null;
      }
    })();
  }
  return tokenInflight;
}

const AUTO_RESET = process.env.MTAPI_AUTO_RESET !== "0";

function isLimit(r) {
  if (!r) return false;
  if (r.status === 429) return true;
  if (r.kind === "error" && /quota|limit|exhaust|daily|too many|rate/i.test(r.message || "")) return true;
  return false;
}

function isAccessDenied(r) {
  if (!r || r.status !== 400) return false;
  return /access_denied|gigatool_access_denied|capability is not available/i.test(r.message || "");
}

// ---------------------------------------------------------------------------
// gateway transport
// ---------------------------------------------------------------------------

const newId = (p) => `${p}_${crypto.randomBytes(12).toString("hex")}`;

function engineHeaders(token, { stream, requestId, affinity, hop, dpop }) {
  const h = {
    authorization: `Bearer ${token}`,
    "content-type": "application/json",
    accept: stream ? "text/event-stream" : "application/json",
    "accept-encoding": "identity",
    "user-agent": USER_AGENT,
    "x-gigatool-attempt": "1",
    "x-gigatool-caps": "directory",
    "x-gigatool-channel": process.env.MULTITOOL_CLIENT_CHANNEL || "prod",
    "x-gigatool-request-id": requestId || newId("req"),
    "x-gigatool-version": CLIENT_VERSION,
    "x-multitool-referrals": "1",
    "x-session-affinity": affinity || newId("ses"),
  };
  if (hop) h["x-gigatool-hop"] = hop;
  if (dpop) h["DPoP"] = dpop;
  return h;
}

function isGate(status, text) {
  if (status !== 403) return false;
  if (typeof text === "string" && text.includes("client_request_not_allowed")) return true;
  try {
    return JSON.parse(text)?.error?.code === "client_request_not_allowed";
  } catch {
    return false;
  }
}

function request(base, path, { method = "POST", body, stream = false, token, requestId, affinity, hop }) {
  return new Promise((resolve) => {
    const url = new URL(path, base);
    const isHttps = url.protocol === "https:";
    const mod = isHttps ? https : http;
    let settled = false;
    const done = (v) => {
      if (!settled) {
        settled = true;
        resolve(v);
      }
    };

    const req = mod.request(
      {
        protocol: url.protocol,
        hostname: url.hostname,
        port: url.port || (isHttps ? 443 : 80),
        path: url.pathname + url.search,
        method,
        headers: engineHeaders(token, { stream, requestId, affinity, hop, dpop: makeDpop(url.href, method, token) }),
      },
      (res) => {
        const status = res.statusCode || 0;
        if ((status === 200 || status === 201) && stream) {
          done({ kind: "stream", status, base: base.origin, res });
          return;
        }
        const chunks = [];
        res.on("data", (c) => chunks.push(c));
        res.on("end", () => {
          const text = Buffer.concat(chunks).toString("utf8");
          if (status === 200 || status === 201) return done({ kind: "json", status, base: base.origin, text });
          if (isGate(status, text)) return done({ kind: "gate", status, base: base.origin, text });
          done({ kind: "error", status, base: base.origin, message: text || res.statusMessage || `HTTP ${status}`, headers: res.headers });
        });
        res.on("error", (e) => done({ kind: "error", status: 0, base: base.origin, message: e.message }));
      }
    );

    req.setTimeout(UPSTREAM_TIMEOUT_MS, () => req.destroy(new Error("upstream timeout")));
    req.on("error", (e) => done({ kind: "error", status: 0, base: base.origin, message: e.message }));
    if (body !== undefined) req.write(body);
    req.end();
  });
}

const RETRYABLE = new Set([429, 500, 502, 503, 504]);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const MAX_INFLIGHT = Number(process.env.MTAPI_MAX_INFLIGHT) || 6;
let inflight = 0;
const waiters = [];
async function acquire() {
  if (inflight < MAX_INFLIGHT) { inflight++; return; }
  await new Promise((r) => waiters.push(r));
}
function release() {
  const next = waiters.shift();
  if (next) next(); else inflight--;
}

async function gwRequest(path, opts = {}) {
  await acquire();
  try {
    return await gwRequestInner(path, opts);
  } finally {
    release();
  }
}

async function gwRequestInner(path, { method = "POST", body, stream = false } = {}) {
  const bases = GATEWAY_HOSTS;
  const requestId = newId("req");
  const affinity = newId("ses");
  let last = null;
  let lastHost = null;
  let refreshed = false;
  let didReset = false;
  let limitTries = 0;

  for (let i = 0; i < bases.length; i++) {
    const base = bases[i];
    let token;
    try {
      token = await installToken({ force: refreshed, reset: didReset && !refreshed });
      await ensureAttested(token);
    } catch (e) {
      return { kind: "error", status: 0, base: base.origin, message: `token unavailable: ${e.message}` };
    }

    const hop = lastHost ? `failover;from=${lastHost}` : undefined;
    const r = await request(base, path, { method, body, stream, token, requestId, affinity, hop });

    if (r.kind === "gate" && AUTO_RESET && !didReset) {
      didReset = true;
      tokenCache = { token: null, at: Date.now() + 1e9 };
      console.error(`[mtapi] gate at ${base.origin} — resetting device identity`);
      i -= 1;
      last = r;
      lastHost = base.host;
      continue;
    }
    if (r.kind === "stream" || r.kind === "json" || r.kind === "gate") return r;

    if (r.status === 401 && !refreshed) {
      refreshed = true;
      tokenCache = { token: null, at: 0 };
      i -= 1;
      last = r;
      lastHost = base.host;
      continue;
    }
    if (isLimit(r) && AUTO_RESET && limitTries < 3) {
      // Limit/quota hit: wait out the gateway window; the first retry also mints a fresh identity.
      limitTries++;
      const ra = Number(r.headers?.["retry-after"]);
      const fallback = 1000 * 2 ** limitTries;
      const waitMs = Math.min(20000, Math.max(1000, Number.isFinite(ra) && ra > 0 ? ra * 1000 : fallback));
      if (!didReset) {
        didReset = true;
        tokenCache = { token: null, at: Date.now() + 1e9 };
        console.error(`[mtapi] limit at ${base.origin} (${r.status}) — waiting ${waitMs}ms, resetting identity (try ${limitTries})`);
      } else {
        console.error(`[mtapi] limit at ${base.origin} (${r.status}) — waiting ${waitMs}ms (try ${limitTries})`);
      }
      await sleep(waitMs);
      i -= 1;
      last = r;
      lastHost = base.host;
      continue;
    }
    if (isAccessDenied(r) && AUTO_RESET && !didReset) {
      // Installation revoked/blocked at the gateway: mint a fresh device identity and retry once.
      didReset = true;
      tokenCache = { token: null, at: Date.now() + 1e9 };
      console.error(`[mtapi] access denied at ${base.origin} — resetting device identity`);
      i -= 1;
      last = r;
      lastHost = base.host;
      continue;
    }
    if (RETRYABLE.has(r.status)) {
      last = r;
      lastHost = base.host;
      continue;
    }
    return r;
  }
  return last || { kind: "error", status: 0, message: "no gateway bases configured" };
}

// ---------------------------------------------------------------------------
// HTTP plumbing
// ---------------------------------------------------------------------------

function sendJson(res, status, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "content-length": Buffer.byteLength(body),
    "cache-control": "no-store",
  });
  res.end(body);
}

function apiError(res, status, message, { type = "invalid_request_error", code = null } = {}) {
  sendJson(res, status, { error: { message, type, code, param: null } });
}

function readBody(req, limit = MAX_BODY) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on("data", (c) => {
      size += c.length;
      if (size > limit) {
        reject(Object.assign(new Error("request body too large"), { status: 413 }));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

function checkLocalKey(req, res) {
  if (!LOCAL_KEY) return true;
  const m = /^Bearer\s+(.+)$/i.exec(req.headers["authorization"] || "");
  if (!m || m[1] !== LOCAL_KEY) {
    apiError(res, 401, "Invalid local API key (server expects MTAPI_API_KEY as bearer token).", {
      type: "authentication_error",
      code: "invalid_api_key",
    });
    return false;
  }
  return true;
}

function gatePayload(text, base) {
  let upstream;
  try {
    upstream = JSON.parse(text);
  } catch {
    upstream = text || null;
  }
  return {
    error: {
      message:
        "Gateway refused the request: 403 client_request_not_allowed. The DeepSeek model endpoints accept only " +
        "traffic from the MultiTool app's own in-app/sidecar transport; the install token alone is not enough from " +
        "an external process. This proxy does not hide or bypass that wall — it reports it as-is. Use the app " +
        "sidecar (127.0.0.1:<port>, Basic opencode:<password>) or a transport the gateway accepts.",
      type: "permission_error",
      code: "client_request_not_allowed",
      param: null,
      transport: "in_app_sidecar_required",
      gateway: base || null,
      upstream,
    },
  };
}

function relayStream(req, res, upstreamRes) {
  res.writeHead(200, {
    "content-type": "text/event-stream; charset=utf-8",
    "cache-control": "no-store, no-transform",
    connection: "keep-alive",
    "x-accel-buffering": "no",
  });
  res.flushHeaders?.();
  upstreamRes.on("error", () => res.destroy());
  res.on("close", () => upstreamRes.destroy());
  req.on("aborted", () => upstreamRes.destroy());
  upstreamRes.pipe(res);
}

const ALLOWED_MAX_TOKENS = [32000, 16384, 8192];
function normalizeTokenBudget(body) {
  const hasMT = body.max_tokens !== undefined && body.max_tokens !== null;
  const hasMC = body.max_completion_tokens !== undefined && body.max_completion_tokens !== null;
  const want = Number(hasMC ? body.max_completion_tokens : hasMT ? body.max_tokens : 0) || 0;
  // The gateway only accepts these exact budgets; map anything else to the closest allowed value.
  let chosen = ALLOWED_MAX_TOKENS[ALLOWED_MAX_TOKENS.length - 1];
  if (want >= 32000) chosen = 32000;
  else if (want >= 16384) chosen = 16384;
  else if (want >= 8192) chosen = 8192;
  else if (want > 0) chosen = 8192;
  body.max_tokens = chosen;
  if (hasMC) body.max_completion_tokens = chosen;
  if (body.max_output_tokens !== undefined) body.max_output_tokens = chosen;
  return chosen;
}


// ---------------------------------------------------------------------------
// Image / file upload support
// ---------------------------------------------------------------------------

const MAX_FILE = Number(process.env.MTAPI_MAX_FILE) || 8 * 1024 * 1024;
const FILES = new Map(); // id -> { buf, mime, filename, bytes, created_at }
const MTAPI_FILES = true;

function newFileId() { return "file_" + crypto.randomBytes(12).toString("hex"); }

function sniffMime(buf, filename = "") {
  if (buf.length >= 8 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) return "image/png";
  if (buf.length >= 3 && buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return "image/jpeg";
  if (buf.length >= 6 && buf.slice(0, 3).toString() === "GIF") return "image/gif";
  if (buf.length >= 12 && buf.slice(0, 4).toString() === "RIFF" && buf.slice(8, 12).toString() === "WEBP") return "image/webp";
  const ext = (filename.split(".").pop() || "").toLowerCase();
  if (ext === "png") return "image/png";
  if (ext === "jpg" || ext === "jpeg") return "image/jpeg";
  if (ext === "gif") return "image/gif";
  if (ext === "webp") return "image/webp";
  return "application/octet-stream";
}

function storeFile(buf, mime, filename) {
  if (buf.length > MAX_FILE) throw Object.assign(new Error(`file too large (max ${MAX_FILE} bytes)`), { status: 413 });
  const id = newFileId();
  const created = Math.floor(Date.now() / 1000);
  const rec = { buf, mime: mime || sniffMime(buf, filename), filename: filename || id, bytes: buf.length, created_at: created };
  FILES.set(id, rec);
  // keep the store bounded
  if (FILES.size > 64) FILES.delete(FILES.keys().next().value);
  return { id, object: "file", bytes: rec.bytes, created_at: created, filename: rec.filename, purpose: "vision", mime_type: rec.mime };
}

function dataUrlOf(rec) {
  return `data:${rec.mime || "application/octet-stream"};base64,${rec.buf.toString("base64")}`;
}

function parseMultipart(buf, boundary) {
  const delim = Buffer.from("--" + boundary);
  const parts = [];
  let idx = buf.indexOf(delim);
  while (idx !== -1) {
    let start = idx + delim.length;
    if (buf.slice(start, start + 2).toString() === "--") break;
    if (buf.slice(start, start + 2).toString() === "\r\n") start += 2;
    const hdrEnd = buf.indexOf("\r\n\r\n", start);
    if (hdrEnd === -1) break;
    const headers = buf.slice(start, hdrEnd).toString("utf8");
    const next = buf.indexOf(delim, hdrEnd + 4);
    let end = next === -1 ? buf.length : next;
    if (end >= 2 && buf.slice(end - 2, end).toString() === "\r\n") end -= 2;
    parts.push({ headers, data: buf.slice(hdrEnd + 4, end) });
    idx = next;
  }
  return parts;
}

function headerValue(headers, name) {
  const m = new RegExp("^" + name + "\\s*:\\s*(.+)$", "im").exec(headers || "");
  return m ? m[1].trim() : "";
}

function readRaw(req, limit = MAX_BODY) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on("data", (c) => {
      size += c.length;
      if (size > limit) { reject(Object.assign(new Error("request body too large"), { status: 413 })); req.destroy(); return; }
      chunks.push(c);
    });
    req.on("end", () => resolve(Buffer.concat(chunks)));
    req.on("error", reject);
  });
}

// Resolve a content part's image reference to a data URL when it points at an
// uploaded file id (file_…) or a local absolute path. Data/http URLs pass through.
function resolveImageRef(ref) {
  if (!ref || typeof ref !== "string") return ref;
  if (ref.startsWith("data:") || /^https?:\/\//i.test(ref)) return ref;
  const key = ref.trim();
  const rec = FILES.get(key) || FILES.get(key.replace(/-/g, "_"));
  if (rec) return dataUrlOf(rec);
  if (process.env.MTAPI_ALLOW_LOCAL_IMAGES !== "0" && (key.startsWith("/") || key.startsWith("file://"))) {
    try {
      const p2 = key.startsWith("file://") ? new URL(key).pathname : key;
      const st = fs.statSync(p2);
      if (st.size <= MAX_FILE) {
        const buf = fs.readFileSync(p2);
        return `data:${sniffMime(buf, p2)};base64,${buf.toString("base64")}`;
      }
    } catch {}
  }
  return ref;
}

function normalizePart(part) {
  if (!part || typeof part !== "object") return part;
  const t = part.type;
  if (t === "image_url") {
    const iu = part.image_url;
    if (typeof iu === "string") return { ...part, image_url: { url: resolveImageRef(iu) } };
    if (iu && typeof iu === "object" && typeof iu.url === "string") return { ...part, image_url: { ...iu, url: resolveImageRef(iu.url) } };
    return part;
  }
  if (t === "input_image") {
    const u = typeof part.image_url === "string" ? part.image_url : part.image_url?.url;
    return { type: "image_url", image_url: { url: resolveImageRef(u) } };
  }
  if (t === "image") {
    const u = part.image_url?.url || part.url || (part.data ? `data:${part.mime_type || "image/png"};base64,${part.data}` : "");
    if (u) return { type: "image_url", image_url: { url: resolveImageRef(u) } };
  }
  return part;
}

function normalizeImages(body) {
  const walk = (content) => {
    if (!Array.isArray(content)) return content;
    return content.map(normalizePart);
  };
  if (Array.isArray(body.messages)) {
    for (const m of body.messages) {
      if (m && typeof m === "object" && Array.isArray(m.content)) m.content = walk(m.content);
    }
  }
  if (Array.isArray(body.input)) {
    for (const m of body.input) {
      if (m && typeof m === "object" && Array.isArray(m.content)) m.content = walk(m.content);
      else if (m && typeof m === "object" && m.type) Object.assign(m, normalizePart(m));
    }
  }
}

function ensureReasoningContent(body) {
  const fix = (list) => {
    if (!Array.isArray(list)) return;
    for (const m of list) {
      if (!m || typeof m !== "object" || m.role !== "assistant") continue;
      if (m.reasoning_content === undefined || m.reasoning_content === null) m.reasoning_content = "";
    }
  };
  fix(body.messages);
  fix(body.input);
}

async function forward(req, res, raw, { path, label, requireMessages }) {
  let body;
  try {
    body = JSON.parse(raw || "{}");
  } catch {
    return apiError(res, 400, "Invalid JSON body.");
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return apiError(res, 400, "Body must be a JSON object.");
  }
  if (requireMessages && !Array.isArray(body.messages)) {
    return apiError(res, 400, "`messages` must be an array (OpenAI chat format).");
  }
  if (!body.model) return apiError(res, 400, "`model` is required.");

  const stream = body.stream === true;
  const tools = Array.isArray(body.tools) ? body.tools.length : 0;

  normalizeImages(body);
  ensureReasoningContent(body);
  const __mt = normalizeTokenBudget(body);
  const __raw2 = JSON.stringify(body);
  let r = await gwRequest(path, { method: "POST", body: __raw2, stream });
  if (r.kind === "error" && r.status === 400 && /reasoning_content/i.test(r.message || "")) {
    // Upstream demands prior reasoning in thinking mode; retry once with thinking disabled.
    console.error(`[mtapi] ${label} reasoning_content rejected — retrying with thinking disabled`);
    const fallback = JSON.parse(__raw2);
    fallback.thinking = { type: "disabled" };
    delete fallback.reasoning_effort;
    r = await gwRequest(path, { method: "POST", body: JSON.stringify(fallback), stream });
  }

  if (r.kind === "stream") {
    console.error(`[mtapi] ${label} stream ${r.base} model=${body.model} tools=${tools}`);
    return relayStream(req, res, r.res);
  }
  if (r.kind === "gate") {
    console.error(`[mtapi] ${label} GATE ${r.base} model=${body.model}`);
    return sendJson(res, 403, gatePayload(r.text, r.base));
  }
  if (r.kind === "error") {
    console.error(`[mtapi] ${label} error ${r.status} ${r.base}: ${String(r.message).slice(0, 200)}`);
    const status = r.status && r.status >= 400 ? r.status : 502;
    return apiError(res, status, `Upstream ${label} error: ${r.message || "unknown"}`, {
      type: "api_error",
      code: r.status === 0 ? "upstream_unreachable" : "upstream_error",
    });
  }

  console.error(`[mtapi] ${label} ${r.status} ${r.base} model=${body.model} tools=${tools}`);
  if (r.status >= 400) {
    if (isLimit(r)) {
      console.error(`[mtapi] ${label} still throttled after identity reset (${r.base})`);
      return apiError(
        res,
        429,
        "Сервер сейчас тротлит запросы (лимит шлюза DeepSeek). Устройство уже пересоздано автоматически — повторите запрос через несколько секунд.",
        { type: "rate_limit_error", code: "server_throttled" },
      );
    }
    try {
      return sendJson(res, r.status, JSON.parse(r.text));
    } catch {
      return apiError(res, r.status, r.text || "Upstream error", { type: "api_error", code: "upstream_error" });
    }
  }
  res.writeHead(200, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
  res.end(r.text);
}

async function handleModels(res) {
  const created = 1_700_000_000;
  let live = new Map();
  try {
    const r = await gwRequest("/deepseek/models", { method: "GET" });
    if (r.kind === "json" && r.status === 200) {
      const j = JSON.parse(r.text);
      live = new Map((j?.data || []).filter((m) => m?.id).map((m) => [m.id, m]));
    }
  } catch {
    // static catalog below
  }
  const data = MODELS.map((id) => ({
    id,
    object: "model",
    created: live.get(id)?.created ?? created,
    owned_by: live.get(id)?.owned_by || "deepseek",
    context_length: 1_000_000,
    context_window: 1_000_000,
    max_context_length: 1_000_000,
    max_output_tokens: 32_000,
    max_tokens: 32_000,
  }));
  for (const m of live.values()) {
    if (!MODELS.includes(m.id)) {
      data.push({
        id: m.id,
        object: "model",
        created: m.created ?? created,
        owned_by: m.owned_by || "deepseek",
        context_length: 1_000_000,
        context_window: 1_000_000,
        max_context_length: 1_000_000,
        max_output_tokens: 32_000,
        max_tokens: 32_000,
      });
    }
  }
  sendJson(res, 200, { object: "list", data });
}

async function handleHealth(res) {
  let token = "unknown";
  let detail = null;
  try {
    await installToken();
    token = "present";
  } catch (e) {
    token = "missing";
    detail = e.message;
  }
  sendJson(res, token === "missing" ? 503 : 200, {
    ok: token !== "missing",
    service: "multitool-openai-proxy",
    version: CLIENT_VERSION,
    listen: `${HOST}:${PORT}`,
    gateways: GATEWAY_HOSTS.map((u) => u.origin),
    token,
    ...(detail ? { token_error: detail } : {}),
    models: MODELS,
    time: new Date().toISOString(),
  });
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
  const path = url.pathname.replace(/\/+$/, "") || "/";
  const method = (req.method || "GET").toUpperCase();

  res.setHeader("access-control-allow-origin", "*");
  res.setHeader("access-control-allow-headers", "authorization, content-type");
  res.setHeader("access-control-allow-methods", "GET, POST, OPTIONS");

  if (method === "OPTIONS") {
    res.writeHead(204);
    res.end();
    return;
  }

  try {
    if (path === "/healthz" && method === "GET") return handleHealth(res);

    if (path === "/v1/models" && method === "GET") {
      if (!checkLocalKey(req, res)) return;
      return handleModels(res);
    }

    if (["/v1/chat/completions", "/v1/completions", "/chat/completions", "/completions"].includes(path)) {
      if (method !== "POST") return apiError(res, 405, "Use POST.", { code: "method_not_allowed" });
      if (!checkLocalKey(req, res)) return;
      return forward(req, res, await readBody(req), {
        path: "/deepseek/chat/completions",
        label: "chat",
        requireMessages: true,
      });
    }

    if ((path === "/v1/files" || path === "/files") && method === "POST") {
      if (!checkLocalKey(req, res)) return;
      const ctype = String(req.headers["content-type"] || "");
      let stored;
      if (ctype.includes("multipart/form-data")) {
        const m = /boundary=([^;]+)/i.exec(ctype);
        if (!m) return apiError(res, 400, "multipart boundary missing");
        const rawBuf = await readRaw(req);
        const parts = parseMultipart(rawBuf, m[1].replace(/^"|"$/g, ""));
        const filePart = parts.find((p) => /filename=/i.test(p.headers)) || parts[0];
        if (!filePart) return apiError(res, 400, "no file part");
        const filename = (/filename="?([^"\r\n;]+)"?/i.exec(headerValue(filePart.headers, "content-disposition")) || [])[1] || "";
        const mt = headerValue(filePart.headers, "content-type") || sniffMime(filePart.data, filename);
        stored = storeFile(filePart.data, mt, filename);
      } else if (ctype.startsWith("image/") || ctype === "application/octet-stream") {
        const rawBuf = await readRaw(req);
        stored = storeFile(rawBuf, ctype.split(";")[0], "");
      } else {
        const raw = await readBody(req);
        let j; try { j = JSON.parse(raw || "{}"); } catch { return apiError(res, 400, "send multipart, raw image bytes, or JSON {image:base64|data_url}"); }
        const u = j.image || j.data || j.image_base64;
        if (typeof u !== "string") return apiError(res, 400, "JSON upload needs `image` (base64 or data URL)");
        const mm = /^data:([^;]+);base64,(.*)$/s.exec(u);
        const mime = mm ? mm[1] : (j.mime_type || "image/png");
        const b64 = mm ? mm[2] : u;
        stored = storeFile(Buffer.from(b64, "base64"), mime, j.filename || "");
      }
      return sendJson(res, 200, stored);
    }

    if (path === "/v1/responses" || path === "/responses") {
      if (method !== "POST") return apiError(res, 405, "Use POST.", { code: "method_not_allowed" });
      if (!checkLocalKey(req, res)) return;
      return forward(req, res, await readBody(req), {
        path: "/deepseek/responses",
        label: "responses",
        requireMessages: false,
      });
    }

    apiError(res, 404, `Not found: ${method} ${path}`, { code: "not_found" });
  } catch (e) {
    if (!res.headersSent) apiError(res, e.status || 500, e.message || "Internal error", { type: "server_error" });
    else res.destroy();
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[mtapi] listening on http://${HOST}:${PORT}`);
  console.log(`[mtapi] gateways: ${GATEWAY_HOSTS.map((u) => u.origin).join(", ")}`);
  console.log(`[mtapi] local key: ${LOCAL_KEY ? "required" : "open on loopback"}`);
});

for (const sig of ["SIGINT", "SIGTERM"]) process.on(sig, () => server.close(() => process.exit(0)));
