// One message from an event's website in, one database call out (436).
//
// Order of checks: configuration, the request envelope (POST, JSON, a
// Content-Length of at most MAX_BODY_BYTES), the key's shape, the timestamp,
// the request id's shape, then the key itself (event_web_key_check(key hash):
// unknown, revoked, of an event without website settings or deleted: bad_key),
// and only then the body: at most MAX_BODY_BYTES read with a hard ceiling,
// UTF-8 JSON, the contract's whitelist, a request id for a write, and one RPC:
// event_web_call(key hash, request id, type, body). The database decides
// everything else (the key again, the event, replays, the rate, the business
// rules) and its answer is passed back.
//
// 526 (security audit of 17 Nov 2026, L11; the user, 18 Nov 2026): the key is
// checked before the body is read or parsed, so a request without a working
// key costs no parsing. Signing requests (binding the timestamp to the body)
// waits until after the Christmas event of 20 Dec 2026: the live website would
// have to change.
//
// Status codes are the website's retry signal (contract ERRORS): 503 means try
// again (a passing fault: a database error other than class 22, the network);
// 429 means try again after Retry-After (the key's sign-up budget is used up;
// HitPay's notices have their own); any other 4xx is final for that request. A database error of SQLSTATE class 22
// (data exception) is 400 invalid_request, field body: the same message would
// be refused on every retry.
//
// Logs: the type, the event code, the request id, the business id, the outcome
// and how long it took. Never a name, phone, email, upgrade token, key or body.
//
// 554 ("Already registered? Get VIP", the owner, 3 Dec 2026): vip_link_request
// goes to its own function, event_web_vip_link_request (never event_web_call),
// whose answer may carry a `deliver` part (the stored email and the tokens).
// The website gets a LITERAL { ok: true, test, status: 'received' }, never the
// database's answer; the email is sent after the answer (deps.background,
// EdgeRuntime.waitUntil in index.ts) by deps.sendVipLink (vipLink.ts).
//
// Kept free of the Supabase SDK so the tests run offline; index.ts supplies the
// real client.

import { logEvent } from '../_shared/auth-email/diagnostics.ts';
import { MissingConfigError, type EventWebsiteConfig } from './config.ts';
import {
  ERRORS, HEADER_KEY, HEADER_REQUEST_ID, HEADER_TIMESTAMP, MAX_BODY_BYTES, REQUEST_ID_RE, isWriteType, type ErrorCode,
} from './contract.ts';
import { keyShaped, sha256Hex, timestampProblem } from './keys.ts';
import { aboutOf, validateRequest } from './validate.ts';

export { MAX_BODY_BYTES };

/** Just enough of a Supabase client to call an RPC. */
export interface RpcClient {
  rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{
    data: unknown;
    error: { message?: string; code?: string } | null;
  }>;
}

export interface EventWebsiteDeps {
  loadConfig: () => EventWebsiteConfig;
  makeClient: (config: EventWebsiteConfig) => RpcClient;
  /** Milliseconds since the epoch. A seam for the freshness window. */
  now?: () => number;
  /** 554: runs a task after the answer is sent (EdgeRuntime.waitUntil). Without it the task is awaited before answering. */
  background?: (task: Promise<unknown>) => void;
  /** 554: sends one VIP link email from the database's `deliver` part (vipLink.ts's sendVipLink). Never throws. */
  sendVipLink?: (admin: RpcClient, deliver: unknown) => Promise<unknown>;
}

function reply(body: Record<string, unknown>, status: number, extra: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...extra },
  });
}

function fail(error: ErrorCode, extra: { field?: string; retry_after_seconds?: number } = {}): Response {
  const headers: Record<string, string> = {};
  if (error === 'method_not_allowed') headers.Allow = 'POST';
  if (extra.retry_after_seconds) headers['Retry-After'] = String(extra.retry_after_seconds);
  return reply({ ok: false, error, ...extra }, ERRORS[error].http, headers);
}

const safeCode = (code: unknown): string => (typeof code === 'string' && /^[A-Za-z0-9_]{1,16}$/.test(code) ? code : 'unknown');
/** SQLSTATE class 22, data exception: a value the database will never accept. */
const isDataException = (code: string): boolean => /^22[0-9A-Z]{3}$/.test(code);
const isObject = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === 'object' && !Array.isArray(v);

