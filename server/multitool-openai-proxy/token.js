// token.js — MultiTool install token for the local OpenAI-compatible API.
//
// Source A: fresh v2 DPoP registration against a gateway (pure Node ESM, no deps).
// Source B: the token the MultiTool app already stored in
//           ~/.config/ai.gigatool.desktop/opencode.settings (key gigatoolInstallTokenEnc),
//           decrypted with Electron safeStorage (kwallet6) under the SAME app name
//           ("ai.gigatool.desktop") so the existing kwallet entry is reused.
//           The helper runs with its own --user-data-dir so the running app's
//           profile is never written to.
//
// Exports:
//   getToken({preferStored=true})  -> string (JWT)
//   getTokenInfo(opts)             -> {token, source, valid, me, ms}
//   tokenIsValid(token)            -> boolean           (GET /me)
//   validateToken(token)           -> {valid, status, gateway, body|error}
//   registerV2(opts)               -> string (fresh v2 DPoP registration)
//   getStoredToken()               -> string | null      (Electron safeStorage)
//
// CLI:
//   node token.js              stored first, register on failure; prints prefix + /me
//   node token.js --register   skip the stored token
//   node token.js --json       machine-readable
//   node token.js --stored     stored token only, no registration fallback

import crypto from 'node:crypto';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const execFileP = promisify(execFile);

export const VERSION = '1.0.20261208';
export const PRODUCT = 'multitool';
export const GATEWAYS = [
  'https://gw3.multitool.works',
  'https://gw4.multitool.works',
  'https://gw.gigatool.app',
];

const APP_NAME = 'ai.gigatool.desktop';
const SETTINGS_PATH = path.join(os.homedir(), '.config', APP_NAME, 'opencode.settings');
const ELECTRON = '/usr/lib/electron43/electron';

const b64u = (b) => Buffer.from(b).toString('base64url');
const short = (t) => (typeof t === 'string' && t.length > 12 ? t.slice(0, 12) + '…' : String(t));
const nowSec = () => Math.floor(Date.now() / 1000);

function log(...a) {
  if (process.env.MTAPI_QUIET) return;
  process.stderr.write('[token] ' + a.map(String).join(' ') + '\n');
}

function clip(s, n = 200) {
  s = String(s ?? '').replace(/\s+/g, ' ');
  return s.length > n ? s.slice(0, n) + '…' : s;
}

// ---------------------------------------------------------------- machineHash

export function machineHashHex() {
  let mid = '';
  try {
    mid = fs.readFileSync('/etc/machine-id', 'utf8').trim();
  } catch {}
  if (!mid) {
    try {
      const p = path.join(
        process.env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share'),
        'dbus', 'machine-id'
      );
      mid = fs.readFileSync(p, 'utf8').trim();
    } catch {}
  }
  if (!mid) throw new Error('machine-id unavailable (/etc/machine-id and dbus machine-id)');
  return crypto
    .createHash('sha256')
    .update('gigatool-register-v2|' + mid.toLowerCase())
    .digest('hex');
}

// ---------------------------------------------------------------- DPoP proof

let lastKeys = null;
export function getLastRegistrationKeys() { return lastKeys; }

function dpopProof({ url, method, iat, jti, keys, athInput }) {
  const header = {
    typ: 'dpop+jwt',
    alg: 'ES256',
    jwk: { kty: 'EC', crv: 'P-256', x: keys.pub.x, y: keys.pub.y },
  };
  const claims = {
    htm: method,
    htu: url,
    iat,
    jti,
    ath: crypto.createHash('sha256').update(athInput).digest('base64url'),
  };
  const signingInput = b64u(JSON.stringify(header)) + '.' + b64u(JSON.stringify(claims));
  const sig = crypto.sign('sha256', Buffer.from(signingInput), {
    key: keys.priv,
    dsaEncoding: 'ieee-p1363',
  });
  return signingInput + '.' + b64u(sig);
}

function newKeys() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
  return { pub: publicKey.export({ format: 'jwk' }), priv: privateKey };
}

// ---------------------------------------------------------------- registration

