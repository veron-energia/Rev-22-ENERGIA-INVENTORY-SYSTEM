// Free or paid entry as a setting, and the website taking the fee (564), as staff see it on Events: the real page,
// rendered in jsdom against a fake server that answers as event_entry, event_entry_save, event_web_guest_extras and
// event_vip_orders_list do. It talks to nothing; scripts/events/tests/free-or-paid-entry-564.sql tests the database,
// and paid-entry.test.mjs (561) what an event with paid entry already shows.
//
// It checks what the page promises:
//   * a database with 561 only (its answer lacks the new keys) or without 561 (no function) looks exactly as before:
//     no setting button, no list;
//   * staff see the setting, an Owner or Manager changes it (Change entry), and not on an event that has ended;
//   * free -> paid sends the exact arguments with the price in dollars as a number, the upgrade price is computed as
//     they type, wrong prices are told in words, the database's reason (set_problem) and its refusals are shown, an
//     answer that never came is read again before it is called "not saved", and paid -> free says what goes off sale;
//   * those who signed up on the website and have not paid are listed with what waits and a payment link that is
//     copied exactly as the VIP link is, and an export;
//   * the note on free website sign-ups changes when the website takes the fee;
//   * To match and Website orders say Standard, VIP and VIP upgrade for what each person bought, and VIP-only orders
//     read as before.
//
// Every name, email and phone here is invented (phones from ACMA's fictional ranges, emails @example.com).
// Run: node --test scripts/events/tests/entry-setting.test.mjs
process.env.TZ = 'America/Los_Angeles';

import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { build } from 'esbuild';
import { setupDom, driver } from '../../ui/page-harness.mjs';

const REPO = fileURLToPath(new URL('../../../', import.meta.url));
const dom = setupDom('https://events.invalid/');
const built = await build({
  stdin: {
    contents: `
      import React from 'react';
      export { default as EventsPage } from './src/pages/EventsPage';
      export { UNPAID_COLUMNS } from './src/components/events/PaidEntry';
      export { VIP_ORDER_COLUMNS } from './src/components/events/VipOrdersSection';
      export * as model from './src/components/events/model';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react';
      export { React };`,
    loader: 'tsx', resolveDir: REPO,
  },
  bundle: true, write: false, format: 'esm', jsx: 'automatic', platform: 'browser',
  loader: { '.css': 'empty' }, logLevel: 'silent',
  define: { 'process.env.NODE_ENV': '"development"', 'import.meta.env': '{}' },
  plugins: [{ name: 'stubs', setup(b) {
    b.onResolve({ filter: /(^|\/)lib\/supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /(^|\/)context\/AuthContext$/ }, () => ({ path: 'auth', namespace: 'stub' }));
    b.onResolve({ filter: /^xlsx$/ }, () => ({ path: 'xlsx', namespace: 'stub' }));
    b.onResolve({ filter: /\?raw$/ }, a => ({ path: join(a.resolveDir, a.path.replace(/\?raw$/, '')), namespace: 'raw' }));
    b.onLoad({ filter: /.*/, namespace: 'raw' }, a => ({ loader: 'text', contents: readFileSync(a.path, 'utf8') }));
    b.onLoad({ filter: /^supabase$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: 'export const supabase = { from: (...a) => globalThis.__server.from(...a), rpc: (...a) => globalThis.__server.rpc(...a) };' }));
    b.onLoad({ filter: /^auth$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: 'export const useAuth = () => globalThis.__auth; export const AuthProvider = ({ children }) => children;' }));
    // An export is captured: the sheet's name, the file's name and the rows as plain values.
    b.onLoad({ filter: /^xlsx$/, namespace: 'stub' }, () => ({ loader: 'js', contents: `
      export const utils = {
        json_to_sheet: (body, opts) => ({ body, header: opts.header }),
        book_new: () => ({ sheets: [] }),
        book_append_sheet: (wb, ws, name) => { wb.sheets.push({ name, ws }); },
      };
      export const writeFile = (wb, file) => { (globalThis.__exports ??= []).push({ file, sheet: wb.sheets[0].name, header: wb.sheets[0].ws.header, body: wb.sheets[0].ws.body }); };` }));
  } }],
});
const mod = await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));
const { React, EventsPage, model, UNPAID_COLUMNS, VIP_ORDER_COLUMNS } = mod;
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

// The clipboard, captured.
const clipboard = [];
Object.defineProperty(dom.window.navigator, 'clipboard', { value: { writeText: async t => { clipboard.push(t); } }, configurable: true });

// ── the fake server ────────────────────────────────────────────────────────
const TODAY = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const addDays = (day, n) => { const [y, m, dd] = day.split('-').map(Number); return new Date(Date.UTC(y, m - 1, dd + n)).toISOString().slice(0, 10); };
const DAYS = [TODAY, addDays(TODAY, 1), addDays(TODAY, 2)];
const PAST_DAYS = [addDays(TODAY, -4), addDays(TODAY, -3), addDays(TODAY, -2)];
const SITE = 'https://seminar.example.com';
const refusal = (message, code = 'P0001') => Object.assign(new Error(message), { refused: true, code });
const MISSING = () => { throw refusal('Could not find the function in the schema cache', 'PGRST202'); };
const NO_ANSWER = () => { throw refusal('TypeError: Failed to fetch', ''); };

const unpaidPeople = () => [
  { person_id: 'pp-1', name: 'Test Wanda', phone: '+61 491 570 156', email: 'wanda@example.com', days: DAYS, signed_up_at: '2026-12-20T01:30:00Z',
    vip_wanted: true, entry: 'unpaid', waiting: null },
  { person_id: 'pp-2', name: 'Test Ben', phone: '+61 491 570 157', email: null, days: [DAYS[0]], signed_up_at: '2026-12-20T02:00:00Z',
    vip_wanted: false, entry: 'unpaid', waiting: 'paynow' },
  { person_id: 'pp-3', name: 'Test Chloe', phone: null, email: 'chloe@example.com', days: [DAYS[1], DAYS[2]], signed_up_at: '2026-12-20T03:15:00Z',
    vip_wanted: false, entry: 'pending', waiting: null },
  { person_id: 'pp-4', name: 'Test Dev', phone: '+61 491 570 158', email: 'dev@example.com', days: DAYS, signed_up_at: '2026-12-19T13:05:00Z',
    vip_wanted: false, entry: 'unpaid', waiting: 'hitpay' },
  { person_id: 'pp-5', name: 'Test Emi', phone: '+61 491 570 159', email: null, days: [DAYS[2]], signed_up_at: '2026-12-19T12:00:00Z',
    vip_wanted: false, entry: 'unpaid', waiting: 'bank' },
];

