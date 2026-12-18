/*
 * gwclient.js — Node ESM gateway client (no dependencies).
 *
 * Mirrors the MultiTool engine transport: host failover (gw3 -> gw4 -> gw.gigatool.app),
 * exact engine header set, SSE streaming, optional CONNECT-tunnel fallback.
 *
 * Exports:
 *   HOSTS, PATHS, UA, CLIENT_VERSION, GwError
 *   buildHeaders(token, opts)
 *   getModels(token, opts)      -> { object:"list", data:[...] }
 *   chat(token, body, opts)     -> parsed JSON  |  async iterator of SSE data lines
 *   responses(token, body, opts)-> parsed JSON  |  async iterator of SSE data lines
 *   listModels = getModels, GATEWAYS = HOSTS   (compat aliases)
 *
 * opts: { stream, hosts, timeoutMs, requestId, affinity, proxy, failoverOnGate, raw }
 *   stream          — request SSE (body.stream is forced to true) and return an async iterator
 *   proxy           — "direct" (default) | "proxy" | "auto" (direct first, tunnel on network failure)
 *   proxyFallback   — alias for proxy:"auto"
 *   raw             — yield raw "data:" strings instead of parsed JSON objects
 *
 * OPTIONAL PROXY: everything works without it. proxy:"auto" retries the whole host
 * list through an HTTP CONNECT tunnel to proxy.multitool.works:8443 (node:tls), used
 * when the direct path is unreachable (DNS/route/TLS blocked). Unset = never used.
 */

import https from "node:https";
import tls from "node:tls";
import net from "node:net";
import crypto from "node:crypto";

export const HOSTS = ["gw3.multitool.works", "gw4.multitool.works", "gw.gigatool.app"];

export const PATHS = {
  models: "/deepseek/models",
  chat: "/deepseek/chat/completions",
  responses: "/deepseek/responses",
  files: "/deepseek/files",
};

export const UA = "opencode/local ai-sdk/provider-utils/4.0.23 runtime/node.js/24";
export const CLIENT_VERSION = "1.0.20261208";

export const PROXY = {
  host: process.env.MULTITOOL_PROXY_HOST || "proxy.multitool.works",
  port: Number(process.env.MULTITOOL_PROXY_PORT || 8443),
  auth: process.env.MULTITOOL_PROXY_AUTH || null,
  plain: process.env.MULTITOOL_PROXY_PLAIN === "1",
};

const RETRYABLE = new Set([429, 502, 503, 504]);
const BACKOFF_503_MS = [300, 900];
const DEFAULT_TIMEOUT_MS = 120_000;

export class GwError extends Error {
  constructor(message, fields = {}) {
    super(message);
    this.name = "GwError";
    Object.assign(this, fields);
  }
  toJSON() {
    const { name, message, status, code, host, attempts, url, gate, body } = this;
    return { name, message, status, code, host, attempts, url, gate, body };
  }
}

export function newRequestId() {
  return `req_${crypto.randomBytes(12).toString("hex")}`;
}

export function newSessionAffinity() {
  return `ses_${crypto.randomBytes(12).toString("hex")}`;
}

export function buildHeaders(token, opts = {}) {
  const h = {
    authorization: `Bearer ${token}`,
    "content-type": "application/json",
    "user-agent": UA,
    "x-gigatool-attempt": String(opts.attempt ?? 1),
    "x-gigatool-caps": "directory",
    "x-gigatool-channel": opts.channel || "prod",
    "x-gigatool-request-id": opts.requestId || newRequestId(),
    "x-gigatool-version": CLIENT_VERSION,
    "x-multitool-referrals": "1",
  };
  if (opts.affinity) h["x-session-affinity"] = opts.affinity;
  if (opts.hop) h["x-gigatool-hop"] = opts.hop;
  h.accept = opts.stream ? "text/event-stream" : "application/json";
  return h;
}

function sleep(ms, signal) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(new GwError("aborted", { code: "ABORT_ERR" }));
    const t = setTimeout(resolve, ms);
    signal?.addEventListener("abort", () => {
      clearTimeout(t);
      reject(new GwError("aborted", { code: "ABORT_ERR" }));
    }, { once: true });
  });
}

async function connectProxyRaw(timeoutMs) {
  const { host: phost, port: pport } = PROXY;
  return await new Promise((resolve, reject) => {
    const onErr = (err) => reject(new GwError(`proxy connect: ${err.message}`, { code: err.code || "EPROXY" }));
    const s = PROXY.plain
      ? net.connect({ host: phost, port: pport }, () => { s.setTimeout(0); resolve(s); })
      : tls.connect({ host: phost, port: pport, servername: phost, ALPNProtocols: ["http/1.1"] }, () => { s.setTimeout(0); resolve(s); });
    s.setTimeout(timeoutMs, () => { s.destroy(); onErr(new Error("connect timeout")); });
    s.once("error", onErr);
  });
}