async function attemptRegister(gateway, { iat, jti, keys, mhHex }) {
  const url = gateway + '/register/v2';
  const dpop = dpopProof({
    url,
    method: 'POST',
    iat,
    jti,
    keys,
    athInput: Buffer.from(mhHex, 'utf8'),
  });
  const body = {
    deviceId: crypto.randomUUID(),
    machineHash: mhHex,
    platform: 'linux',
    version: VERSION,
    product: PRODUCT,
  };

  let res, text;
  try {
    res = await fetch(url, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        dpop,
        'user-agent': 'opencode/local',
        'x-gigatool-version': VERSION,
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(20000),
    });
    text = await res.text();
  } catch (e) {
    return { ok: false, status: 0, reason: 'network', detail: e.message };
  }

  let data = null;
  try { data = JSON.parse(text); } catch {}

  if (res.status === 200 && data?.token) return { ok: true, status: 200, token: data.token };

  const serverTime =
    typeof data?.serverTime === 'number' ? data.serverTime : dateHeaderSec(res.headers);

  return {
    ok: false,
    status: res.status,
    reason: data?.reason || 'http_' + res.status,
    detail: data ? clip(data.error || JSON.stringify(data)) : clip(text),
    serverTime,
  };
}

function dateHeaderSec(headers) {
  const d = headers?.get?.('date');
  if (!d) return null;
  const t = Date.parse(d);
  return Number.isNaN(t) ? null : Math.floor(t / 1000);
}

export async function registerV2(opts = {}) {
  const gateways = opts.gateways || GATEWAYS;
  const maxAttempts = opts.maxAttempts ?? 4;
  const mhHex = opts.machineHashHex || machineHashHex();
  const errors = [];
  let iatSkew = Number(opts.iatSkew || process.env.MTAPI_TEST_SKEW || 0) | 0;
  const fixedJti = opts.jti || process.env.MTAPI_TEST_JTI || null;

  for (const gw of gateways) {
    let driftFixed = false;

    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      const keys = opts.keys && attempt === 0 ? opts.keys : newKeys();
      // opts.jti (test hook) forces the first attempt to reuse a burned jti.
      const jti = attempt === 0 && fixedJti ? fixedJti : crypto.randomUUID();

      const r = await attemptRegister(gw, {
        iat: nowSec() + iatSkew,
        jti,
        keys,
        mhHex,
      });

      if (r.ok) {
        log(`registered at ${gw} (attempt ${attempt + 1}, iat skew ${iatSkew}s)`);
        lastKeys = keys;
        return r.token;
      }

      if (r.reason === 'replayed') {
        log(`${gw}: replayed proof → retry with fresh jti`);
        continue;
      }

      if (r.reason === 'expired') {
        if (driftFixed) {
          errors.push(`${gw}: expired persists (skew ${iatSkew}s)`);
          break;
        }
        const target = r.serverTime;
        if (typeof target === 'number' && target > 0) {
          iatSkew = target - nowSec();
        } else {
          iatSkew = 0;
        }
        driftFixed = true;
        log(`${gw}: proof expired (serverTime=${target ?? 'n/a'}) → retry with iat skew ${iatSkew}s`);
        continue;
      }

      errors.push(`${gw}: ${r.reason}${r.status ? ' HTTP ' + r.status : ''} (${r.detail})`);
      break;
    }
  }

  const err = new Error('v2 DPoP registration failed: ' + (errors.join(' | ') || 'no gateway answered'));
  err.errors = errors;
  throw err;
}

// ---------------------------------------------------------------- stored token