/** What the database says about the entry now: `st` is its state. */
function entryAnswer(st) {
  const news = { website: st.paid && st.website, can_set: st.can_set, set_problem: st.paid ? null : st.problem, vip_price: st.vip.toFixed(2),
    unpaid: st.paid && st.website ? st.unpaid : st.unpaidAlways ? st.unpaid : [] };
  if (!st.paid) return st.v561 ? { paid_entry: false } : { paid_entry: false, ...news };
  const base = {
    paid_entry: true, standard_option_id: 'op-std', upgrade_option_id: 'op-up', vip_option_id: 'op-vip', standard_price: st.price.toFixed(2),
    upgrade_price: (st.vip - st.price).toFixed(2), vip_price: st.vip.toFixed(2), standard_on_sale: true,
    upgrades: [], foc: [], web_free: st.web_free, web_again: [],
  };
  return st.v561 ? base : { ...base, ...news };
}

const person = (id, name, ticket, amount, extra = {}) => ({ person_id: id, position: 1, name, phone: null, email: null, match: 'exact', hold_reason: null,
  customer_id: `c-${id}`, customer_name: name, days: DAYS, invoice_id: null, invoice_no: null, invoice_status: null, ...(ticket ? { ticket, amount } : {}), ...extra });
const order = (id, o) => ({ id: `o-${id}`, order_id: id, provider: 'paynow', status: 'recorded', is_test: false, livemode: true, unit_amount: 94, quantity: 1,
  amount_total: 94, amount_paid: 94, payer_name: 'Test Payer', payer_email: 'payer@example.com', payer_phone: null, checkout_opened_at: null, expires_at: null,
  expired: false, paid_at: null, paid_on: TODAY, reference: 'PN 1', review_reason: null, refusal: null, waiting_for_match: false, test_note: null, test_would: null,
  refunded_total: 0, refund_noted_at: null, refund_covered: false, created_at: '2026-12-20T01:00:00Z', people: [], ...o });

function makeServer(role, opts = {}) {
  const st = {
    paid: true, price: 10, vip: 94, website: true, can_set: ['owner', 'manager', 'admin'].includes(role), problem: null, unpaid: unpaidPeople(), v561: false,
    noFunction: false, site: SITE, hasWebsite: true, web_free: [], holds: [], orders: null, ended: false, guests: [], ...opts,
  };
  const s = {
    st, calls: [],
    handlers: {
      events_list: () => {
        const days = st.ended ? PAST_DAYS : DAYS;
        return [{
          id: 'ev-1', name: 'Test January Class', description: null, daily_start: '10:00', daily_end: '19:00', early_bird_until: null,
          early_bird_percent: null, is_active: true, notes: null, created_at: `${TODAY}T01:00:00Z`, first_day: days[0], last_day: days[2],
          days: days.map(day => ({ day, capacity: null, registered: 0, attended: 0 })), stores: [{ id: 'st-1', name: 'North Store' }],
          options: [{ id: 'op-vip', name: '3 Days', days_count: 3, price: st.vip, is_active: true, sort_order: 1, early_bird_price: null, sold: true, on_any_invoice: true },
            ...(st.paid ? [{ id: 'op-std', name: 'Standard', days_count: 3, price: st.price, is_active: true, sort_order: 2, early_bird_price: null, sold: false, on_any_invoice: false },
              { id: 'op-up', name: 'VIP upgrade', days_count: 3, price: st.vip - st.price, is_active: true, sort_order: 3, early_bird_price: null, sold: false, on_any_invoice: false }] : [])],
          guests: 0, ticket_guests: 0, free_guests: 0, can_manage: role !== 'staff', can_run: true, web_channel_mode: null,
        }];
      },
      my_assigned_stores: () => [{ store_id: 'st-1', store_name: 'North Store', is_default: true }],
      event_guest_list: () => st.guests,
      event_entry: () => (st.noFunction ? MISSING() : entryAnswer(st)),
      event_entry_save: a => {
        st.paid = a.p_paid; if (a.p_paid) { st.price = a.p_price; st.website = a.p_website; } else st.website = false;
        return entryAnswer(st);
      },
      event_web_guest_extras: () => (st.hasWebsite ? {
        settings: { store_id: 'st-1', store_name: 'North Store', vip_option_id: 'op-vip', mode: 'live', code: 'TEST-CLASS', venue: null, site_url: st.site, gift_store_access: true },
        guests: [], holds: st.holds, gift_choices: [], can_close_holds: true, can_undo_gifts: true, vip_doubles: [],
      } : { settings: null, guests: [], holds: [], gift_choices: [], can_close_holds: false, can_undo_gifts: false }),
      event_web_vip_link: a => ({ ok: true, upgrade_token: `vip_${a.p_person_id}_abcdefghijklmnopqrstuvwxyz` }),
      event_vip_orders_list: () => (st.orders ? { settings: { mode: 'live', code: 'TEST-CLASS', store_name: 'North Store', hitpay_method_name: 'HitPay (online)',
        paynow_method_name: 'PayNow', bank_method_name: 'Bank Transfer' }, can_close: true, orders: st.orders } : { settings: null, orders: [], can_close: false }),
      web_orders_list: () => ({ channel: null, can_switch: false, orders: [] }),
      event_invoices: () => [],
      event_registration_attach: () => ({ ok: true, vip_orders: [{ order_id: 'VIP-TEST-0001', status: 'invoiced', review_reason: null }] }),
      event_save: ({ p_event }) => p_event.id,
    },
  };
  const answer = async (name, args) => {
    s.calls.push({ name, args: structuredClone(args) });
    await Promise.resolve();
    try { return { data: structuredClone((s.handlers[name] ?? MISSING)(args) ?? null), error: null }; } catch (e) {
      if (!e.refused) throw e;
      return { data: null, error: { message: e.message, code: e.code } };
    }
  };
  s.rpc = (name, args) => answer(name, args);
  const query = new Proxy({}, { get: (_, k) => (k === 'then'
    ? (res, rej) => Promise.resolve({ data: [], error: null }).then(res, rej) : () => query) });
  s.from = () => query;
  s.sent = name => s.calls.filter(c => c.name === name).map(c => c.args);
  return s;
}

let server;
async function open(role = 'owner', opts = {}) {
  server = globalThis.__server = makeServer(role, opts);
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Test Person', role, is_active: true } };
  globalThis.__exports = [];
  clipboard.length = 0;
  await d.mount(React.createElement(EventsPage));
  if (opts.ended) await d.click(d.button('Past'));
  await d.click(document.querySelector('.events-card'));
}
const text = el => el?.textContent.replace(/\s+/g, ' ').trim() ?? null;
const none = (el, message) => assert.equal(el?.outerHTML.slice(0, 160) ?? null, null, message);
const modal = () => document.querySelector('.modal');
const alertIn = scope => text(scope?.querySelector('[role="alert"]'));
const line = () => document.querySelector('[data-paid-entry]');
const tab = name => d.click([...document.querySelectorAll('[role="tab"]')].find(b => b.textContent.trim() === name));
const notice = () => text(document.querySelector('[role="status"]'))?.replace(/^✓/, '') ?? null;
const saves = () => server.sent('event_entry_save');
const changeEntry = () => d.click(d.button('Change entry'));
const radio = value => modal().querySelector(`input[type="radio"][value="${value}"]`);
const priceBox = () => document.getElementById('entry-price');
const website = () => modal().querySelector('input[data-entry-website]');
const rule = () => text(modal().querySelector('[data-entry-rule]'));
const save = () => d.click(d.button('Save', modal()));
const unpaidCard = () => document.querySelector('[data-unpaid-signups]');
const unpaidRow = id => document.querySelector(`[data-unpaid="${id}"]`);