export async function handleRequest(req: Request, deps: EventWebsiteDeps): Promise<Response> {
  const now = deps.now ?? Date.now;
  const started = now();

  let config: EventWebsiteConfig;
  try {
    config = deps.loadConfig();
  } catch (error) {
    if (error instanceof MissingConfigError) {
      logEvent('event_website.config_missing', { names: error.names.join(' ') });
      return fail('not_configured');
    }
    throw error;
  }

  if (req.method !== 'POST') return fail('method_not_allowed');
  const contentType = req.headers.get('content-type') ?? '';
  if (!contentType.toLowerCase().split(';')[0].trim().endsWith('application/json')) return fail('unsupported_media_type');
  if (Number(req.headers.get('content-length') ?? '0') > MAX_BODY_BYTES) return fail('payload_too_large');

  const key = req.headers.get(HEADER_KEY);
  if (!keyShaped(key)) {
    logEvent('event_website.bad_key', { reason: key ? 'malformed' : 'missing' });
    return fail('bad_key');
  }
  const stale = timestampProblem(req.headers.get(HEADER_TIMESTAMP), Math.floor(started / 1000));
  if (stale) {
    logEvent('event_website.bad_timestamp', { reason: stale });
    return fail('bad_timestamp');
  }
  const requestId = req.headers.get(HEADER_REQUEST_ID);
  if (requestId !== null && !REQUEST_ID_RE.test(requestId)) {
    return fail('invalid_request', { field: HEADER_REQUEST_ID });
  }

  // 526: the key itself, before a byte of the body is read. The same answer as
  // event_web_call gives for it (bad_key, 401); a database that cannot answer
  // is a passing fault (503 retry). Nothing of the key is logged.
  const keyHash = await sha256Hex(key);
  let admin: RpcClient;
  try {
    admin = deps.makeClient(config);
    const known = await admin.rpc('event_web_key_check', { p_key_hash: keyHash });
    if (known.error) {
      logEvent('event_website.retry', { code: safeCode(known.error.code), step: 'key_check', ms: now() - started });
      return fail('retry');
    }
    if (!isObject(known.data) || typeof known.data.ok !== 'boolean') {
      logEvent('event_website.retry', { code: 'unexpected_result', step: 'key_check', ms: now() - started });
      return fail('retry');
    }
    if (known.data.ok === false) {
      logEvent('event_website.bad_key', { reason: 'refused' });
      return fail('bad_key');
    }
  } catch {
    logEvent('event_website.retry', { code: 'network', step: 'key_check', ms: now() - started });
    return fail('retry');
  }

  const raw = await readCapped(req, MAX_BODY_BYTES);
  if (raw === null) return fail('payload_too_large');

  let parsed: unknown;
  try {
    parsed = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(raw));
  } catch {
    return fail('invalid_json');
  }
  const checked = validateRequest(parsed);
  if (!checked.ok) {
    // The field's path, never its value.
    logEvent('event_website.invalid_request', { field: checked.field });
    return fail('invalid_request', { field: checked.field });
  }
  const request = checked.value;
  const type = request.type;
  const write = isWriteType(type);
  if (write && requestId === null) return fail('invalid_request', { field: HEADER_REQUEST_ID });
  const about = { type, event: request.event, request_id: write ? requestId : null, ...aboutOf(request) };
  const vipLink = type === 'vip_link_request';

  let data: unknown;
  try {
    const answer = vipLink
      ? await admin.rpc('event_web_vip_link_request', { p_key_hash: keyHash, p_request_id: requestId, p_body: request })
      : await admin.rpc('event_web_call', {
        p_key_hash: keyHash,
        p_request_id: write ? requestId : null,
        p_type: type,
        p_body: request,
      });
    if (answer.error) {
      // The code only. A Postgres message can quote the row it refused.
      const code = safeCode(answer.error.code);
      if (isDataException(code)) {
        logEvent('event_website.invalid_request', { ...about, field: 'body', code, ms: now() - started });
        return fail('invalid_request', { field: 'body' });
      }
      logEvent('event_website.retry', { ...about, code, ms: now() - started });
      return fail('retry');
    }
    data = answer.data;
  } catch {
    logEvent('event_website.retry', { ...about, code: 'network', ms: now() - started });
    return fail('retry');
  }

  if (!isObject(data) || typeof data.ok !== 'boolean') {
    logEvent('event_website.retry', { ...about, code: 'unexpected_result', ms: now() - started });
    return fail('retry');
  }
  if (data.ok === false) {
    const code = typeof data.error === 'string' && data.error in ERRORS ? data.error as ErrorCode : null;
    if (!code) {
      logEvent('event_website.retry', { ...about, code: 'unexpected_result', ms: now() - started });
      return fail('retry');
    }
    logEvent('event_website.refused', { ...about, error: code, field: typeof data.field === 'string' ? data.field : null, ms: now() - started });
    return fail(code, {
      ...(typeof data.field === 'string' ? { field: data.field } : {}),
      ...(typeof data.retry_after_seconds === 'number' ? { retry_after_seconds: data.retry_after_seconds } : {}),
    });
  }
  if (vipLink) {
    // 554: the answer is a literal; nothing of the database's answer (the deliver part: the stored
    // email, the tokens) reaches the website, and nothing says whether an email goes out.
    const deliver = data.deliver;
    if (deliver !== undefined && deliver !== null) {
      const send = deps.sendVipLink;
      const task = send ? Promise.resolve().then(() => send(admin, deliver)).catch(() => undefined) : Promise.resolve();
      if (!send) logEvent('event_website.vip_link_delivery', { request: null, outcome: 'failed', reason: 'not_wired' });
      if (deps.background) deps.background(task); else await task;
    }
    logEvent('event_website.done', { ...about, status: 'received', ms: now() - started });
    return reply({ ok: true, test: data.test === true, status: 'received' }, 200);
  }
  logEvent('event_website.done', { ...about, status: typeof data.status === 'string' ? data.status : null, ms: now() - started });
  return reply(data, 200);
}

// Content-Length can lie or be absent (chunked). Read with a hard ceiling.
async function readCapped(req: Request, limit: number): Promise<Uint8Array | null> {
  if (!req.body) return new Uint8Array(0);
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value) {
        total += value.byteLength;
        if (total > limit) { await reader.cancel().catch(() => {}); return null; }
        chunks.push(value);
      }
    }
  } finally {
    reader.releaseLock?.();
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) { merged.set(c, offset); offset += c.byteLength; }
  return merged;
}