const HELPER_SRC = `const { app, safeStorage } = require('electron');
const fs = require('fs');
app.setName('${APP_NAME}');
app.disableHardwareAcceleration();
app.commandLine.appendSwitch('disable-gpu');
let done = false;
function finish(obj) {
  if (done) return;
  done = true;
  try { fs.writeFileSync(process.env.MT_OUT, JSON.stringify(obj)); } catch (e) {}
  app.quit();
  setTimeout(() => process.exit(0), 200);
}
app.whenReady().then(() => {
  const out = {};
  try { out.backend = safeStorage.getSelectedStorageBackend && safeStorage.getSelectedStorageBackend(); } catch (e) {}
  try { out.available = safeStorage.isEncryptionAvailable(); } catch (e) { out.available = false; }
  try {
    const settings = JSON.parse(fs.readFileSync(process.env.MT_SETTINGS, 'utf8'));
    const enc = settings['gigatoolInstallTokenEnc'];
    if (!enc) { out.error = 'gigatoolInstallTokenEnc missing in settings'; }
    else { out.token = safeStorage.decryptString(Buffer.from(enc, 'base64')); out.ok = !!out.token; }
  } catch (e) { out.error = String(e && e.message || e); }
  finish(out);
});
setTimeout(() => finish({ error: 'electron helper timeout' }), 20000);
`;

export async function getStoredToken() {
  if (!fs.existsSync(SETTINGS_PATH)) {
    log('no settings file: ' + SETTINGS_PATH);
    return null;
  }
  if (!fs.existsSync(ELECTRON)) {
    log('electron not found: ' + ELECTRON);
    return null;
  }

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mtapi-token-'));
  const helper = path.join(dir, 'decrypt.cjs');
  const outPath = path.join(dir, 'out.json');
  const userData = path.join(dir, 'ud');
  fs.writeFileSync(helper, HELPER_SRC, { mode: 0o600 });

  const env = {
    ...process.env,
    MT_SETTINGS: SETTINGS_PATH,
    MT_OUT: outPath,
    ELECTRON_DISABLE_SECURITY_WARNINGS: '1',
  };

  try {
    await execFileP(
      ELECTRON,
      ['--no-sandbox', '--no-first-run', '--user-data-dir=' + userData, helper],
      { env, timeout: 30000, maxBuffer: 1 << 20 }
    );
  } catch (e) {
    // Electron often exits non-zero on shutdown; the result file is authoritative.
    if (e.code !== 'ETIMEDOUT' && !fs.existsSync(outPath)) {
      log('electron failed: ' + clip(e.message));
      return null;
    }
  }

  let data = null;
  try {
    data = JSON.parse(fs.readFileSync(outPath, 'utf8'));
  } catch {
    log('electron produced no result file');
    return null;
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }

  if (data.token) {
    log(`stored token decrypted (backend ${data.backend || '?'})`);
    return data.token;
  }
  log('stored decrypt failed: ' + clip(data.error || JSON.stringify(data)));
  return null;
}

// ---------------------------------------------------------------- /me

export async function validateToken(token, opts = {}) {
  if (!token || typeof token !== 'string') return { valid: false, error: 'no token' };
  const gateways = opts.gateways || GATEWAYS;
  const errors = [];

  for (const gw of gateways) {
    try {
      const res = await fetch(gw + '/me', {
        headers: {
          authorization: 'Bearer ' + token,
          'user-agent': 'opencode/local',
          'x-gigatool-version': VERSION,
        },
        signal: AbortSignal.timeout(15000),
      });
      const text = await res.text();
      let body = null;
      try { body = JSON.parse(text); } catch {}
      if (res.status === 200) return { valid: true, status: 200, gateway: gw, body };
      errors.push(`${gw}: HTTP ${res.status} ${clip(body?.error || text)}`);
    } catch (e) {
      errors.push(`${gw}: ${clip(e.message)}`);
    }
  }
  return { valid: false, error: errors.join(' | '), errors };
}

export async function tokenIsValid(token, opts = {}) {
  return (await validateToken(token, opts)).valid;
}

// ---------------------------------------------------------------- getToken


// ---------------------------------------------------------------- limit reset (like the app patch)

const RESET_CACHE = process.env.MTAPI_TOKEN_CACHE || path.join(os.tmpdir(), 'mtapi-token-cache.json');

function randomHex64() {
  return crypto.randomBytes(32).toString('hex');
}

export function readCachedResetToken() {
  try {
    const d = JSON.parse(fs.readFileSync(RESET_CACHE, 'utf8'));
    if (d && typeof d.token === 'string' && d.token) return d.token;
  } catch {}
  return null;
}