// ── a database without 564 is as before ────────────────────────────────────
test('a database with 561 only: the heading is as it was, with no setting button and no list', async () => {
  for (const role of ['owner', 'manager', 'staff']) {
    await open(role, { v561: true });
    assert.equal(text(line()),
      'Standard S$10.00, once per person for any or all of the 3 days. VIP S$94.00, or S$84.00 more with a paid Standard ticket.'
      + 'Sold on an invoice: New Invoice, then Event ticket. To let someone in free, choose FOC on their Standard ticket there.', role);
    none(d.button('Change entry'), role);
    none(unpaidCard(), role);
    none(document.querySelector('[data-entry-website]'), role);
  }
  // Free entry in such a database: nothing at all, with a website or without.
  await open('owner', { v561: true, paid: false });
  none(line(), '561 only, free entry');
  none(d.button('Change entry'));
  assert.equal(model.normalizeEntrySetting({ paid_entry: true, standard_price: '10.00' }), null, 'no new keys: no setting');
  assert.equal(model.normalizeEntrySetting({ paid_entry: false }), null);
});

test('a database without 561 has no event_entry: no line, no warning', async () => {
  await open('owner', { noFunction: true });
  none(line());
  none(d.button('Change entry'));
  none(document.querySelector('[data-entry-error]'));
  assert.ok(text(document.querySelector('.events-head')).includes('Test January Class'));
});

// ── who sees and changes what ──────────────────────────────────────────────
for (const [role, mayChange] of [['owner', true], ['manager', true], ['staff', false]]) {
  test(`${role}: sees what entry costs and ${mayChange ? 'can' : 'cannot'} change it`, async () => {
    await open(role);
    assert.match(text(line()), /^Standard S\$10\.00, once per person for any or all of the 3 days\. VIP S\$94\.00, or S\$84\.00 more with a paid Standard ticket\./);
    assert.equal(!!d.button('Change entry'), mayChange);
    // Free entry on an event with a website: the line alone for staff.
    await open(role, { paid: false });
    assert.equal(text(line()), mayChange ? 'Entry without VIP: free. Change entry' : 'Entry without VIP: free.');
    assert.equal(!!d.button('Change entry'), mayChange);
  });
}

test('free entry on an event without website settings shows nothing; an event that has ended has no button', async () => {
  await open('owner', { paid: false, hasWebsite: false });
  none(line());
  await open('owner', { ended: true });
  assert.match(text(line()), /^Standard S\$10\.00/);
  none(d.button('Change entry'), 'an event that has ended');
  await open('owner', { ended: true, paid: false });
  assert.equal(text(line()), 'Entry without VIP: free.');
  none(d.button('Change entry'));
});

test('paid entry says whether the website takes the payment, only with a website', async () => {
  await open('staff', { website: true });
  assert.equal(text(document.querySelector('[data-entry-website]')), 'The website takes this payment when people sign up.');
  await open('staff', { website: false });
  assert.equal(text(document.querySelector('[data-entry-website]')), 'The website still signs people up free.');
  await open('staff', { website: true, hasWebsite: false });
  none(document.querySelector('[data-entry-website]'), 'an event without website settings');
});

// ── free -> paid ───────────────────────────────────────────────────────────
test('free to paid: the upgrade price is worked out as they type, and the exact arguments are sent', async () => {
  await open('owner', { paid: false, website: false });
  const eventsReads = server.sent('events_list').length;
  await changeEntry();
  assert.ok(text(modal()).includes('Entry without VIP: Test January Class'), 'the title');
  assert.equal(radio('free').checked, true);
  assert.match(text(modal()), /Free ?People sign up on the website without paying\./);
  none(priceBox(), 'no price while it is free');
  await d.click(radio('paid'));
  assert.equal(text(modal().querySelector('label[for="entry-price"]')), 'Entry price (S$)');
  assert.equal(rule(), 'Once per person, for any or all of the 3 days.', 'nothing to compute before a price');
  await d.setValue(priceBox(), '10');
  assert.equal(rule(), 'Once per person, for any or all of the 3 days. VIP is S$94.00, so someone who paid S$10.00 pays S$84.00 more to become VIP.');
  await d.setValue(priceBox(), '12.5');
  assert.equal(rule(), 'Once per person, for any or all of the 3 days. VIP is S$94.00, so someone who paid S$12.50 pays S$81.50 more to become VIP.');
  await d.setValue(priceBox(), '10.10');
  assert.match(rule(), /pays S\$83\.90 more/, 'worked in cents: 94.00 - 10.10');
  assert.match(text(modal()), /The website takes this payment when people sign up/);
  assert.match(text(modal()), /Tick this only when the website already shows the price\. After that, new people are on the guest list once they have paid\. People who signed up free stay as they are; nobody is charged by itself\./);
  assert.equal(website().checked, false, 'not ticked by itself');
  await d.toggle(website());
  await d.setValue(priceBox(), '10');
  await save();
  assert.deepEqual(saves(), [{ p_event_id: 'ev-1', p_paid: true, p_price: 10, p_website: true }]);
  assert.equal(typeof saves()[0].p_price, 'number');
  none(modal(), 'closed');
  assert.equal(notice(), 'Entry without VIP is S$10.00 now, and the website takes it at sign-up.Dismiss');
  assert.match(text(line()), /^Standard S\$10\.00.*Change entry/);
  assert.equal(text(document.querySelector('[data-entry-website]')), 'The website takes this payment when people sign up.');
  assert.ok(server.sent('events_list').length > eventsReads, 'the event is read again: its ticket options changed');
  none(d.button('Add guest'), 'staff give no free entry once entry is paid');
});

test('free to paid without the website taking it: the website still signs people up free', async () => {
  await open('manager', { paid: false });
  await changeEntry();
  await d.click(radio('paid'));
  await d.setValue(priceBox(), '25.00');
  await save();
  assert.deepEqual(saves(), [{ p_event_id: 'ev-1', p_paid: true, p_price: 25, p_website: false }]);
  assert.match(notice(), /^Entry without VIP is S\$25\.00 now, sold on invoices\. The website still signs people up free\./);
  assert.equal(text(document.querySelector('[data-entry-website]')), 'The website still signs people up free.');
});