async function openTunnel(host, timeoutMs) {
  const raw = await connectProxyRaw(timeoutMs);
  await new Promise((resolve, reject) => {
    const lines = [`CONNECT ${host}:443 HTTP/1.1`, `Host: ${host}:443`, "Proxy-Connection: keep-alive"];
    if (PROXY.auth) lines.push(`Proxy-Authorization: Basic ${Buffer.from(PROXY.auth).toString("base64")}`);
    raw.write(lines.join("\r\n") + "\r\n\r\n");

    let buf = "";
    const onData = (chunk) => {
      buf += chunk.toString("latin1");
      if (!buf.includes("\r\n\r\n")) return;
      const statusLine = buf.slice(0, buf.indexOf("\r\n"));
      const code = Number((statusLine.match(/^HTTP\/1\.[01]\s+(\d{3})/) || [])[1]);
      raw.removeListener("data", onData);
      raw.removeListener("error", onFail);
      if (code !== 200) {
        raw.destroy();
        return reject(new GwError(`proxy CONNECT refused: ${statusLine}`, { code: "EPROXY_CONNECT", status: code }));
      }
      resolve();
    };
    const onFail = (err) => reject(new GwError(`proxy CONNECT: ${err.message}`, { code: err.code || "EPROXY_CONNECT" }));
    raw.on("data", onData);
    raw.once("error", onFail);
  });

  return await new Promise((resolve, reject) => {
    const t = tls.connect({ socket: raw, servername: host, ALPNProtocols: ["http/1.1"] }, () => { t.setTimeout(0); resolve(t); });
    t.setTimeout(timeoutMs, () => { t.destroy(); reject(new GwError("proxy tls timeout", { code: "ETIMEDOUT" })); });
    t.once("error", (err) => reject(new GwError(`proxy tls: ${err.message}`, { code: err.code || "ETLS" })));
  });
}

function dispatch({ host, path, method, headers, body, timeoutMs, signal, sock }) {
  const payload = body === undefined ? undefined : Buffer.from(typeof body === "string" ? body : JSON.stringify(body));
  const opts = {
    host,
    port: 443,
    path,
    method,
    headers: payload ? { ...headers, "content-length": String(payload.length) } : headers,
    servername: host,
    agent: false,
  };
  if (sock) opts.createConnection = () => sock;

  return new Promise((resolve, reject) => {
    const req = https.request(opts, (res) => resolve({ res }));
    const onAbort = () => req.destroy(new GwError("aborted", { code: "ABORT_ERR" }));
    signal?.addEventListener("abort", onAbort, { once: true });
    req.setTimeout(timeoutMs, () => req.destroy(new GwError(`timeout ${timeoutMs}ms`, { code: "ETIMEDOUT" })));
    req.on("error", (err) => {
      signal?.removeEventListener("abort", onAbort);
      reject(err instanceof GwError ? err : new GwError(`network: ${err.message}`, { code: err.code || "ENET" }));
    });
    req.on("response", () => signal?.removeEventListener("abort", onAbort));
    if (payload) req.write(payload);
    req.end();
  });
}

function readAll(stream, limitBytes = 8 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    stream.on("data", (c) => {
      size += c.length;
      if (size > limitBytes) { stream.destroy(); reject(new GwError("response too large", { code: "ETOOLARGE" })); return; }
      chunks.push(c);
    });
    stream.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    stream.on("error", (err) => reject(new GwError(`stream: ${err.message}`, { code: err.code || "ESTREAM" })));
  });
}

function gateBody(text) {
  try {
    const j = JSON.parse(text);
    return j?.error?.code === "client_request_not_allowed" || j?.error?.type === "permission_error";
  } catch {
    return text.includes("client_request_not_allowed");
  }
}

async function sseIterator(stream, { raw }) {
  const decoder = new TextDecoder();
  const queue = [];
  const waiters = [];
  let buf = "";
  let done = false;
  let failure = null;

  const push = (item) => {
    const w = waiters.shift();
    if (w) w.resolve({ value: item, done: false });
    else queue.push(item);
  };
  const finish = () => {
    done = true;
    while (waiters.length) waiters.shift().resolve({ value: undefined, done: true });
  };

  stream.on("data", (chunk) => {
    buf += typeof chunk === "string" ? chunk : decoder.decode(chunk, { stream: true });
    let m;
    while ((m = /\r?\n\r?\n/.exec(buf))) {
      const block = buf.slice(0, m.index);
      buf = buf.slice(m.index + m[0].length);
      const data = block
        .split(/\r?\n/)
        .filter((l) => l.startsWith("data:"))
        .map((l) => l.slice(5).trimStart())
        .join("\n");
      if (!data) continue;
      if (data === "[DONE]") { finish(); return; }
      if (raw) { push(data); continue; }
      try { push(JSON.parse(data)); } catch { push(data); }
    }
  });
  stream.on("end", finish);
  stream.on("error", (err) => { failure = new GwError(`sse: ${err.message}`, { code: err.code || "ESSE" }); finish(); });

  return {
    [Symbol.asyncIterator]() {
      return {
        next() {
          if (queue.length) return Promise.resolve({ value: queue.shift(), done: false });
          if (done) return failure ? Promise.reject(failure) : Promise.resolve({ value: undefined, done: true });
          return new Promise((resolve, reject) => waiters.push({ resolve, reject }));
        },
        return() { stream.destroy(); finish(); return Promise.resolve({ value: undefined, done: true }); },
      };
    },
  };
}

