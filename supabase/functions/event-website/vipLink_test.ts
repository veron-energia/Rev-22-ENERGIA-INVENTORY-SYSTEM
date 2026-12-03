// The "Already registered? Get VIP" email's sending (554; the owner, 3 Dec 2026): one hand-over to
// Pabbly with the auth emails' sender, the shared email budget first, the outcome recorded, never
// retried, and nothing sent when anything is off. Offline: the database and Pabbly are faked.

import { assert, assertEquals, assertFalse } from 'jsr:@std/assert@1';
import { MissingConfigError } from '../_shared/auth-email/config.ts';
import { hashKey } from '../_shared/auth-email/ratelimit.ts';
import { fakeAdmin, testConfig } from '../_shared/auth-email/tests/support.ts';
import { checkDeliver, sendVipLink } from './vipLink.ts';
import { TOKEN_1, TOKEN_2 } from './fixtures.ts';

const ID = '5e4d3c2b-1a09-4f8e-9d7c-6b5a49382716';
const part = (over: Record<string, unknown> = {}) => ({
  id: ID, to: 'Ada.Stored@example.com', site_url: 'https://seminar.example.com', event_title: 'Healthy Wealthy Christmas',
  tokens: [TOKEN_1], ...over,
});
const allow = { auth_email_take: () => ({ allowed: true, retry_after_seconds: 0 }), auth_email_record_outcome: () => null };

function pabbly(respond: (init: RequestInit) => Promise<Response> = () => Promise.resolve(new Response('{"status":"success"}', { status: 200 }))) {
  const seen: { url: string; init: RequestInit }[] = [];
  const fetchImpl = ((url: string | URL | Request, init?: RequestInit) => {
    seen.push({ url: String(url), init: init as RequestInit });
    return respond(init as RequestInit);
  }) as typeof fetch;
  return { seen, fetchImpl };
}
const outcomes = (calls: { fn: string; args: Record<string, unknown> }[]) => calls.filter((c) => c.fn === 'auth_email_record_outcome').map((c) => c.args);

async function logsOf<T>(fn: () => Promise<T>): Promise<[T, string]> {
  const lines: string[] = [];
  const original = console.log;
  console.log = (...args: unknown[]) => { lines.push(args.map(String).join(' ')); };
  try { return [await fn(), lines.join('\n')]; } finally { console.log = original; }
}

Deno.test('one email: to the stored address, the auth emails\' sender, action event_vip_link, role guest, the links; the budget first; the outcome recorded', async () => {
  const admin = fakeAdmin(allow);
  const p = pabbly();
  const config = testConfig();
  const outcome = await sendVipLink(admin, part({ tokens: [TOKEN_1, TOKEN_2] }), { loadConfig: () => config, fetchImpl: p.fetchImpl });
  assertEquals(outcome, 'accepted');
  assertEquals(p.seen.length, 1);
  assertEquals(p.seen[0].url, config.pabblyWebhookUrl);
  assertEquals((p.seen[0].init.headers as Record<string, string>)['Idempotency-Key'], ID);
  const body = JSON.parse(String(p.seen[0].init.body));
  assertEquals([body.to, body.action_type, body.recipient_role, body.request_id, body.from_name, body.from_email, body.reply_to, body.delivery_secret],
    ['Ada.Stored@example.com', 'event_vip_link', 'guest', ID, config.fromName, config.fromAddress, config.replyTo, config.pabblySharedSecret]);
  assertEquals(body.subject, 'Your VIP link for Healthy Wealthy Christmas');
  for (const t of [TOKEN_1, TOKEN_2]) {
    assert(body.html.includes(`https://seminar.example.com/vip/${t}`));
    assert(body.text.includes(`https://seminar.example.com/vip/${t}`));
  }
  const hash = await hashKey('ada.stored@example.com', config.hashSecret, 'email');
  assertEquals(admin.calls[0], { fn: 'auth_email_take', args: { p_bucket: 'send', p_recipient_hash: hash } });
  assertEquals(outcomes(admin.calls), [{ p_request_id: ID, p_action: 'vip_link', p_outcome: 'accepted', p_recipient_hash: hash,
    p_http_status: 200, p_detail: '{"status":"success"}' }]);
});