test('wrong prices are told in words and nothing is sent', async () => {
  await open('owner', { paid: false });
  await changeEntry();
  await d.click(radio('paid'));
  const cases = [
    ['', 'Enter the entry price in dollars and cents.'],
    ['abc', 'Enter the price as a number, for example 10 or 10.50.'],
    ['-5', 'Enter the price as a number, for example 10 or 10.50.'],
    ['0', 'The entry price must be more than S$0.00.'],
    ['0.00', 'The entry price must be more than S$0.00.'],
    ['10.005', 'Use at most 2 decimals: dollars and cents.'],
    ['9.999', 'Use at most 2 decimals: dollars and cents.'],
    ['94', 'The entry price must be less than the VIP price (S$94.00).'],
    ['94.00', 'The entry price must be less than the VIP price (S$94.00).'],
    ['100', 'The entry price must be less than the VIP price (S$94.00).'],
  ];
  for (const [typed, words] of cases) {
    await d.setValue(priceBox(), typed);
    if (typed !== '') assert.equal(rule(), words, `typed "${typed}"`);
    await save();
    assert.equal(alertIn(modal()), `⚠${words}`, `saving "${typed}"`);
  }
  assert.deepEqual(saves(), []);
  assert.equal(model.entrySettingPriceProblem('93.99', 94), null);
  assert.equal(model.entrySettingPriceProblem('0.01', 94), null);
  assert.equal(model.entrySettingPriceProblem('10', null), null, 'no VIP price to compare with: the database says');
});

test('the database says why it cannot be paid yet: shown as a warning, and Save waits', async () => {
  const why = 'The VIP ticket needs a price and must cover every day of the event first.';
  await open('owner', { paid: false, problem: why });
  await changeEntry();
  none(modal().querySelector('[data-entry-problem]'), 'not while it stays free');
  assert.equal(d.button('Save', modal()).disabled, false);
  await d.click(radio('paid'));
  assert.equal(text(modal().querySelector('[data-entry-problem]')), `⚠${why}`);
  assert.equal(d.button('Save', modal()).disabled, true);
  await d.setValue(priceBox(), '10');
  await save();
  assert.deepEqual(saves(), []);
  await d.click(radio('free'));
  none(modal().querySelector('[data-entry-problem]'));
  assert.equal(d.button('Save', modal()).disabled, false);
  // An entry that is paid already is not held back by it.
  await open('owner', { paid: true, problem: why });
  await changeEntry();
  none(modal().querySelector('[data-entry-problem]'));
});

test('a refusal is shown in the window as the database says it, and the window stays open', async () => {
  await open('owner', { paid: true });
  await changeEntry();
  await d.setValue(priceBox(), '12');
  const sentence = '3 people already have a "Standard" or "VIP upgrade" ticket, so the entry price stays as it is, and the entry stays paid. Cancel or refund those first.';
  server.handlers.event_entry_save = () => { throw refusal(sentence); };
  await save();
  assert.equal(alertIn(modal()), `⚠${sentence}`);
  assert.equal(priceBox().value, '12', 'what they typed stays');
  assert.equal(notice(), null);
  assert.match(text(line()), /^Standard S\$10\.00/, 'the heading is as it was');
  // Their role changed meanwhile.
  server.handlers.event_entry_save = () => { throw refusal('Only an Owner, Admin or Manager can set up events', '42501'); };
  await save();
  assert.equal(alertIn(modal()), '⚠Only an Owner, Admin or Manager can set up events');
});

test('no answer to a save: saved is said only when a read shows it was', async () => {
  await open('owner', { paid: false });
  await changeEntry();
  await d.click(radio('paid'));
  await d.setValue(priceBox(), '10');
  const real = server.handlers.event_entry_save;
  // Not saved, and no answer.
  server.handlers.event_entry_save = NO_ANSWER;
  await save();
  assert.equal(alertIn(modal()), '⚠Not saved: there was no answer from the server. Check the connection and save again.');
  assert.equal(priceBox().value, '10');
  assert.equal(server.st.paid, false);
  // Saved, and the answer lost on its way back.
  server.handlers.event_entry_save = a => { real(a); return NO_ANSWER(); };
  await save();
  none(modal());
  assert.equal(notice(), 'Entry without VIP is S$10.00 now, sold on invoices. The website still signs people up free.Dismiss');
  assert.match(text(line()), /^Standard S\$10\.00/);
  // Saved with a different price meanwhile: that is not what was asked.
  await changeEntry();
  await d.setValue(priceBox(), '15');
  server.handlers.event_entry_save = a => { real({ ...a, p_price: 12 }); return NO_ANSWER(); };
  await save();
  assert.equal(alertIn(modal()), '⚠Not saved: there was no answer from the server. Check the connection and save again.');
});

test('nothing changed is said in a plain sentence, and nothing is sent', async () => {
  await open('owner', { paid: true, website: true });
  await changeEntry();
  assert.equal(priceBox().value, '10.00');
  assert.equal(website().checked, true);
  await save();
  assert.equal(alertIn(modal()), '⚠Nothing changed.');
  assert.deepEqual(saves(), []);
});

test('an untouched window follows a newer answer; what was typed is kept', async () => {
  await open('owner', { paid: true, price: 10 });
  server.st.price = 12;
  await changeEntry();
  assert.equal(priceBox().value, '12.00', 'the entry is read again on opening');
  server.st.price = 15;
  await d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
  assert.equal(priceBox().value, '15.00', 'untouched: follows');
  await d.setValue(priceBox(), '20');
  server.st.price = 18;
  await d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
  assert.equal(priceBox().value, '20', 'typed: kept');
});

// ── paid -> free ───────────────────────────────────────────────────────────
test('paid to free says what goes off sale, and sends the arguments for free', async () => {
  await open('owner', { paid: true, website: true });
  await changeEntry();
  assert.equal(radio('paid').checked, true);
  assert.equal(priceBox().value, '10.00');
  none(modal().querySelector('[data-entry-to-free]'));
  await d.click(radio('free'));
  assert.equal(text(modal().querySelector('[data-entry-to-free]')), 'The Standard and VIP upgrade tickets go off sale, and the website signs people up free.');
  none(priceBox());
  await save();
  assert.deepEqual(saves(), [{ p_event_id: 'ev-1', p_paid: false, p_price: null, p_website: false }]);
  none(modal());
  assert.equal(notice(), 'Entry without VIP is free now.Dismiss');
  assert.equal(text(line()), 'Entry without VIP: free. Change entry');
  assert.ok(d.button('Add guest'), 'free entry: staff add guests again');
});

test('paid to free is refused while tickets are sold: the sentence is shown and the entry stays paid', async () => {
  await open('owner', { paid: true });
  server.handlers.event_entry_save = () => { throw refusal('2 people already have a "Standard" or "VIP upgrade" ticket, so the entry price stays as it is, and the entry stays paid. Cancel or refund those first.'); };
  await changeEntry();
  await d.click(radio('free'));
  await save();
  assert.match(alertIn(modal()), /^⚠2 people already have a "Standard" or "VIP upgrade" ticket/);
  assert.match(text(line()), /^Standard S\$10\.00/);
});

