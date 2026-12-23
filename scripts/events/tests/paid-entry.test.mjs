// An event with paid entry (561), as staff see it on Events: the real page,
// rendered in jsdom against a fake server that answers as event_entry,
// event_save_guest and event_save do. It talks to nothing;
// scripts/events/tests/standard-ticket-561.sql is what tests the database, and
// paid-entry-invoice.test.mjs the invoice form.
//
// It checks what the page promises:
//   * what entry costs and where it is sold; no Add guest, as staff give no
//     free entry;
//   * the website's free sign-ups are counted, marked and listed for staff to
//     look at, and nothing on the page charges, cancels or changes them;
//   * someone upgraded to VIP is one VIP, not also a cancelled guest, and an
//     upgrade whose Standard ticket is unpaid says so;
//   * a Standard guest's days are changed on the list and at the door, with
//     nothing to pay; a VIP's are not;
//   * the three prices stay together in the event's settings;
//   * an event without paid entry, and a database without 561, are as before.
//
// Every name and phone here is invented.
// Run: node --test scripts/events/tests/paid-entry.test.mjs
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
      export { guestExportColumns } from './src/components/events/GuestsTab';
      export { entryPriceProblem } from './src/components/events/EventEditor';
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
    b.onLoad({ filter: /^xlsx$/, namespace: 'stub' }, () => ({ loader: 'js', contents: 'export const utils = {}; export const writeFile = () => {};' }));
  } }],
});
const mod = await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));
const { React, EventsPage, model } = mod;
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

// ── the fake server ────────────────────────────────────────────────────────
const TODAY = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const addDays = (day, n) => { const [y, m, dd] = day.split('-').map(Number); return new Date(Date.UTC(y, m - 1, dd + n)).toISOString().slice(0, 10); };
const DAYS = [TODAY, addDays(TODAY, 1), addDays(TODAY, 2)];
const refusal = (message, code = 'P0001') => Object.assign(new Error(message), { refused: true, code });
const MISSING = () => { throw refusal('Could not find the function in the schema cache', 'PGRST202'); };
const NO_ANSWER = () => { throw refusal('TypeError: Failed to fetch', ''); };

const OPTIONS = [
  { id: 'op-vip', name: '3 Days', days_count: 3, price: 94, is_active: true, sort_order: 1, early_bird_price: null, sold: true, on_any_invoice: true },
  { id: 'op-std', name: 'Standard', days_count: 3, price: 10, is_active: true, sort_order: 2, early_bird_price: null, sold: true, on_any_invoice: true },
  { id: 'op-up', name: 'VIP upgrade', days_count: 3, price: 84, is_active: true, sort_order: 3, early_bird_price: null, sold: false, on_any_invoice: false },
];
const guest = (id, name, changes = {}) => {
  const ticket = changes.ticket ?? null;
  const { ticket: _t, days = DAYS, invoice = 'paid', ...rest } = changes;
  return {
    guest_id: id, name, phone: null, customer_id: null, customer_name: null, source: ticket ? 'ticket' : 'free', status: 'registered',
    cancelled_reason: null, notes: null, registered_by: null, registered_by_name: null, ticket_option_id: ticket,
    ticket_option_name: OPTIONS.find(o => o.id === ticket)?.name ?? null, invoice_id: ticket ? `inv-${id}` : null, invoice_no: ticket ? `INV-TEST-${id}` : null,
    invoice_status: ticket ? invoice : null, invoice_total: ticket ? 10 : null, invoice_paid: ticket ? 10 : null, invoice_store_id: 'st-1',
    created_at: `${TODAY}T01:00:00Z`, email: null, order_id: null, payment_methods: null,
    days: days.map(day => ({ day, attended_at: null, check_in_code: null, checked_in_by_name: null })), ...rest,
  };
};
const people = () => [
  guest('std', 'Test Standard', { ticket: 'op-std', days: [DAYS[1]], phone: '+61 491 570 156', customer_id: 'c-9', notes: 'Veg' }),
  guest('owing', 'Test Owing', { ticket: 'op-std', invoice: 'unpaid' }),
  guest('away', 'Test Upgraded', { ticket: 'op-std', status: 'cancelled', cancelled_reason: 'Upgraded to VIP · INV-TEST-up' }),
  guest('up', 'Test Upgraded', { ticket: 'op-vip' }),
  guest('vip', 'Test Vip', { ticket: 'op-vip' }),
  guest('gone', 'Test Gone', { ticket: 'op-vip', status: 'cancelled', cancelled_reason: 'Invoice cancelled' }),
  guest('web1', 'Test Web One', { days: [DAYS[0]] }),
  guest('web2', 'Test Standard', { days: [DAYS[2]] }),
];
const ENTRY = () => ({
  paid_entry: true, standard_option_id: 'op-std', upgrade_option_id: 'op-up', vip_option_id: 'op-vip', standard_price: '10.00', upgrade_price: '84.00', vip_price: '94.00',
  standard_on_sale: true,
  upgrades: [{ guest_id: 'up', standard_guest_id: 'away', standard_invoice_no: 'INV-TEST-away', standard_paid: true }],
  web_free: [{ guest_id: 'web1', signed_up_at: `${TODAY}T02:30:00Z`, ticket_guest_id: null }, { guest_id: 'web2', signed_up_at: `${TODAY}T03:00:00Z`, ticket_guest_id: 'std' }],
  web_again: [{ guest_id: 'vip', at: `${TODAY}T04:00:00Z`, days: [DAYS[0], DAYS[1]] }],
});

