// Sends the "Already registered? Get VIP" email (554; the owner, 3 Dec 2026), after the website has
// had its answer.
//
// event_web_vip_link_request hands the handler a `deliver` part only when an email is to go out:
// { id (its row, the email's request id), to (the email STORED on the registration), site_url,
// event_title, tokens }. Nothing of it ever reaches the website. Here:
//   1. every part is checked again (a UUID, an email's shape, an https origin, 1-10 tokens of the
//      contract's shape); anything off sends nothing and records 'failed';
//   2. the auth emails' settings (Pabbly webhook and secret, sender, reply-to, the hash secret):
//      secrets every function already sees, none added; missing sends nothing and logs their names;
//   3. one place in the shared email budget (security audit of 17 Nov 2026, M6: 60 a day in all,
//      5 a day to one address): full, or the limiter not answering, sends nothing ('suppressed');
//   4. one hand-over to Pabbly (action type event_vip_link), never retried: a timeout may have sent;
//   5. the outcome in auth_email_deliveries (request id = the row's id, action 'vip_link', the
//      recipient only as the existing HMAC), and a log line with the request id, the outcome and the
//      HTTP status. Never the address, a token or a link.
//
// Kept free of the Supabase SDK, like the handler, so the tests run offline.

import { MissingConfigError, type AuthEmailConfig } from '../_shared/auth-email/config.ts';
import { logEvent, recordOutcome, safeDetail, type DeliveryOutcome } from '../_shared/auth-email/diagnostics.ts';
import { deliver } from '../_shared/auth-email/pabbly.ts';
import { hashKey, takeSendSlot, type RpcRunner } from '../_shared/auth-email/ratelimit.ts';
import { LIMITS, MAX_PEOPLE, UPGRADE_TOKEN_RE } from './contract.ts';
import { renderVipLinkEmail } from './vipLinkEmail.ts';

export interface VipLinkDeliver {
  id: string;
  to: string;
  site_url: string;
  event_title: string;
  tokens: string[];
}

export interface VipLinkDeps {
  loadConfig: () => AuthEmailConfig;
  fetchImpl?: typeof fetch;
}

const ROW_ID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SITE_RE = /^https:\/\/[a-z0-9.-]+$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const OWN_REASONS = /^(bad_deliver|not_configured|limiter_unavailable|rate_limited:[a-z_]+)$/;
// Pabbly's answer may echo the message: the address, a token or the delivery secret never reach the
// delivery row.
const scrub = (detail: string, d: VipLinkDeliver, secret: string): string =>
  (secret ? detail.split(secret).join('[secret]') : detail).split(d.to).join('[email]')
    .replace(/vip_[a-z2-7]+/g, '[token]').replace(/[^\s"']+@[^\s"']+/g, '[email]');
const isObject = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === 'object' && !Array.isArray(v);

/** The deliver part, checked; null when anything about it is off. */
export function checkDeliver(value: unknown): VipLinkDeliver | null {
  if (!isObject(value)) return null;
  const { id, to, site_url, event_title, tokens } = value;
  if (typeof id !== 'string' || !ROW_ID_RE.test(id)) return null;
  if (typeof to !== 'string' || to.length > LIMITS.email || /[\r\n]/.test(to) || !EMAIL_RE.test(to)) return null;
  if (typeof site_url !== 'string' || !SITE_RE.test(site_url)) return null;
  if (typeof event_title !== 'string' || event_title.trim() === '' || event_title.length > 300) return null;
  if (!Array.isArray(tokens) || tokens.length < 1 || tokens.length > MAX_PEOPLE) return null;
  if (!tokens.every((t) => typeof t === 'string' && UPGRADE_TOKEN_RE.test(t)) || new Set(tokens).size !== tokens.length) return null;
  return { id, to, site_url, event_title, tokens: tokens as string[] };
}

/** One email, never retried. Resolves with what became of it; never throws. */
export async function sendVipLink(admin: RpcRunner<{ data: unknown; error: { message?: string } | null }>, part: unknown,
  deps: VipLinkDeps): Promise<DeliveryOutcome> {
  const rowId = isObject(part) && typeof part.id === 'string' && ROW_ID_RE.test(part.id) ? part.id : null;
  const done = async (outcome: DeliveryOutcome, extra: { recipientHash?: string | null; httpStatus?: number | null; detail?: string } = {}) => {
    if (rowId) {
      await recordOutcome(admin, { requestId: rowId, action: 'vip_link', outcome, recipientHash: extra.recipientHash ?? null,
        httpStatus: extra.httpStatus ?? null, detail: extra.detail ?? null });
    }
    // Only this file's own reasons are logged; Pabbly's text never is (it may echo the message back).
    logEvent('event_website.vip_link_delivery', { request: rowId, outcome, http_status: extra.httpStatus ?? null,
      ...(extra.detail && OWN_REASONS.test(extra.detail) ? { reason: extra.detail } : {}) });
    return outcome;
  };
  try {
    const d = checkDeliver(part);
    if (!d) return await done('failed', { detail: 'bad_deliver' });

    let config: AuthEmailConfig;
    try {
      config = deps.loadConfig();
    } catch (error) {
      if (error instanceof MissingConfigError) {
        logEvent('event_website.vip_link_config_missing', { request: rowId, names: error.names.join(' ') });
        return await done('failed', { detail: 'not_configured' });
      }
      throw error;
    }

    const recipientHash = await hashKey(d.to.toLowerCase(), config.hashSecret, 'email');
    const slot = await takeSendSlot(admin, { recipientHash });
    if (slot.result !== 'ok') {
      return await done('suppressed', { recipientHash, detail: slot.result === 'full' ? `rate_limited:${slot.action ?? 'send'}` : 'limiter_unavailable' });
    }

    const message = renderVipLinkEmail(d.event_title, d.tokens.map((t) => `${d.site_url}/vip/${t}`));
    const result = await deliver(config, {
      requestId: d.id, actionType: 'event_vip_link', to: d.to, subject: message.subject, html: message.html, text: message.text,
      recipientRole: 'guest',
    }, deps.fetchImpl);
    return await done(result.outcome, { recipientHash, httpStatus: result.httpStatus, detail: scrub(result.detail, d, config.pabblySharedSecret) });
  } catch (error) {
    // deliver() and the RPC helpers do not throw; anything else is a bug: nothing more is sent.
    return await done('failed', { detail: safeDetail(String(error), 120).replace(/vip_[a-z2-7]+/g, '[token]').replace(/[^\s"']+@[^\s"']+/g, '[email]') });
  }
}