// ── the entry texts, by function ───────────────────────────────────────────
test('the notices and the upgrade sentence', () => {
  const s = (o = {}) => model.normalizeEntrySetting({ paid_entry: true, website: true, can_set: true, set_problem: null, vip_price: '94.00', standard_price: '10.00', unpaid: [], ...o });
  assert.equal(model.entrySavedText(s()), 'Entry without VIP is S$10.00 now, and the website takes it at sign-up.');
  assert.equal(model.entrySavedText(s({ website: false })), 'Entry without VIP is S$10.00 now, sold on invoices. The website still signs people up free.');
  assert.equal(model.entrySavedText(s({ paid_entry: false })), 'Entry without VIP is free now.');
  assert.equal(model.entryUpgradeText('10', 3, 94), 'Once per person, for any or all of the 3 days. VIP is S$94.00, so someone who paid S$10.00 pays S$84.00 more to become VIP.');
  assert.equal(model.entryUpgradeText('0.1', 3, 94), 'Once per person, for any or all of the 3 days. VIP is S$94.00, so someone who paid S$0.10 pays S$93.90 more to become VIP.');
  assert.equal(model.entryUpgradeText('94', 3, 94), 'Once per person, for any or all of the 3 days.');
  assert.equal(model.entryPriceCents('19.99'), 1999);
  assert.equal(model.entryPriceCents('1.005'), null);
  assert.equal(s().standard_price, 10);
  assert.equal(s({ paid_entry: false, standard_price: '10.00' }).standard_price, null, 'free: no price');
});

// ── signed up online, not paid yet ─────────────────────────────────────────
test('the list of people who signed up online and have not paid, with what waits', async () => {
  await open('staff');
  const card = unpaidCard();
  assert.equal(text(card.querySelector('.events-holds-head strong')), 'Signed up online, not paid yet (5)');
  assert.equal(text(card.querySelector('.events-holds-head .events-sub')),
    'They are not on the guest list, and nobody is charged by itself. Send them their own payment link, or sell them the Standard ticket on an invoice.');
  assert.equal(text(unpaidRow('pp-1')), `Test Wanda Wants VIP+61 491 570 156 · wanda@example.com · ${model.fmtDayList(DAYS)} · Signed up Sun 20 Dec 2026, 09:30 Copy payment link`);
  assert.match(text(unpaidRow('pp-1')), /Wants VIP/);
  none(unpaidRow('pp-2').querySelector('[data-wants-vip]'));
  assert.equal(text(unpaidRow('pp-2').querySelector('[data-unpaid-waiting]')), 'PayNow transfer to confirm on Website orders');
  assert.equal(text(unpaidRow('pp-3').querySelector('[data-unpaid-waiting]')), 'Paying online now');
  assert.equal(text(unpaidRow('pp-4').querySelector('[data-unpaid-waiting]')), 'HitPay payment to check on Website orders');
  assert.equal(text(unpaidRow('pp-5').querySelector('[data-unpaid-waiting]')), 'Bank transfer to confirm on Website orders');
  none(unpaidRow('pp-1').querySelector('[data-unpaid-waiting]'));
  // The link only for those with nothing waiting.
  const withButton = [...card.querySelectorAll('[data-copy-payment-link]')].map(b => b.dataset.copyPaymentLink);
  assert.deepEqual(withButton, ['pp-1', 'pp-3']);
  assert.match(text(unpaidRow('pp-4')), /Signed up Sat 19 Dec 2026, 21:05/);
  assert.ok(d.button('Export Excel', card), 'an export');
  // They are not guests: nothing was changed by looking.
  const writes = server.calls.filter(c => !/^(events_list|my_assigned|event_(guest_list|entry|vip_places|web_|planning_|staff_))/.test(c.name)).map(c => c.name);
  assert.deepEqual(writes, []);
});

test('Copy payment link works as Copy VIP link does: one read per click, the exact link copied', async () => {
  await open('manager');
  assert.equal(server.sent('event_web_vip_link').length, 0, 'no link is read before a click');
  await d.click(d.button('Copy payment link', unpaidRow('pp-1')));
  assert.deepEqual(server.sent('event_web_vip_link'), [{ p_event_id: 'ev-1', p_person_id: 'pp-1' }]);
  assert.deepEqual(clipboard, [`${SITE}/vip/vip_pp-1_abcdefghijklmnopqrstuvwxyz`]);
  assert.equal(text(unpaidCard().querySelector('[role="status"]')), `✓Test Wanda's payment link is copied: ${SITE}/vip/vip_pp-1_abcdefghijklmnopqrstuvwxyz Dismiss`.replace(' Dismiss', 'Dismiss'));
  await d.click(d.button('Copy payment link', unpaidRow('pp-3')));
  assert.equal(server.sent('event_web_vip_link').length, 2, 'each click reads it again');
  assert.deepEqual(clipboard.slice(1), [`${SITE}/vip/vip_pp-3_abcdefghijklmnopqrstuvwxyz`]);
  // The answers the VIP button handles, said for a payment link.
  server.handlers.event_web_vip_link = () => ({ ok: false, reason: 'not_available' });
  await d.click(d.button('Copy payment link', unpaidRow('pp-1')));
  assert.equal(alertIn(unpaidCard()), '⚠Test Wanda has no payment link now (already paid, a payment waiting, or closed). Refresh the list.');
  server.handlers.event_web_vip_link = () => { throw refusal('You do not have access to this event', '42501'); };
  await d.click(d.button('Copy payment link', unpaidRow('pp-1')));
  assert.equal(alertIn(unpaidCard()), "⚠Could not get Test Wanda's payment link: You do not have access to this event");
  assert.equal(clipboard.length, 2, 'nothing more was copied');
});

test('the VIP link button on the guest list still says VIP link', async () => {
  const g = (id, name) => ({ guest_id: id, name, phone: null, customer_id: null, customer_name: null, source: 'free', status: 'registered', cancelled_reason: null,
    notes: null, registered_by: null, registered_by_name: null, ticket_option_id: null, ticket_option_name: null, invoice_id: null, invoice_no: null,
    invoice_status: null, invoice_total: null, invoice_paid: null, invoice_store_id: null, created_at: `${TODAY}T01:00:00Z`, days: [], email: null, order_id: null, payment_methods: null });
  await open('owner', { guests: [g('g-1', 'Test Guest')] });
  const extras = server.handlers.event_web_guest_extras;
  server.handlers.event_web_guest_extras = () => ({ ...extras(), guests: [{ guest_id: 'g-1', person_id: 'pp-9', website: true, is_test: false, registration_id: 'REG-TEST-1', position: 1, group_size: 1,
    parked: false, vip: 'none', vip_guest: false, vip_invoice_no: null, vip_waiting: null, hold: null, closed: false, match: 'exact', referral: null, upgrade_token: null, vip_link_ready: true, gift: null }] });
  await d.click(d.button('Refresh'));
  await d.click(d.button('Copy VIP link', document.querySelector('[data-guest="g-1"]')));
  assert.deepEqual(server.sent('event_web_vip_link'), [{ p_event_id: 'ev-1', p_person_id: 'pp-9' }]);
  assert.deepEqual(clipboard, [`${SITE}/vip/vip_pp-9_abcdefghijklmnopqrstuvwxyz`]);
  assert.ok(text(document.body).includes("Test Guest's VIP link is copied: "));
});