function makeServer(role, { entry = ENTRY(), guests = people(), options = OPTIONS } = {}) {
  const s = {
    calls: [], guests, entry, options,
    handlers: {
      events_list: () => [{
        id: 'ev-1', name: 'Test January Class', description: null, daily_start: '10:00', daily_end: '19:00', early_bird_until: null,
        early_bird_percent: null, is_active: true, notes: null, created_at: `${TODAY}T01:00:00Z`, first_day: DAYS[0], last_day: DAYS[2],
        days: DAYS.map(day => ({ day, capacity: null, registered: 0, attended: 0 })), stores: [{ id: 'st-1', name: 'North Store' }],
        options: s.options, guests: 0, ticket_guests: 0, free_guests: 0, can_manage: role !== 'staff', can_run: true, web_channel_mode: null,
      }],
      my_assigned_stores: () => [{ store_id: 'st-1', store_name: 'North Store', is_default: true }],
      event_guest_list: () => s.guests,
      event_entry: () => s.entry,
      event_vip_places: () => ({ limit: 10, people: 10, on_list: 10, payments: 0, checkouts: 0, left: 0, received: 0, transfers: 0, counter_left: 0, transfer_hours: 24, can_edit: ['owner', 'manager'].includes(role) }),
      event_save_guest: ({ p_guest: p }) => {
        const g = s.guests.find(x => x.guest_id === p.id);
        if (p.days) g.days = p.days.map(day => g.days.find(x => x.day === day) ?? { day, attended_at: null, check_in_code: null, checked_in_by_name: null });
        return { guest_id: p.id, over_capacity: [] };
      },
      event_check_in: a => ({ guest_id: a.p_guest_id, day: a.p_day, attended_at: `${TODAY}T02:00:00Z`, check_in_code: a.p_code,
        checked_in_by: 'u-1', checked_in_by_name: 'Test Person', already_in: false, changed: true }),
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
async function open(role = 'staff', options = {}) {
  server = globalThis.__server = makeServer(role, options);
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Test Person', role, is_active: true } };
  options.setup?.(server);
  await d.mount(React.createElement(EventsPage));
  await d.click(document.querySelector('.events-card'));
}
const text = el => el?.textContent.replace(/\s+/g, ' ').trim() ?? null;
const none = (el, message) => assert.equal(el?.outerHTML.slice(0, 160) ?? null, null, message);
const modal = () => document.querySelector('.modal');
const tab = name => d.click([...document.querySelectorAll('[role="tab"]')].find(b => b.textContent.trim() === name));
const names = () => [...document.querySelectorAll('table tbody tr')].map(r => r.querySelector('td')).filter(Boolean).map(text);
/** The guest list's row of a guest, by the invoice or the words it shows. */
const row = (...words) => [...document.querySelectorAll('table tbody tr')].find(r => words.every(w => r.textContent.includes(w)));
const buttons = scope => [...scope.querySelectorAll('button')].map(b => b.textContent.trim() || b.getAttribute('aria-label') || b.title);
const doorSearch = () => document.querySelector('input[placeholder="Find a name or phone…"]');
const status = () => [...document.querySelectorAll('select')].find(s => [...s.options].some(o => o.value === 'cancelled'));

// ── what entry costs ───────────────────────────────────────────────────────
test('the heading says what entry costs and where it is sold, and there is no Add guest', async () => {
  for (const role of ['owner', 'manager', 'staff']) {
    await open(role);
    assert.equal(text(document.querySelector('[data-paid-entry]')),
      'Standard S$10.00, once per person for any or all of the 3 days. VIP S$94.00, or S$84.00 more with a paid Standard ticket.'
      + 'Sold on an invoice: New Invoice, then Event ticket. To let someone in free, choose FOC on their Standard ticket there.');
    none(d.button('Add guest'), role);
  }
  const chips = [...document.querySelectorAll('.events-head .events-chip')].map(text);
  assert.ok(chips.includes('3 Days (VIP) S$94.00') && chips.includes('Standard S$10.00') && chips.includes('VIP upgrade S$84.00'), chips.join(' | '));
  assert.match(text(document.querySelector('[data-vip-places]')), /Standard tickets can still be sold\./, 'full of VIPs is not full');

  await open('staff', { entry: { ...ENTRY(), standard_on_sale: false } });
  assert.match(text(document.querySelector('[data-paid-entry]')), /with a paid Standard ticket\.The Standard ticket is off sale now\.$/);
});

test('the VIP limit\'s window says that Standard guests take no place', async () => {
  await open('owner');
  await d.click(d.button('Change VIP limit'));
  assert.match(text(modal()), /Everyone with a VIP ticket counts, paid or not.*Standard and free guests do not\./);
});

// ── the website's free sign-ups ────────────────────────────────────────────
test('the website\'s free sign-ups are counted and marked for staff to look at, and nothing is done to them', async () => {
  await open('staff');
  const note = document.querySelector('[data-web-free-note]');
  assert.match(text(note), /2 free website sign-ups to look at\. The website still signs people up free; nobody is charged, changed or cancelled by itself\. If someone should pay, cancel their free entry here, then sell them the Standard ticket \(S\$10\.00\) on an invoice\./);
  assert.match(text(row('Test Web One').querySelector('[data-web-free]')), /^Website, for reviewSigned up .*, 10:30$/, 'when, on the Singapore clock');
  assert.match(text(row('Test Standard', 'Website, for review').querySelector('[data-web-free]')), /Also has a ticket: Standard · INV-TEST-std\. Cancel one of the two\.$/);
  await d.click(d.button('Show them', note));
  assert.equal(document.querySelectorAll('[data-web-free]').length, 2);
  assert.equal([...document.querySelectorAll('table tbody tr')].length, 2, 'only those are listed');
  none(d.button('Show them'));
  assert.match(text(row('Test Web One')), /Cancel/, 'staff can take a free one off the list, as before');
  const writes = server.calls.filter(c => !/^(events_list|my_assigned|event_(guest_list|entry|vip_places|web_|planning_|staff_))/.test(c.name)).map(c => c.name);
  assert.deepEqual(writes, [], 'looking changes nothing');
});

test('without any, there is no note; and someone who holds a ticket and signed up there too says so', async () => {
  await open('staff', { entry: { ...ENTRY(), web_free: [] } });
  none(document.querySelector('[data-web-free-note]'));
  assert.match(text(row('INV-TEST-vip').querySelector('[data-web-again]')), /^Signed up on the website too, for .* & .*\. Nothing was changed\.$/);
});

// ── upgrades ───────────────────────────────────────────────────────────────
test('someone upgraded is one VIP, and their Standard record is not a cancelled guest', async () => {
  await open('owner');
  assert.equal(text(row('INV-TEST-up').querySelector('[data-upgraded-from]')), 'Upgraded from Standard (INV-TEST-away)');
  assert.match(d.text().replace(/\s+/g, ' '), /6 registered \(4 ticket, 2 free\) · 1 cancelled · 1 upgraded to VIP/);
  await d.setValue(status(), 'all');
  const away = row('Upgraded to VIP · INV-TEST-up');
  assert.ok(away);
  assert.equal(text(away.querySelector('[data-upgraded-away]')), 'Upgraded to VIP · INV-TEST-up');
  assert.deepEqual(buttons(away), [], 'nothing to do on that record');
  assert.match(text(row('INV-TEST-gone')), /Cancelled ?Invoice cancelled/);

  const entry = ENTRY(); entry.upgrades[0].standard_paid = false;
  await open('owner', { entry });
  const warn = row('INV-TEST-up').querySelector('[data-upgraded-from]');
  assert.equal(text(warn), 'Their Standard ticket is not paid (INV-TEST-away)');
  assert.ok(warn.classList.contains('events-text-danger'));
});

// ── let in free: FOC on the Standard ticket ────────────────────────────────
test('someone let in free is FOC wherever their ticket is shown, whatever else is on the invoice', async () => {
  const withFree = () => ({ entry: { ...ENTRY(), foc: ['free1', 'free2'] }, guests: [...people(),
    guest('free1', 'Test Free One', { ticket: 'op-std', invoice: 'unpaid', days: [DAYS[0]] }), guest('free2', 'Test Free Two', { ticket: 'op-std', invoice: 'paid', days: [DAYS[1]] })] });
  await open('staff', withFree());
  for (const id of ['free1', 'free2']) {
    assert.match(text(row(`INV-TEST-${id}`)), new RegExp(`Standard · INV-TEST-${id} · FOC`), 'on the guest list, before their invoice is confirmed and beside someone who paid');
    assert.ok(row(`INV-TEST-${id}`).querySelector('.events-pay-ok'), 'and not in red');
  }
  assert.match(text(row('INV-TEST-owing')), /Standard · INV-TEST-owing · Unpaid/, 'someone who owes S$10 still does');
  await d.click(d.button('Edit', row('INV-TEST-free1')) ?? [...row('INV-TEST-free1').querySelectorAll('button')][0]);
  assert.match(text(modal().querySelector('[data-standard-days]')), /^Their Standard ticket \(INV-TEST-free1, FOC\) covers any or all of the days\./, 'nor in their window');
  await tab('Check-in');
  assert.match(text(document.querySelector('.events-checkin-row[data-guest="free1"]') ?? [...document.querySelectorAll('.events-checkin-row')].find(r => r.textContent.includes('Test Free One'))), /Standard · INV-TEST-free1 · FOC/, 'nor at the door');
  await d.setValue(doorSearch(), 'free two');
  assert.match(text(document.querySelector('[data-other-days]')), /Test Free Two.*INV-TEST-free2 · FOC/, 'nor when a day is added there');
});

test('someone let in free who is VIP by now paid the full price, and nothing is owed on the free ticket', async () => {
  const entry = ENTRY(); Object.assign(entry.upgrades[0], { standard_paid: false, standard_foc: true });
  await open('owner', { entry });
  const line = row('INV-TEST-up').querySelector('[data-upgraded-from]');
  assert.equal(text(line), 'Full VIP price. Came in free (FOC) before (INV-TEST-away)');
  assert.equal(line.classList.contains('events-text-danger'), false);
  assert.match(d.text().replace(/\s+/g, ' '), /1 upgraded to VIP/, 'their free record is not a cancelled guest');
  const cell = model.normalizeEventEntry(entry).upgrades.up;
  assert.deepEqual(cell, { standard_guest_id: 'away', standard_invoice_no: 'INV-TEST-away', standard_paid: false, standard_foc: true });
  assert.deepEqual(model.normalizeEventEntry(ENTRY()).foc, {}, 'a database that says nothing of free guests: none');
});

// ── days, with nothing more to pay ─────────────────────────────────────────
test('on the Sales tab, someone upgraded is on two invoices and one person in the total', async () => {
  const sale = (id, people, total, changes = {}) => ({ invoice_id: `inv-${id}`, invoice_no: `INV-TEST-${id}`, business_date: TODAY, store_id: 'st-1', store_name: 'North Store',
    customer_id: null, customer_name: null, status: 'paid', total_amount: total, paid_amount: total, source: 'ticket', ticket_people: people, ticket_total: total, ...changes });
  const sales = [sale('std', 1, 10), sale('away', 1, 10), sale('up', 1, 84), sale('vip', 1, 94), sale('gone', 1, 94, { status: 'cancelled' })];
  const total = () => text(document.querySelector('[data-sales-people]'));
  await open('staff', { setup: s => { s.handlers.event_invoices = () => sales; } });
  await tab('Sales');
  assert.equal(total(), '3', 'a Standard guest, a VIP, and the one upgraded');
  assert.match(text(document.querySelector('.events-total-row')), /S\$198\.00/, 'and all the money');
  assert.match(document.body.textContent, /Anyone upgraded to VIP is on two invoices, and is counted once in the total \(1 here\)\./);

  await open('staff', { setup: s => { s.handlers.event_invoices = () => sales.filter(x => x.invoice_id !== 'inv-away'); } });
  await tab('Sales');
  assert.equal(total(), '3', 'their Standard invoice at a store this person cannot see: still one');

  await open('staff', { entry: { paid_entry: false }, setup: s => { s.handlers.event_invoices = () => sales; } });
  await tab('Sales');
  assert.equal(total(), '4', 'an event without paid entry adds up as before');
  assert.doesNotMatch(document.body.textContent, /counted once in the total/);
});

test('a Standard guest\'s days are changed on the list; a VIP\'s come from the invoice', async () => {
  await open('staff');
  await d.click(d.button('Edit', row('INV-TEST-std')) ?? [...row('INV-TEST-std').querySelectorAll('button')][0]);
  assert.match(text(modal().querySelector('[data-standard-days]')), /^Their Standard ticket \(INV-TEST-std, Paid\) covers any or all of the days\. Changing them costs nothing\.$/);
  const boxes = () => [...modal().querySelectorAll('input[type="checkbox"]')];
  assert.deepEqual(boxes().map(b => b.checked), [false, true, false]);
  await d.toggle(boxes()[2]);
  await d.toggle(boxes()[1]);
  await d.click(d.button('Save guest', modal()));
  assert.deepEqual(server.sent('event_save_guest'), [{ p_guest: { id: 'std', event_id: 'ev-1', name: 'Test Standard', phone: '+61 491 570 156',
    customer_id: 'c-9', days: [DAYS[2]], registered_by: null, notes: 'Veg' } }]);
  none(modal());

  await d.click([...row('INV-TEST-vip').querySelectorAll('button')].find(b => /Edit/.test(b.textContent + (b.getAttribute('aria-label') ?? ''))));
  assert.equal(modal().querySelectorAll('input[type="checkbox"]').length, 0);
  assert.match(text(modal()), /Days come from the invoice/);
});

test('at the door, a Standard guest with other days is put on today with one press, then checked in', async () => {
  await open('staff');
  await tab('Check-in');
  none(document.querySelector('[data-other-days]'), 'only for someone looked for');
  await d.setValue(doorSearch(), '570 156');
  const others = () => document.querySelector('[data-other-days]');
  assert.match(text(others()), /Standard guests with other days\. Adding .* costs nothing\..*Test Standard.*Standard · INV-TEST-std · Paid.*Coming /);
  assert.equal(others().querySelectorAll('.events-checkin-row').length, 1);
  await d.click(others().querySelector('button'));
  assert.deepEqual(server.sent('event_save_guest'), [{ p_guest: { id: 'std', event_id: 'ev-1', name: 'Test Standard', phone: '+61 491 570 156',
    customer_id: 'c-9', notes: 'Veg', days: [DAYS[0], DAYS[1]] } }], 'the day is added; nothing else of theirs changes');
  none(others(), 'they are on the day\'s list now');
  assert.ok([...document.querySelectorAll('.events-checkin-row')].some(r => r.textContent.includes('Test Standard')));

  // A refusal stays by the person.
  await open('staff', { setup: s => { s.handlers.event_save_guest = () => { throw refusal("Test Standard's Standard ticket is not on the guest list now, so its days cannot change."); }; } });
  await tab('Check-in');
  await d.setValue(doorSearch(), 'test standard');
  await d.click(others().querySelector('button'));
  assert.match(text(others().querySelector('[role="alert"]')), /is not on the guest list now/);

  // Only a Standard ticket: a VIP comes every day, and a free guest's days are a matter for the list.
  await d.setValue(doorSearch(), 'test web');
  none(others());
});

// ── the three prices ───────────────────────────────────────────────────────
test('the event\'s settings keep the three tickets and their prices together', async () => {
  await open('owner');
  await d.click(d.button('Edit', document.querySelector('.events-head')) ?? d.button('Edit event') ?? [...document.querySelectorAll('button')].find(b => /^Edit/.test(b.textContent.trim())));
  await d.tick();
  assert.deepEqual([...modal().querySelectorAll('[data-entry-ticket]')].map(x => x.dataset.entryTicket), ['vip', 'standard', 'upgrade']);
  assert.deepEqual([...modal().querySelectorAll('[aria-label="Remove option"]')].map(b => b.disabled), [true, true, true]);
  const price = n => [...modal().querySelectorAll('input[type="number"]')].filter(i => /price/i.test(i.getAttribute('aria-label') ?? ''))[n];
  await d.setValue(price(0), '104');
  const save = () => d.click([...modal().querySelectorAll('.modal-footer button')].at(-1));
  await save();
  assert.match(text(modal()), /"VIP upgrade" must cost the VIP price less the "Standard" price: S\$104\.00 - S\$10\.00 = S\$94\.00\./);
  assert.equal(server.sent('event_save').length, 0);
  await d.setValue(price(2), '94');
  await save();
  assert.deepEqual(server.sent('event_save')[0].p_event.options.map(o => [o.id, Number(o.price)]), [['op-vip', 104], ['op-std', 10], ['op-up', 94]]);
});

test('the price rule, to the cent', () => {
  const entry = model.normalizeEventEntry(ENTRY());
  const prices = (v, s, u) => [{ id: 'op-vip', name: '3 Days', price: v }, { id: 'op-std', name: 'Standard', price: s }, { id: 'op-up', name: 'VIP upgrade', price: u }];
  assert.equal(mod.entryPriceProblem(prices('94', '10', '84'), entry), null);
  assert.equal(mod.entryPriceProblem(prices('94.10', '9.95', '84.15'), entry), null, 'cents add up whatever a computer makes of them');
  assert.match(mod.entryPriceProblem(prices('94', '10', '84.01'), entry), /S\$94\.00 - S\$10\.00 = S\$84\.00/);
  assert.equal(mod.entryPriceProblem(prices('', '10', '84'), entry), null, 'a missing price has its own message');
  assert.equal(mod.entryPriceProblem(prices('94', '10', '1'), null), null, 'no other event has this rule');
});

// ── every other event, and a database without 561 ──────────────────────────
const HEADERS = (entry) => mod.guestExportColumns({ id: 'ev-1', name: 'x', days: DAYS.map(day => ({ day })), options: [] }, null, null, 'none', entry).map(c => c.header);
test('an event without paid entry is exactly as before', async () => {
  for (const [what, setup] of [['no paid entry', s => { s.entry = { paid_entry: false }; }], ['a database without 561', s => { s.handlers.event_entry = MISSING; }]]) {
    await open('owner', { setup });
    none(document.querySelector('[data-paid-entry], [data-web-free], [data-web-free-note], [data-web-again], [data-upgraded-from], [data-upgraded-away], [data-entry-error]'), what);
    assert.ok(d.button('Add guest'), what);
    assert.match(d.text().replace(/\s+/g, ' '), /6 registered \(4 ticket, 2 free\) · 2 cancelled/, what);
    assert.match(text(document.querySelector('[data-vip-places]')), /Free guests can still be added\./);
    assert.equal([...document.querySelectorAll('.events-head .events-chip')].some(c => c.textContent.includes('(VIP)')), false);
    await d.click([...row('INV-TEST-std').querySelectorAll('button')][0]);
    assert.equal(modal().querySelectorAll('input[type="checkbox"]').length, 0, 'a ticket guest\'s days come from the invoice');
    await d.click(d.button('Cancel', modal()));
    await tab('Check-in');
    await d.setValue(doorSearch(), 'test standard');
    none(document.querySelector('[data-other-days]'), what);
  }
  const before = server.sent('event_entry').length;
  await tab('Guests');
  await tab('Check-in');
  assert.equal(server.sent('event_entry').length, before, 'a database without it is asked once');
  assert.equal(before, 1);
});

test('the export gains its two columns with paid entry only', () => {
  const entry = model.normalizeEventEntry(ENTRY());
  assert.deepEqual(HEADERS(null).filter(h => ['Upgraded from', 'Website sign-up'].includes(h)), []);
  assert.deepEqual(HEADERS(entry).filter(h => !HEADERS(null).includes(h)), ['Upgraded from', 'Website sign-up']);
  const columns = mod.guestExportColumns({ id: 'ev-1', name: 'x', days: DAYS.map(day => ({ day })), options: [] }, null, null, 'none', entry);
  const cell = (id, header) => columns.find(c => c.header === header).value(people().find(g => g.guest_id === id));
  assert.equal(cell('up', 'Upgraded from'), 'Standard · INV-TEST-away');
  assert.equal(cell('web2', 'Website sign-up'), 'Free, for review · also has a ticket');
  assert.equal(cell('std', 'Website sign-up'), '');
});

test('a read that fails says so, and keeps what was shown', async () => {
  await open('staff', { setup: s => { s.handlers.event_entry = NO_ANSWER; } });
  assert.match(text(document.querySelector('[data-entry-error]')), /Could not load the event's paid entry .*Failed to fetch/);
  await open('staff');
  server.handlers.event_entry = NO_ANSWER;
  await d.click([...row('INV-TEST-std').querySelectorAll('button')][0]);
  await d.click(d.button('Save guest', modal()));
  assert.match(text(document.querySelector('[data-entry-error]')), /showing what was loaded before/);
  assert.ok(document.querySelector('[data-paid-entry]'), 'the prices stay');
  none(d.button('Add guest'));
});

test('an answer that is not paid entry is never taken for one', () => {
  for (const v of [null, undefined, {}, { paid_entry: false }, { paid_entry: 'true', standard_option_id: 'a', upgrade_option_id: 'b' }, { paid_entry: true }, { paid_entry: true, standard_option_id: 'a' }]) {
    assert.equal(model.normalizeEventEntry(v), null);
  }
  const e = model.normalizeEventEntry({ paid_entry: true, standard_option_id: 'a', upgrade_option_id: 'b' });
  assert.deepEqual([e.vip_option_id, e.vip_price, e.standard_on_sale, e.upgrades, e.web_free, e.web_again], [null, null, false, {}, {}, {}]);
});