async function attempt(hosts, path, { method, token, body, stream, opts, proxyMode, requestId, affinity }) {
  const attempts = [];
  const timeoutMs = opts.timeoutMs || Number(process.env.MTAPI_HTTP_TIMEOUT_MS) || DEFAULT_TIMEOUT_MS;
  let lastErr = null;

  for (const host of hosts) {
    let retry = 0;
    for (;;) {
      const hop = attempts.length ? `failover;from=${attempts.at(-1).host};code=${attempts.at(-1).code};ms=${attempts.at(-1).ms}` : undefined;
      const headers = buildHeaders(token, { stream, requestId, affinity, hop, attempt: retry + 1 });
      const t0 = Date.now();
      let sock = null;
      try {
        if (proxyMode === "proxy") sock = await openTunnel(host, timeoutMs);
        const { res } = await dispatch({ host, path, method, headers, body: body === undefined ? undefined : (stream ? { ...body, stream: true } : body), timeoutMs, signal: opts.signal, sock });
        const ms = Date.now() - t0;
        const status = res.statusCode;

        if (status === 200 || status === 201) {
          attempts.push({ host, status, code: "ok", ms });
          const out = {
            host, status, attempts, proxy: proxyMode === "proxy", requestId,
            headers: res.headers, stream,
          };
          if (stream) return { ...out, iterator: await sseIterator(res, { raw: opts.raw }) };
          const text = await readAll(res);
          let json = null;
          try { json = JSON.parse(text); } catch { /* non-JSON 2xx */ }
          return { ...out, text, json: json ?? text };
        }

        const text = await readAll(res);
        attempts.push({ host, status, code: `http_${status}`, ms });
        lastErr = new GwError(`HTTP ${status} from ${host}`, { status, host, attempts, url: `https://${host}${path}`, body: text });

        if (status === 403) {
          lastErr.code = gateBody(text) ? "client_request_not_allowed" : "forbidden";
          lastErr.gate = gateBody(text);
          if (!opts.failoverOnGate) throw lastErr;
        }

        if (!RETRYABLE.has(status)) throw lastErr;

        if (status === 503 && retry < BACKOFF_503_MS.length) {
          await sleep(BACKOFF_503_MS[retry++], opts.signal);
          continue;
        }
        if (status === 429) {
          const ra = Number(res.headers["retry-after"]);
          await sleep(Number.isFinite(ra) ? Math.min(ra * 1000, 5000) : 500, opts.signal).catch(() => {});
        }
        break;
      } catch (err) {
        const e = err instanceof GwError ? err : new GwError(`network: ${err.message}`, { code: err.code || "ENET", host });
        if (e.code === "ABORT_ERR" || e.gate || e.status === 401 || e.status === 403) throw e;
        attempts.push({ host, status: e.status || 0, code: e.code || e.message, ms: Date.now() - t0 });
        lastErr = e;
        break;
      }
    }
  }
  lastErr.attempts = attempts;
  throw lastErr;
}

async function call(path, { method, token, body, stream = false, opts = {} }) {
  if (!token) throw new GwError("token required", { code: "ENOTOKEN" });
  const hosts = opts.hosts || HOSTS;
  const requestId = opts.requestId || newRequestId();
  const affinity = opts.affinity;
  const proxyMode = opts.proxyFallback ? "auto" : (opts.proxy || "direct");

  if (proxyMode === "proxy") return attempt(hosts, path, { method, token, body, stream, opts, proxyMode, requestId, affinity });

  try {
    return await attempt(hosts, path, { method, token, body, stream, opts, proxyMode: "direct", requestId, affinity });
  } catch (err) {
    const networkish = !err.status || err.status === 0 || [502, 503, 504, 429].includes(err.status);
    if (proxyMode !== "auto" || !networkish) throw err;
    try {
      return await attempt(hosts, path, { method, token, body, stream, opts, proxyMode: "proxy", requestId, affinity });
    } catch (e2) {
      e2.directAttempts = err.attempts;
      throw e2;
    }
  }
}

export async function getModels(token, opts = {}) {
  const r = await call(PATHS.models, { method: "GET", token, opts });
  return r.json;
}

export async function chat(token, body, opts = {}) {
  const stream = Boolean(opts.stream || body?.stream);
  const r = await call(PATHS.chat, { method: "POST", token, body, stream, opts });
  return stream ? r.iterator : r.json;
}

export async function responses(token, body, opts = {}) {
  const stream = Boolean(opts.stream || body?.stream);
  const r = await call(PATHS.responses, { method: "POST", token, body, stream, opts });
  return stream ? r.iterator : r.json;
}

export const listModels = getModels;
export const parseSSE = sseIterator;
export const GATEWAYS = HOSTS;
export default { getModels, chat, responses, buildHeaders, GwError, HOSTS, PATHS };