test('the card has other words when the website does not take the payment, and no link buttons', async () => {
  // Paid, the website still signs people up free (people who signed up before it was switched off are still unpaid).
  await open('staff', { website: false, unpaidAlways: true });
  assert.equal(text(unpaidCard().querySelector('.events-holds-head .events-sub')),
    'They are not on the guest list, and the website does not take the payment now. Sell them the Standard ticket on an invoice, or ask them to sign up again.');
  assert.equal(unpaidCard().querySelectorAll('[data-copy-payment-link]').length, 0);
  // Free entry now.
  await open('staff', { paid: false, unpaidAlways: true });
  assert.equal(text(unpaidCard().querySelector('.events-holds-head .events-sub')),
    'They are not on the guest list, and the website does not take the payment now. Ask them to sign up again, or add them as a guest.');
  assert.equal(unpaidCard().querySelectorAll('[data-copy-payment-link]').length, 0);
  // Nobody: no card.
  await open('staff', { unpaid: [] });
  none(unpaidCard());
});

test('a site without an address: the link buttons are off, with the reason', async () => {
  await open('owner', { site: null });
  const b = d.button('Copy payment link', unpaidRow('pp-1'));
  assert.equal(b.disabled, true);
  assert.equal(b.title, 'The event has no website address yet, so there is no link to copy.');
  assert.equal(text(unpaidCard().querySelector('[data-no-site-address]')), 'The event has no website address yet, so there is no link to copy.');
  await d.click(b);
  assert.equal(server.sent('event_web_vip_link').length, 0);
});

test('more than five people: the card starts closed, and Show them lists all of them', async () => {
  const more = [...unpaidPeople(), { person_id: 'pp-6', name: 'Test Finn', phone: '+61 491 570 006', email: null, days: [DAYS[0]],
    signed_up_at: '2026-12-18T05:00:00Z', vip_wanted: false, entry: 'unpaid', waiting: null }];
  await open('owner', { unpaid: more });
  assert.equal(text(unpaidCard().querySelector('.events-holds-head strong')), 'Signed up online, not paid yet (6)');
  assert.equal(document.querySelectorAll('[data-unpaid]').length, 0);
  await d.click(d.button('Show them', unpaidCard()));
  assert.equal(document.querySelectorAll('[data-unpaid]').length, 6, 'all of them, no cut-off');
  none(d.button('Show them', unpaidCard()));
  // Five or fewer: open from the start.
  await open('owner');
  assert.equal(document.querySelectorAll('[data-unpaid]').length, 5);
  none(d.button('Show them', unpaidCard()));
});

test('the list exports with its columns', async () => {
  await open('owner');
  await d.click(d.button('Export Excel', unpaidCard()));
  assert.equal(globalThis.__exports.length, 1);
  const x = globalThis.__exports[0];
  assert.match(x.file, /^unpaid-sign-ups-test-january-class-\d{4}-\d{2}-\d{2}\.xlsx$/);
  assert.equal(x.sheet, 'Not paid yet');
  assert.deepEqual(x.header, ['Name', 'Phone', 'Email', 'Days', 'Signed up', 'Wants VIP', 'Waiting']);
  assert.deepEqual(x.body[0], { Name: 'Test Wanda', Phone: '+61 491 570 156', Email: 'wanda@example.com', Days: model.fmtDayList(DAYS),
    'Signed up': 'Sun 20 Dec 2026, 09:30', 'Wants VIP': 'Y', Waiting: '' });
  assert.deepEqual(x.body[1], { Name: 'Test Ben', Phone: '+61 491 570 157', Email: '', Days: model.fmtDayList([DAYS[0]]),
    'Signed up': 'Sun 20 Dec 2026, 10:00', 'Wants VIP': 'N', Waiting: 'PayNow transfer to confirm on Website orders' });
  assert.equal(x.body[2].Waiting, 'Paying online now');
  assert.equal(UNPAID_COLUMNS.length, 7);
});

// ── the website's free sign-ups ────────────────────────────────────────────
const webFreeGuests = () => ['wf-1', 'wf-2'].map((id, i) => ({
  guest_id: id, name: `Test Web ${i + 1}`, phone: null, customer_id: null, customer_name: null, source: 'free', status: 'registered', cancelled_reason: null,
  notes: null, registered_by: null, registered_by_name: null, ticket_option_id: null, ticket_option_name: null, invoice_id: null, invoice_no: null,
  invoice_status: null, invoice_total: null, invoice_paid: null, invoice_store_id: null, created_at: `${TODAY}T01:00:00Z`,
  days: [{ day: DAYS[i], attended_at: null, check_in_code: null, checked_in_by_name: null }], email: null, order_id: null, payment_methods: null }));
const webFree = () => [{ guest_id: 'wf-1', signed_up_at: `${TODAY}T02:30:00Z`, ticket_guest_id: null }, { guest_id: 'wf-2', signed_up_at: `${TODAY}T03:00:00Z`, ticket_guest_id: null }];

test('the note on free website sign-ups changes when the website takes the entry fee', async () => {
  await open('staff', { website: false, guests: webFreeGuests(), web_free: webFree() });
  assert.equal(text(document.querySelector('[data-web-free-note] strong')), '2 free website sign-ups to look at.');
  assert.match(text(document.querySelector('[data-web-free-note]')),
    /The website still signs people up free; nobody is charged, changed or cancelled by itself\. If someone should pay, cancel their free entry here, then sell them the Standard ticket \(S\$10\.00\) on an invoice\./);
  await open('staff', { website: true, guests: webFreeGuests(), web_free: webFree() });
  assert.equal(text(document.querySelector('[data-web-free-note]')).replace(/Show them$/, '').trim(),
    '⚠2 free website sign-ups to look at. These people signed up free before the website took the entry fee. Nobody is charged, changed or cancelled by itself. If someone should pay, cancel their free entry here, then sell them the Standard ticket (S$10.00) on an invoice, or ask them to sign up again and pay on the website.');
  // A 561-only database: the note is as it was.
  await open('staff', { v561: true, guests: webFreeGuests(), web_free: webFree() });
  assert.match(text(document.querySelector('[data-web-free-note]')), /The website still signs people up free; nobody is charged/);
});

// ── To match ───────────────────────────────────────────────────────────────
const hold = (id, name, extra = {}) => ({
  person_id: id, guest_id: null, registration_id: `REG-TEST-${id}`, position: 1, group_size: 1, held_at: '2026-12-20T03:00:00Z', reason: 'phone_in_use',
  full_name: name, phone: '+61 491 570 313', email: `${id}@example.com`, days: [DAYS[0]], vip_waiting: true, vip_payment: true, vip_checkout: null,
  candidates: [{ customer_id: 'c-9', full_name: 'Test Customer', phone: '+61 491 570 313', email: null, created_at: '2026-01-01T00:00:00Z',
    phone_matches: true, email_matches: false, name_matches: false }], ...extra });
const holdBadge = id => text(document.querySelector(`[data-hold="${id}"] [data-hold-vip]`));