Deno.test('a deliver part that is off in any way sends nothing and takes no budget', async () => {
  const bad = [
    part({ tokens: ['vip_short'] }), part({ tokens: [] }), part({ tokens: [TOKEN_1, TOKEN_1] }),
    part({ tokens: Array.from({ length: 11 }, (_, i) => 'vip_' + 'abcdefghijklmnopqrstuvwxy' + 'abcdefghijk'[i]) }),
    part({ site_url: 'http://seminar.example.com' }), part({ site_url: 'https://seminar.example.com/path' }),
    part({ site_url: 'javascript:alert(1)' }), part({ to: 'not an email' }), part({ to: 'a@b.co\r\nBcc: x@y.z' }),
    part({ event_title: '' }), part({ id: 'nope' }), part({ id: undefined }), null, 'text', [],
  ];
  for (const d of bad) {
    const admin = fakeAdmin(allow);
    const p = pabbly();
    const outcome = await sendVipLink(admin, d, { loadConfig: () => testConfig(), fetchImpl: p.fetchImpl });
    assertEquals(outcome, 'failed', JSON.stringify(d));
    assertEquals(p.seen.length, 0);
    assertEquals(admin.calls.some((c) => c.fn === 'auth_email_take'), false);
    const rec = outcomes(admin.calls);
    if (d && typeof d === 'object' && !Array.isArray(d) && (d as { id?: unknown }).id === ID) {
      assertEquals(rec.map((r) => [r.p_outcome, r.p_detail]), [['failed', 'bad_deliver']]);
    } else {
      assertEquals(rec.length, 0); // no request id to record it under
    }
  }
  assertEquals(checkDeliver(part()), part() as unknown);
});

Deno.test('the budget full, or the limiter not answering: nothing sent (suppressed)', async () => {
  for (const [take, detail] of [[() => ({ allowed: false, retry_after_seconds: 100, action: 'email_day' }), 'rate_limited:email_day'],
    [() => new Error('database down'), 'limiter_unavailable']] as [() => unknown, string][]) {
    const admin = fakeAdmin({ ...allow, auth_email_take: take });
    const p = pabbly();
    const outcome = await sendVipLink(admin, part(), { loadConfig: () => testConfig(), fetchImpl: p.fetchImpl });
    assertEquals([outcome, p.seen.length], ['suppressed', 0]);
    assertEquals(outcomes(admin.calls).map((r) => [r.p_outcome, r.p_detail]), [['suppressed', detail]]);
  }
});

Deno.test('Pabbly refusing, timing out or unreachable: recorded, and never tried again', async () => {
  const cases: [(init: RequestInit) => Promise<Response>, string][] = [
    [() => Promise.resolve(new Response('bad', { status: 500 })), 'provider_rejected'],
    [(init) => new Promise((_, reject) => init.signal?.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')))), 'timeout'],
    [() => Promise.reject(new TypeError('connection refused')), 'failed'],
  ];
  for (const [respond, expected] of cases) {
    const admin = fakeAdmin(allow);
    const p = pabbly(respond);
    const outcome = await sendVipLink(admin, part(), { loadConfig: () => testConfig({ pabblyTimeoutMs: 1000 }), fetchImpl: p.fetchImpl });
    assertEquals([outcome, p.seen.length], [expected, 1]);
    assertEquals(outcomes(admin.calls).map((r) => [r.p_request_id, r.p_action, r.p_outcome]), [[ID, 'vip_link', expected]]);
  }
});

Deno.test('the mail settings missing: nothing sent, and only their names are logged', async () => {
  const admin = fakeAdmin(allow);
  const p = pabbly();
  const [outcome, log] = await logsOf(() => sendVipLink(admin, part(), {
    loadConfig: () => { throw new MissingConfigError(['PABBLY_AUTH_EMAIL_WEBHOOK_URL', 'AUTH_EMAIL_FROM_ADDRESS']); }, fetchImpl: p.fetchImpl }));
  assertEquals([outcome, p.seen.length], ['failed', 0]);
  assertEquals(outcomes(admin.calls).map((r) => [r.p_outcome, r.p_detail]), [['failed', 'not_configured']]);
  assert(log.includes('PABBLY_AUTH_EMAIL_WEBHOOK_URL AUTH_EMAIL_FROM_ADDRESS'));
  assertFalse(log.includes('Ada.Stored'));
});

Deno.test('neither the logs nor the delivery row hold the address, a token or a link, even when Pabbly echoes the message', async () => {
  const admin = fakeAdmin(allow);
  const echo = pabbly((init) => Promise.resolve(new Response(`rejected: ${String(init.body)}`, { status: 422 })));
  const [, log] = await logsOf(() => sendVipLink(admin, part(), { loadConfig: () => testConfig(), fetchImpl: echo.fetchImpl }));
  const rec = JSON.stringify(outcomes(admin.calls));
  for (const secret of ['Ada.Stored', 'ada.stored', TOKEN_1, 'shared-secret-value']) {
    assertFalse(log.includes(secret), `logged ${secret}`);
    assertFalse(rec.includes(secret), `recorded ${secret}`);
  }
  assertFalse(log.includes('/vip/'));
  assert(rec.includes('[token]') && rec.includes('[secret]'));
  assert(log.includes(ID));
  assert(log.includes('"outcome":"provider_rejected"'));
});