export function writeCachedResetToken(token) {
  try { fs.writeFileSync(RESET_CACHE, JSON.stringify({ token, at: Date.now() }), { mode: 0o600 }); } catch {}
}

/**
 * Full identity reset, mirroring the app's "reset device identity" patch.
 * Mints a brand-new deviceId AND a synthetic machineHash, so the gateway sees a
 * fresh install and grants a fresh limit allotment. Returns a new token.
 */
export async function resetIdentity(opts = {}) {
  const token = await registerV2({
    ...opts,
    machineHashHex: opts.machineHashHex || randomHex64(),
    maxAttempts: opts.maxAttempts ?? 3,
  });
  writeCachedResetToken(token);
  log('identity reset — new device + synthetic machineHash');
  return token;
}

export async function getTokenInfo(opts = {}) {
  const t0 = Date.now();
  const preferStored = opts.preferStored !== false && !opts.forceRegister;

  if (preferStored) {
    const stored = await getStoredToken();
    if (stored) {
      const me = await validateToken(stored, opts);
      if (me.valid) {
        log(`using stored token ${short(stored)} (/me 200 via ${me.gateway})`);
        return { token: stored, source: 'stored', valid: true, me, ms: Date.now() - t0 };
      }
      log(`stored token rejected (${clip(me.error)}) → registering`);
    }
  }

  const token = await registerV2(opts);
  const me = await validateToken(token, opts);
  log(`fresh token ${short(token)} /me ${me.valid ? '200' : 'failed: ' + clip(me.error)}`);
  return { token, source: 'registered', valid: me.valid, me, ms: Date.now() - t0 };
}

let memo = null;

export async function getToken(opts = {}) {
  if (memo) return memo;
  const info = await getTokenInfo(opts);
  memo = info.token;
  return memo;
}

// ---------------------------------------------------------------- CLI

function isCli() {
  if (!process.argv[1]) return false;
  try {
    return path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
  } catch {
    return false;
  }
}

if (isCli()) {
  const argv = process.argv.slice(2);
  const json = argv.includes('--json');
  const storedOnly = argv.includes('--stored');
  const forceRegister = argv.includes('--register');
  if (argv.includes('--quiet')) process.env.MTAPI_QUIET = '1';

  (async () => {
    if (storedOnly) {
      const token = await getStoredToken();
      if (!token) throw new Error('no stored token');
      const me = await validateToken(token);
      if (json) {
        console.log(JSON.stringify({
          source: 'stored',
          prefix: short(token),
          tokenLength: token.length,
          valid: me.valid,
          me: me.valid
            ? { status: 200, ok: me.body?.ok, deviceId: me.body?.deviceId, gateway: me.gateway }
            : { error: me.error },
        }));
      }
      else {
        console.log(`token[stored]  ${short(token)}`);
        console.log(me.valid ? `/me -> 200  ok=${me.body?.ok}  deviceId=${me.body?.deviceId}` : `/me -> FAILED (${clip(me.error)})`);
      }
      if (!me.valid) process.exitCode = 1;
      return;
    }

    const info = await getTokenInfo({ preferStored: !forceRegister });
    if (json) {
      console.log(JSON.stringify({
        source: info.source,
        prefix: short(info.token),
        tokenLength: info.token.length,
        valid: info.valid,
        ms: info.ms,
        me: info.valid ? { ok: info.me.body?.ok, deviceId: info.me.body?.deviceId, gateway: info.me.gateway } : info.me,
      }));
    } else {
      console.log(`token[${info.source}]  ${short(info.token)}  (${info.token.length} chars, ${info.ms} ms)`);
      if (info.valid) {
        console.log(`/me -> 200  ok=${info.me.body?.ok}  deviceId=${info.me.body?.deviceId}  gw=${info.me.gateway}`);
      } else {
        console.log(`/me -> FAILED (${clip(info.me.error)})`);
      }
    }
    if (!info.valid) process.exitCode = 1;
  })().catch((e) => {
    process.stderr.write('FAILED: ' + (e?.message || e) + '\n');
    process.exit(1);
  });
}