test('To match: a payment for the entry fee says so, and someone who pays first and is not on the list says that', async () => {
  await open('owner', { holds: [hold('h-std', 'Test Entry Payer', { payment_ticket: 'standard', on_list: false }),
    hold('h-vip', 'Test Vip Payer', { payment_ticket: 'vip', on_list: true }), hold('h-up', 'Test Upgrader', { payment_ticket: 'upgrade', on_list: true })] });
  assert.equal(holdBadge('h-std'), 'Entry payment waiting');
  assert.equal(document.querySelector('[data-hold="h-std"] [data-hold-vip]').title, 'A payment of theirs for the entry fee waits on Website orders until they are matched');
  assert.equal(holdBadge('h-vip'), 'VIP payment waiting');
  assert.equal(document.querySelector('[data-hold="h-vip"] [data-hold-vip]').title, 'A VIP payment of theirs waits on Website orders until they are matched');
  assert.equal(holdBadge('h-up'), 'VIP payment waiting');
  assert.equal(text(document.querySelector('[data-hold="h-std"] [data-hold-off-list]')),
    'Not on the guest list yet. Match them first: an online payment then completes by itself, and a Manager confirms a transfer on Website orders.');
  none(document.querySelector('[data-hold="h-vip"] [data-hold-off-list]'));
  const head = text(document.querySelector('[data-holds] .events-holds-head .events-sub'));
  assert.ok(!head.includes('They are on the guest list already'), 'not true for the one who paid the entry fee');
  assert.match(head, /Link each to the right customer, or make a new one\. A payment of theirs waits until then, and someone paying the entry fee on the website is not on the guest list before it is complete\./);
});

test('To match: someone taken off the list who signed up again has paid nothing, and the page never says they did', async () => {
  await open('owner', { holds: [hold('h-again', 'Test Returner', { guest_id: 'g-again', reason: 'signed_up_again', vip_waiting: false, vip_payment: false, candidates: [],
    payment_ticket: null, on_list: false, signed_up_again: { held_at: '2026-12-20T03:00:00Z', days: [DAYS[0]], removed_reason: 'Cannot come', removed_at: '2026-12-19T03:00:00Z' } })] });
  none(document.querySelector('[data-hold-off-list]'));
  none(document.querySelector('[data-hold="h-again"] [data-hold-vip]'));
  assert.ok(document.querySelector('[data-hold="h-again"] [data-put-back]'), 'and is put back on the list as before');
  assert.match(text(document.querySelector('[data-holds] .events-holds-head .events-sub')),
    /They are on the guest list already; link each to the right customer, or make a new one\. A VIP payment of theirs waits until then\. Someone taken off the list who signed up again waits here too/);
});

test('To match: VIP payments only read as before', async () => {
  await open('owner', { holds: [hold('h-vip', 'Test Vip Payer'), hold('h-old', 'Test Older', { payment_ticket: undefined, on_list: undefined })] });
  assert.equal(holdBadge('h-vip'), 'VIP payment waiting');
  assert.equal(holdBadge('h-old'), 'VIP payment waiting');
  assert.match(text(document.querySelector('[data-holds] .events-holds-head .events-sub')),
    /They are on the guest list already; link each to the right customer, or make a new one\. A VIP payment of theirs waits until then\./);
  none(document.querySelector('[data-hold-off-list]'));
  assert.deepEqual(model.holdVipBadge({ vip_waiting: true, vip_payment: true, vip_checkout: null, vip_checkout_known: true }), { kind: 'payment', text: 'VIP payment waiting' });
  assert.deepEqual(model.holdVipBadge({ vip_waiting: true, vip_payment: true, vip_checkout: null, vip_checkout_known: true, payment_ticket: 'standard' }), { kind: 'payment', text: 'Entry payment waiting' });
});

test('To match: after linking, their payment is told as theirs, and a VIP payment as a VIP payment', async () => {
  for (const [ticket, words] of [['standard', 'Their payment VIP-TEST-0001 is now invoiced.'], ['vip', 'Their VIP payment VIP-TEST-0001 is now invoiced.']]) {
    await open('owner', { holds: [hold('h-1', 'Test Payer', { payment_ticket: ticket, on_list: ticket !== 'standard' })] });
    await d.click(document.querySelector('[data-attach="c-9"]'));
    await d.setValue(modal().querySelector('textarea'), 'Asked at the door');
    await d.click(modal().querySelector('[data-confirm]'));
    assert.match(text(document.querySelector('[data-holds] .alert-info')), new RegExp(`^✓Test Payer is now linked to Test Customer\\. ${words.replace(/\./g, '\\.')}`), ticket);
  }
});

// ── Website orders ─────────────────────────────────────────────────────────
const orderRow = id => document.querySelector(`[data-vip-order="${id}"]`);
const vipOnly = () => order('VIP-TEST-ONLY', { quantity: 2, amount_total: 188, amount_paid: 188, people: [person('a', 'Test Ann', null), person('b', 'Test Bob', null)] });
const standardOnly = () => order('VIP-TEST-STD', { quantity: 1, amount_total: 10, amount_paid: 10,
  people: [person('s', 'Test Sam', 'standard', 10)] });
const upgradeOnly = () => order('VIP-TEST-UP', { quantity: 1, amount_total: 84, amount_paid: 84, people: [person('u', 'Test Uma', 'upgrade', 84)] });
const mixed = () => order('VIP-TEST-MIX', { quantity: 2, amount_total: 104, amount_paid: 100,
  people: [person('v', 'Test Vic', 'vip', 94), person('w', 'Test Wen', 'standard', 10)] });
const header = () => text(document.querySelector('[data-vip-orders] .events-web-mode strong'));

test('Website orders: VIP orders only, and a website that takes no fee, read as before', async () => {
  await open('owner', { website: false, orders: [vipOnly()] });
  await tab('Website orders');
  assert.equal(header(), 'VIP orders');
  assert.match(text(orderRow('VIP-TEST-ONLY')), /Test Ann.*Test Bob/);
  assert.ok(text(orderRow('VIP-TEST-ONLY')).includes('2 × S$94.00'));
  assert.ok(!/Standard|VIP S\$94/.test(text(orderRow('VIP-TEST-ONLY'))), 'no ticket beside each person');
  await d.click(d.button('Create invoices', orderRow('VIP-TEST-ONLY')));
  const m = text(modal());
  assert.ok(m.includes('One invoice per person (2), each S$94.00 paid by PayNow, with the VIP vouchers on each person\'s own account.'), m);
  await d.click(d.button('Cancel', modal()));
  await d.click(d.button('Export Excel', document.querySelector('[data-vip-orders]')));
  assert.match(globalThis.__exports[0].file, /^vip-orders-test-january-class-/);
  assert.equal(globalThis.__exports[0].sheet, 'VIP orders');
  // Nothing at all: the empty text.
  await open('owner', { website: false, orders: [] });
  await tab('Website orders');
  assert.equal(text(document.querySelector('[data-vip-orders] .empty-state')), 'No VIP orders yet');
});

test('Website orders: the section is Website payments when the website takes the fee, or an order holds another ticket', async () => {
  await open('owner', { website: true, orders: [] });
  await tab('Website orders');
  assert.equal(header(), 'Website payments');
  assert.equal(text(document.querySelector('[data-vip-orders] .empty-state')), 'No website payments yet');
  await open('owner', { website: false, orders: [standardOnly()] });
  await tab('Website orders');
  assert.equal(header(), 'Website payments', 'by an order with another ticket, whatever the setting says now');
  await d.click(d.button('Export Excel', document.querySelector('[data-vip-orders]')));
  assert.match(globalThis.__exports[0].file, /^website-payments-test-january-class-/);
  assert.equal(globalThis.__exports[0].sheet, 'Website payments');
  assert.deepEqual(globalThis.__exports[0].body[0].Tickets, 'Standard S$10.00');
});

test('Website orders: each person shows their ticket and amount, and no quantity times a unit', async () => {
  await open('owner', { website: true, orders: [standardOnly(), upgradeOnly(), mixed(), vipOnly()] });
  await tab('Website orders');
  assert.match(text(orderRow('VIP-TEST-STD')), /Test Sam.*Standard S\$10\.00/);
  assert.match(text(orderRow('VIP-TEST-UP')), /Test Uma.*VIP upgrade S\$84\.00/);
  const mix = text(orderRow('VIP-TEST-MIX'));
  assert.match(mix, /Test Vic.*VIP S\$94\.00.*Test Wen.*Standard S\$10\.00/);
  assert.ok(mix.includes('S$104.00') && !mix.includes('× S$94.00'), 'the total is right, and no 2 × S$94.00');
  assert.ok(mix.includes('paid S$100.00'));
  // A VIP-only order in the same list is as before (its people have no ticket field: VIP at the order's amount).
  assert.ok(text(orderRow('VIP-TEST-ONLY')).includes('2 × S$94.00'));
  assert.ok(!/Standard|VIP S\$/.test(text(orderRow('VIP-TEST-ONLY')).replace('VIP-TEST-ONLY', '')));
});

test('Website orders: Create invoices names the real tickets and amounts', async () => {
  await open('owner', { website: true, orders: [mixed(), standardOnly(), upgradeOnly()] });
  await tab('Website orders');
  await d.click(d.button('Create invoices', orderRow('VIP-TEST-MIX')));
  const m = modal();
  assert.ok(text(m.querySelector('[data-amount-differs]')).startsWith('Expected S$104.00 (1 × VIP, 1 × Standard) · the buyer typed S$100.00, by PayNow'), text(m));
  assert.ok(text(m).includes('send the person\'s own link again for the people actually paid for'));
  assert.ok(!text(m).includes('send the VIP link again') && !text(m).includes('2 × S$94.00'));
  assert.equal(text(m.querySelector('[data-invoice-plan]')),
    'One invoice per person (2), paid by PayNow: Test Vic VIP S$94.00, Test Wen Standard S$10.00. The VIP vouchers go on each VIP person\'s own account.');
  await d.click(d.button('Cancel', m));
  // The entry fee alone: no VIP vouchers.
  await d.click(d.button('Create invoices', orderRow('VIP-TEST-STD')));
  assert.equal(text(modal().querySelector('[data-invoice-plan]')), 'One invoice per person (1), paid by PayNow: Test Sam Standard S$10.00.');
  assert.ok(!text(modal()).includes('voucher'));
  await d.click(d.button('Cancel', modal()));
  // An upgrade is VIP.
  await d.click(d.button('Create invoices', orderRow('VIP-TEST-UP')));
  assert.equal(text(modal().querySelector('[data-invoice-plan]')), 'One invoice per person (1), paid by PayNow: Test Uma VIP upgrade S$84.00. The VIP vouchers go on each VIP person\'s own account.');
});

test('Website orders: the export has a Tickets column', async () => {
  const cols = VIP_ORDER_COLUMNS.map(c => c.header);
  assert.equal(cols[cols.indexOf('People') + 1], 'Tickets');
  const tickets = VIP_ORDER_COLUMNS.find(c => c.header === 'Tickets').value;
  const norm = o => model.normalizeVipOrderList({ orders: [o] }).orders[0];
  assert.equal(tickets(norm(mixed())), 'VIP S$94.00, Standard S$10.00');
  assert.equal(tickets(norm(upgradeOnly())), 'VIP upgrade S$84.00');
  assert.equal(tickets(norm(vipOnly())), 'VIP S$94.00, VIP S$94.00', 'before 564: a VIP at the order\'s amount');
});

test('"Already VIP" is not raised for someone who pays the entry fee only', async () => {
  const doubles = [{ customer_id: 'c-v', customer_name: 'Test Vic', vips: [{ state: 'paid', invoice_no: 'INV-TEST-0100' }] }];
  const norm = o => model.normalizeVipOrderList({ orders: [o] }).orders[0];
  const std = norm(order('VIP-TEST-A', { people: [person('v', 'Test Vic', 'standard', 10, { customer_id: 'c-v' })] }));
  const vip = norm(order('VIP-TEST-B', { people: [person('v', 'Test Vic', 'vip', 94, { customer_id: 'c-v' })] }));
  const old = norm(order('VIP-TEST-C', { people: [person('v', 'Test Vic', null, null, { customer_id: 'c-v' })] }));
  assert.deepEqual(model.vipOrderAlreadyVip(std, doubles), []);
  assert.equal(model.vipOrderAlreadyVip(vip, doubles).length, 1);
  assert.equal(model.vipOrderAlreadyVip(old, doubles).length, 1, 'before 564 as before');
  assert.equal(model.alreadyVipConfirmText(vip, model.vipOrderAlreadyVip(vip, doubles)).includes('a second VIP payment of S$94.00'), true);
  // On the page, the warning shows for the VIP and not for the Standard ticket.
  await open('owner', { website: true, orders: [order('VIP-TEST-A', { people: std.people.map(p => ({ ...p, person_id: 'p-a' })) }), order('VIP-TEST-B', { people: vip.people.map(p => ({ ...p, person_id: 'p-b' })) })] });
  const base = server.handlers.event_web_guest_extras;
  server.handlers.event_web_guest_extras = () => ({ ...base(), vip_doubles: doubles });
  await tab('Website orders');
  await d.click([...document.querySelectorAll('[data-vip-orders] button')].find(b => b.textContent.trim() === 'Refresh'));
  none(document.querySelector('[data-already-vip="VIP-TEST-A"]'));
  assert.ok(document.querySelector('[data-already-vip="VIP-TEST-B"]'));
});

test('a payment waiting on a database before 564: people have no ticket field, and read as VIP at the order amount', () => {
  const o = model.normalizeVipOrderList({ orders: [order('VIP-TEST-OLD', { unit_amount: 72, quantity: 1, amount_total: 72, people: [person('o', 'Test Ola', null)] })] }).orders[0];
  assert.equal(o.people[0].ticket, 'vip');
  assert.equal(o.people[0].amount, 72);
  assert.equal(model.vipOrderHasEntry(o), false);
  assert.equal(model.vipOrderGetsVip(o), true);
  assert.equal(model.vipPersonTicketText(o.people[0]), 'VIP S$72.00');
  assert.equal(model.vipOrderTicketCounts(model.normalizeVipOrderList({ orders: [mixed()] }).orders[0]), '1 × VIP, 1 × Standard');
});
