// An event's VIP places and their limit (560), as staff see them: the real
// Events page, and the hint on the invoice form, rendered in jsdom against a
// fake server that answers as event_vip_places and event_vip_limit_save do.
// It talks to nothing, and scripts/events/tests/vip-limit-560.sql is what
// tests the database's side.
//
// It checks what the page promises:
//   * everyone who runs the event sees the VIP places taken and left; only an
//     Owner or Manager has Change VIP limit (not an Admin, not Staff), and only
//     where the server says the event can have one;
//   * someone who comes on three days is one place;
//   * a place is taken by who is on the guest list and by a website payment that has arrived; who has no confirmed payment yet on the
//     website (a transfer to confirm, an open checkout) is told apart, and a sale here goes ahead of them (566);
//   * a full event, and one with a payment too many, say so and what to do;
//     check-in and free guests go on as before;
//   * the limit is saved only by Save limit, only when it is a whole number the
//     server would take, and the page then shows what the server answered; a
//     refusal, or no answer, keeps the window open with the reason;
//   * a database without 560 shows none of it and is asked once; a read that
//     fails keeps the numbers shown and says so;
//   * the invoice form says how many places are left, warns before a sale that
//     has no place, never stops it, and shows the server's refusal as it is.
//
// Every name and phone here is invented.
// Run: node --test scripts/events/tests/vip-places.test.mjs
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
      export { TicketVipPlaces } from './src/components/events/VipPlaces';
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
const { React, EventsPage, TicketVipPlaces, model } = mod;
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

// ── the fake server ────────────────────────────────────────────────────────
const TODAY = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const addDays = (day, n) => { const [y, m, dd] = day.split('-').map(Number); return new Date(Date.UTC(y, m - 1, dd + n)).toISOString().slice(0, 10); };
const DAYS = [TODAY, addDays(TODAY, 1), addDays(TODAY, 2)];
const refusal = (message, code = 'P0001') => Object.assign(new Error(message), { refused: true, code });
const MISSING = () => { throw refusal('Could not find the function in the schema cache', 'PGRST202'); };
const NO_ANSWER = () => { throw refusal('TypeError: Failed to fetch', ''); };

/** `vip` is what the database holds; `ticket` guests come on all three days. */
function makeServer(role, vip, { event: changes = {} } = {}) {
  const people = () => vip.on_list + vip.received + vip.transfers + vip.checkouts;
  const room = n => (vip.limit === null ? null : Math.max(0, vip.limit - n));
  // As 566 answers; `before566`: as 560 did, when every website order held its places at the counter too.
  const places = () => ({ limit: vip.limit, people: people(), on_list: vip.on_list, payments: vip.received + vip.transfers, checkouts: vip.checkouts,
    left: room(people()), can_edit: ['owner', 'manager'].includes(role) && !vip.old_channel,
    ...(vip.before566 ? {} : { received: vip.received, transfers: vip.transfers, counter_left: room(vip.on_list + vip.received), transfer_hours: 24 }) });
  const guest = (id, name, ticket) => ({
    guest_id: id, name, phone: null, customer_id: null, customer_name: null, source: ticket ? 'ticket' : 'free', status: 'registered',
    cancelled_reason: null, notes: null, registered_by: null, registered_by_name: null, ticket_option_id: ticket ? 'op-vip' : null,
    ticket_option_name: ticket ? 'VIP' : null, invoice_id: ticket ? `inv-${id}` : null, invoice_no: ticket ? `INV-TEST-${id}` : null,
    invoice_status: ticket ? 'paid' : null, invoice_total: ticket ? 94 : null, invoice_paid: ticket ? 94 : null, invoice_store_id: 'st-1',
    created_at: `${TODAY}T01:00:00Z`, email: null, order_id: null, payment_methods: null,
    days: DAYS.map(day => ({ day, attended_at: null, check_in_code: null, checked_in_by_name: null })),
  });
  const s = {
    calls: [], vip, gate: {},
    handlers: {
      events_list: () => [{
        id: 'ev-1', name: 'Test January Class', description: null, daily_start: '09:00', daily_end: '19:00', early_bird_until: null,
        early_bird_percent: null, is_active: true, notes: null, created_at: `${TODAY}T01:00:00Z`, first_day: DAYS[0], last_day: DAYS[2],
        days: DAYS.map(day => ({ day, capacity: null, registered: 0, attended: 0 })), stores: [{ id: 'st-1', name: 'North Store' }],
        options: [{ id: 'op-vip', name: 'VIP', days_count: 3, price: 94, is_active: true, sort_order: 1, early_bird_price: null, sold: true }],
        guests: 0, ticket_guests: 0, free_guests: 0, can_manage: role !== 'staff', can_run: true, web_channel_mode: null, ...changes,
      }],
      my_assigned_stores: () => [{ store_id: 'st-1', store_name: 'North Store', is_default: true }],
      event_guest_list: () => [...Array.from({ length: vip.on_list }, (_, i) => guest(`g-${i + 1}`, `Test Guest ${i + 1}`, true)),
        guest('g-free', 'Test Free Guest', false)],
      event_save_guest: () => ({ guest_id: 'g-new', over_capacity: [] }),
      event_check_in: a => ({ guest_id: a.p_guest_id, day: a.p_day, attended_at: `${TODAY}T02:00:00Z`, check_in_code: a.p_code,
        checked_in_by: 'u-1', checked_in_by_name: 'Test Person', already_in: false, changed: true }),
      event_vip_places: places,
      event_vip_limit_save: ({ p_limit: n }) => {
        if (!['owner', 'manager'].includes(role)) throw refusal('Your role cannot do this.', '42501');
        if (n !== null && (n < 1 || n > 10000)) throw refusal('The VIP limit is a whole number of people, from 1 to 10,000');
        if (n !== null && n !== vip.limit && serverRefuses(n, places())) {
          const unpaid = vip.transfers + vip.checkouts;
          throw refusal(`There are ${people()} VIP people already (${[`${vip.on_list} on the guest list`, vip.received && `${vip.received} with a website payment received`,
            unpaid && `${unpaid} on website orders with no confirmed payment`].filter(Boolean).join(', ')}), so the limit cannot be ${n}`);
        }
        vip.limit = n;
        return places();
      },
    },
  };
  const answer = async (name, args) => {
    s.calls.push({ name, args });
    await Promise.resolve();
    const gate = s.gate[name]?.shift();
    const fn = s.handlers[name] ?? MISSING;
    try {
      const data = structuredClone(fn(args) ?? null);
      if (gate) await gate;
      return { data, error: null };
    } catch (e) {
      if (!e.refused) throw e;
      return { data: null, error: { message: e.message, code: e.code } };
    }
  };
  s.rpc = (name, args) => answer(name, args);
  const query = new Proxy({}, { get: (_, k) => (k === 'then'
    ? (res, rej) => Promise.resolve({ data: [], error: null }).then(res, rej) : () => query) });
  s.from = () => query;
  s.count = name => s.calls.filter(c => c.name === name).length;
  return s;
}
// event_vip_limit_save's own rule, as 560 writes it.
const serverRefuses = (n, p) => n < p.on_list || (n < p.people && n <= (p.limit ?? n));

let server;
async function open(role, vip = {}, options = {}) {
  server = globalThis.__server = makeServer(role, { limit: 10, on_list: 7, received: 0, transfers: 0, checkouts: 0, ...vip }, options);
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Test Person', role, is_active: true } };
  options.setup?.(server);
  await d.mount(React.createElement(EventsPage));
  await d.click(document.querySelector('.events-card'));
}
const line = () => document.querySelector('[data-vip-places]');
const chip = () => line()?.querySelector('.events-chip');
const modal = () => document.querySelector('.modal');
const box = () => document.getElementById('vip-limit-number');
// "It is not there", compared as short text: a failed comparison of a page element prints the whole page, and React's
// own data with it, and takes the computer's memory.
const none = (el, message) => assert.equal(el?.outerHTML.slice(0, 160) ?? null, null, message);
const alertIn = scope => scope?.querySelector('[role="alert"]')?.textContent ?? null;
const radio = value => modal().querySelector(`input[type="radio"][value="${value}"]`);
const save = () => d.click(d.button('Save limit', modal()));
const limitSaves = () => server.calls.filter(c => c.name === 'event_vip_limit_save').map(c => c.args);
const openLimit = () => d.click(d.button('Change VIP limit') ?? d.button('Set VIP limit'));
const tab = name => d.click([...document.querySelectorAll('[role="tab"]')].find(b => b.textContent.trim() === name));

// ── who sees and changes what ──────────────────────────────────────────────
for (const [role, edits] of [['owner', true], ['manager', true], ['admin', false], ['staff', false]]) {
  test(`${role}: sees the VIP places taken and left, and ${edits ? 'can' : 'cannot'} change the limit`, async () => {
    await open(role);
    assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
    assert.equal(chip().className, 'events-chip', 'room left: no warning colour');
    assert.equal(!!d.button('Change VIP limit'), edits);
    assert.deepEqual(server.calls.find(c => c.name === 'event_vip_places').args, { p_event_id: 'ev-1' });
  });
}

test('the button needs both the role and the server\'s word', async () => {
  // Were the server to say an Admin or Staff may, the page still offers it to an Owner or Manager only.
  for (const role of ['admin', 'staff']) {
    await open(role, {}, { setup: s => { const places = s.handlers.event_vip_places; s.handlers.event_vip_places = () => ({ ...places(), can_edit: true }); } });
    assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
    none(d.button('Change VIP limit'), role);
  }
  await open('owner', { old_channel: true });
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
  none(d.button('Change VIP limit'), 'an event the server gives no limit');
});

test('someone who comes on all three days is one place, not three', async () => {
  await open('staff');
  const perDay = [...document.querySelectorAll('.events-head .events-chip')].filter(c => /registered/.test(c.textContent));
  assert.equal(perDay.length, 3);
  assert.ok(perDay.every(c => c.textContent.includes('8 registered')), 'each day counts everyone, the free guest too');
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
  assert.match(line().textContent, /One person is one place, whichever of the 3 days they come\./);
  assert.equal(model.fmtDayList(['2027-01-02', '2027-01-03', '2027-01-04']), 'Sat 2 Jan, Sun 3 Jan & Mon 4 Jan 2027');
});

test('a website payment that has arrived takes a place; who has no confirmed payment yet is told apart, and a sale here goes first', async () => {
  await open('staff', { on_list: 5, received: 1, transfers: 1, checkouts: 2 });
  assert.equal(chip().textContent, 'VIP places: 6 of 10 taken · 4 left');
  assert.match(line().textContent, /5 on the guest list, 1 with a website payment received\./);
  assert.equal(line().querySelector('[data-vip-unpaid]').textContent, 'On the website 3 more people have no confirmed payment yet: 1 by a transfer to confirm, 2 in a checkout open now. '
    + 'Their places are held on the website only: a VIP sold here goes ahead of them.');
  await open('staff', { transfers: 1 });
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
  assert.ok(!line().textContent.includes('on the guest list'), 'the guest list alone has the places taken: it is not said twice');
  assert.equal(line().querySelector('[data-vip-unpaid]').textContent, 'On the website 1 more person has no confirmed payment yet: 1 by a transfer to confirm. '
    + 'Their place is held on the website only: a VIP sold here goes ahead of them.');
  // Nobody is paying: nothing about the website.
  await open('staff', { received: 1 });
  none(line().querySelector('[data-vip-unpaid]'));
  assert.ok(!line().textContent.includes('On the website'));
});

test('more people paying on the website than there are places: this page still has the places nobody has paid for', async () => {
  await open('staff', { on_list: 8, transfers: 1, checkouts: 2 });
  assert.equal(chip().textContent, 'VIP places: 8 of 10 taken · 2 left');
  assert.equal(chip().className, 'events-chip');
});

test('a database without 566: every website order holds its places here too, as before', async () => {
  await open('owner', { on_list: 5, received: 1, checkouts: 2, before566: true });
  assert.equal(chip().textContent, 'VIP places: 8 of 10 taken · 2 left');
  assert.match(line().textContent, /5 on the guest list, 3 with a website payment or checkout\./);
  none(line().querySelector('[data-vip-unpaid]'));
  await openLimit();
  assert.match(modal().textContent, /and so do website payments waiting for their invoices and website checkouts open now\./);
  assert.ok(!/hours|70 minutes/.test(modal().textContent));
  await ticket({ on_list: 5, received: 1, checkouts: 2, before566: true }, 2);
  assert.equal(hint().textContent, 'VIP places: 2 of 10 left.');
});

test('without a limit only an Owner or Manager is shown anything: the count, and Set VIP limit', async () => {
  for (const role of ['owner', 'manager']) {
    await open(role, { limit: null });
    assert.equal(chip().textContent, 'VIP places: no limit · 7 VIP people');
    assert.ok(d.button('Set VIP limit'));
  }
  for (const role of ['admin', 'staff']) { await open(role, { limit: null }); none(line()); }
  // An event the server gives no limit (an older website order page), one that is over, and one that sells nothing.
  await open('owner', { limit: null, old_channel: true });
  none(line());
  await open('owner', { limit: null }, { event: { options: [] } });
  none(line());
});

// ── full, and more than full ───────────────────────────────────────────────
test('a full event says so and what can be done, and free guests are still added', async () => {
  await open('staff', { on_list: 10 });
  assert.equal(chip().textContent, 'VIP places: 10 of 10 taken · full');
  assert.ok(chip().classList.contains('events-chip-full'));
  assert.match(line().textContent, /No more VIP tickets can be sold until a VIP is cancelled or an Owner or Manager raises the limit\.\s*Free guests can still be added\./);
  await d.click(d.button('Add guest'));
  await d.setValue(modal().querySelector('input[type="text"], input:not([type])'), 'Test New Guest');
  for (const c of modal().querySelectorAll('input[type="checkbox"]')) if (!c.checked) await d.toggle(c);
  await d.click([...modal().querySelectorAll('.modal-footer button')].pop());
  assert.equal(server.count('event_save_guest'), 1, 'the free guest is saved as before');

  // A checkout open on the website, or a transfer nobody has confirmed, keeps nobody here from the last place; and once it is sold, they are told.
  await open('owner', { on_list: 9, transfers: 1 });
  assert.equal(chip().textContent, 'VIP places: 9 of 10 taken · 1 left');
  await open('owner', { on_list: 10, checkouts: 1 });
  assert.equal(chip().textContent, 'VIP places: 10 of 10 taken · full');
  assert.match(line().textContent, /until a VIP is cancelled or you raise the limit\. Free guests can still be added\./);
  assert.equal(line().querySelector('[data-vip-unpaid]').textContent, 'On the website 1 more person has no confirmed payment yet: 1 in a checkout open now. '
    + 'VIP is full for them too: if they pay now, their order waits on Website orders for a refund or more room.');
});

test('a payment too many is shown as over the limit, with who can put it right', async () => {
  await open('manager', { on_list: 10, received: 1 });
  assert.equal(chip().textContent, 'VIP places: 11 of 10 taken · 1 over the limit');
  assert.ok(chip().classList.contains('events-chip-over'));
  assert.match(line().textContent, /On Website orders, refund one and close its order, or make room: cancel a VIP or raise the limit\./);
  await open('staff', { on_list: 10, received: 1 });
  assert.match(line().textContent, /An Owner or Manager refunds one or makes room\./);
});

// ── changing the limit ─────────────────────────────────────────────────────
test('the limit is saved only by Save limit, and the page shows what the server answered', async () => {
  await open('owner');
  await openLimit();
  assert.equal(modal().querySelector('h3').textContent, 'VIP limit: Test January Class', 'it is this event\'s limit');
  assert.equal(box().value, '10');
  assert.equal(modal().querySelector('[data-vip-now]').textContent, 'VIP places: 7 of 10 taken · 3 left');
  assert.ok(modal().textContent.includes(model.fmtDayList(DAYS)), 'the days one place covers are named');
  await d.setValue(box(), '12');
  assert.equal(modal().querySelector('[data-vip-after]').textContent, '5 left once saved');
  assert.deepEqual(limitSaves(), [], 'typing saves nothing');
  await save();
  assert.deepEqual(limitSaves(), [{ p_event_id: 'ev-1', p_limit: 12 }]);
  none(modal());
  assert.equal(chip().textContent, 'VIP places: 7 of 12 taken · 5 left');
  assert.ok(d.text().includes('The VIP limit is now 12. VIP places: 7 of 12 taken · 5 left.'));

  // Cancel saves nothing, and neither does closing.
  await openLimit();
  await d.setValue(box(), '20');
  await d.click(d.button('Cancel', modal()));
  none(modal());
  assert.equal(limitSaves().length, 1);
});

test('Enter saves too, and a first limit can be set', async () => {
  await open('manager', { limit: null });
  await openLimit();
  assert.equal(box().value, '');
  await d.setValue(box(), '10');
  await mod.act(async () => { box().dispatchEvent(new dom.window.KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); });
  await d.tick();
  assert.deepEqual(limitSaves(), [{ p_event_id: 'ev-1', p_limit: 10 }]);
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
});

test('a limit the server would not take is never sent, and the reason is shown', async () => {
  await open('owner', { on_list: 6, received: 1, checkouts: 1 });
  await openLimit();
  assert.match(modal().querySelector('[data-vip-now]').textContent, /^VIP places: 7 of 10 taken · 3 left6 on the guest list, 1 with a website payment receivedOn the website 1 more person has no confirmed payment yet: 1 in a checkout open now$/);
  assert.match(document.getElementById('vip-limit-rule').textContent, /and so do website payments that have arrived and wait for their invoices\. Free guests do not\. On the website, a checkout holds its place for 70 minutes, and a transfer nobody confirms for 24 hours; a VIP sold here goes ahead of them\.$/);
  const whole = /The VIP limit is a whole number of people, from 1 to 10,000\./;
  for (const [typed, why] of [['', /Enter the most VIP people the event takes, or choose No limit\./], ['0', whole], ['-3', whole], ['7.5', whole],
    ['ten', whole], ['1e2', whole], ['10001', whole], ['10', /The VIP limit is 10 already\./],
    ['7', /There are 8 VIP people already \(6 on the guest list, 1 with a website payment received, 1 on website orders with no confirmed payment\), so the limit cannot be 7\. The lowest it can be now is 8\./]]) {
    await d.setValue(box(), typed);
    await save();
    assert.match(alertIn(modal()), why, `typed "${typed}"`);
  }
  assert.deepEqual(limitSaves(), []);
  await d.setValue(box(), ' 8 ');
  assert.equal(modal().querySelector('[data-vip-after]').textContent, '1 left once saved');
  await save();
  assert.deepEqual(limitSaves(), [{ p_event_id: 'ev-1', p_limit: 8 }]);
  assert.equal(chip().textContent, 'VIP places: 7 of 8 taken · 1 left');
  // As many as are taken, and nobody paying on the website: full.
  server.vip.checkouts = 0;
  await openLimit();
  await d.setValue(box(), '7');
  assert.equal(modal().querySelector('[data-vip-after]').textContent, 'Full once saved');
  await save();
  assert.equal(chip().textContent, 'VIP places: 7 of 7 taken · full');
});

test('No limit takes the limit off', async () => {
  await open('manager');
  await openLimit();
  await d.toggle(radio('none'));
  none(box());
  assert.ok(modal().textContent.includes('VIP tickets will sell without a limit once saved.'));
  await save();
  assert.deepEqual(limitSaves(), [{ p_event_id: 'ev-1', p_limit: null }]);
  assert.equal(chip().textContent, 'VIP places: no limit · 7 VIP people');
  assert.ok(d.text().includes('The VIP limit is off: VIP tickets sell without a limit.'));
});

test('the page allows exactly the limits event_vip_limit_save allows', () => {
  const str = n => String(n);
  for (const limit of [null, 1, 2, 3, 4, 5, 6]) for (let on_list = 0; on_list <= 5; on_list++) for (let web = 0; web <= 3; web++) for (let received = 0; received <= web; received++) {
    const p = model.normalizeVipPlaces({ limit, on_list, received, transfers: web - received, checkouts: 0, people: on_list + web, transfer_hours: 24, can_edit: true });
    for (let n = 1; n <= 10; n++) {
      if (n === limit) continue;
      assert.equal(model.vipLimitProblem(str(n), p) !== null, serverRefuses(n, p), `limit ${limit}, ${on_list} + ${web} (${received} received), to ${n}`);
      assert.equal(n < model.vipLimitLowest(p), serverRefuses(n, p), `lowest: limit ${limit}, ${on_list} + ${web} (${received} received), to ${n}`);
    }
  }
});

test('a refusal keeps the window and what was typed, with the server\'s reason and the numbers as they are now', async () => {
  await open('owner');
  await openLimit();
  await d.setValue(box(), '8');
  // Two more VIPs are sold while the window is open.
  server.vip.on_list = 9;
  await save();
  assert.equal(limitSaves().length, 1);
  assert.equal(box().value, '8');
  assert.match(alertIn(modal()), /^⚠Not saved\. There are 9 VIP people already .*so the limit cannot be 8$/);
  assert.equal(modal().querySelector('[data-vip-now]').textContent, 'VIP places: 9 of 10 taken · 1 left');
  // Someone whose role was changed meanwhile.
  server.handlers.event_vip_limit_save = () => { throw refusal('Your role cannot do this.', '42501'); };
  await d.setValue(box(), '15');
  await save();
  assert.match(alertIn(modal()), /Not saved\. Your role cannot do this\./);
  assert.equal(server.vip.limit, 10);
});

test('no answer to a save: not saved is said only when it was not', async () => {
  await open('owner');
  await openLimit();
  await d.setValue(box(), '15');
  const real = server.handlers.event_vip_limit_save;
  server.handlers.event_vip_limit_save = NO_ANSWER;
  await save();
  assert.match(alertIn(modal()), /Not saved: there was no answer from the server\. Check the connection and save again\./);
  assert.equal(box().value, '15');
  // Saved, and the answer lost on its way back.
  server.handlers.event_vip_limit_save = a => { real(a); return NO_ANSWER(); };
  await save();
  none(modal());
  assert.equal(chip().textContent, 'VIP places: 7 of 15 taken · 8 left');
});

test('an untouched box follows a limit someone else saved; a typed one is kept', async () => {
  await open('owner');
  server.vip.limit = 14;
  await openLimit();
  assert.equal(box().value, '14', 'the numbers are read again on opening');
  await d.setValue(box(), '16');
  server.vip.limit = 13;
  await d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
  assert.equal(box().value, '16');
  assert.equal(modal().querySelector('[data-vip-now]').textContent, 'VIP places: 7 of 13 taken · 6 left');
});

test('closing asks only once something would be lost', async () => {
  const asked = [];
  const was = dom.window.confirm;
  dom.window.confirm = q => { asked.push(q); return false; };
  try {
    await open('owner');
    await openLimit();
    await d.click(d.button('Close', modal()));
    none(modal());
    assert.deepEqual(asked, []);
    await openLimit();
    await d.setValue(box(), '11');
    await d.click(d.button('Close', modal()));
    assert.equal(asked.length, 1);
    assert.equal(box().value, '11', 'No keeps the window and what was typed');
  } finally { dom.window.confirm = was; }
});

// ── the rest of the page ───────────────────────────────────────────────────
test('a database without 560: the page is as before, and it is asked once', async () => {
  for (const code of ['PGRST202', '42883']) {
    await open('owner', {}, { setup: s => { s.handlers.event_vip_places = () => { throw refusal('no such function', code); }; } });
    none(line());
    assert.ok(!/VIP places|VIP limit/.test(d.text()));
    assert.equal(document.querySelectorAll('.alert').length, 0);
    await d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
    await tab('Check-in');
    assert.equal(server.count('event_vip_places'), 1);
    assert.equal(document.querySelectorAll('.events-checkin-row').length, 8);
  }
});

test('a read that fails says so and keeps the numbers shown; Retry reads again', async () => {
  const fail = () => { throw refusal('canceling statement due to statement timeout', '57014'); };
  await open('staff', {}, { setup: s => { s.good = s.handlers.event_vip_places; s.handlers.event_vip_places = fail; } });
  assert.match(line().textContent, /Could not load the VIP places\. canceling statement due to statement timeout/);
  assert.equal(document.querySelectorAll('.events-table tbody tr').length, 8, 'the guest list is there all the same');
  server.handlers.event_vip_places = server.good;
  await d.click(d.button('Retry'));
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
  server.handlers.event_vip_places = fail;
  await d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
  assert.equal(chip().textContent, 'VIP places: 7 of 10 taken · 3 left');
  assert.match(line().textContent, /these may be out of date\. canceling statement/);
});

test('an older answer never replaces a newer one', async () => {
  await open('owner');
  let release;
  server.gate.event_vip_places = [new Promise(r => { release = r; })];
  const refresh = () => d.click([...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Refresh'));
  await refresh();           // answered last, with 7 of 10
  server.vip.on_list = 8;
  await refresh();
  assert.equal(chip().textContent, 'VIP places: 8 of 10 taken · 2 left');
  release();
  await d.tick();
  assert.equal(chip().textContent, 'VIP places: 8 of 10 taken · 2 left');
});

test('check-in is as before on a full event, and sends nothing about VIP places', async () => {
  await open('staff', { on_list: 10 });
  await tab('Check-in');
  const before = server.count('event_vip_limit_save');
  const row = document.querySelector('.events-checkin-row[data-guest="g-3"]');
  await d.click([...row.querySelectorAll('button')].find(b => b.textContent.trim() === 'Check in'));
  const sent = server.calls.filter(c => c.name === 'event_check_in');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_guest_id, 'g-3');
  assert.equal(sent[0].args.p_attended, true);
  assert.equal(server.count('event_vip_limit_save'), before);
  assert.ok(document.querySelector('.events-checkin-row[data-guest="g-3"]').classList.contains('done'));
});

test('Website orders: a full event\'s reason is shown, and closing an order frees its places on screen', async () => {
  const WHY = 'VIP is full (the event\'s VIP limit), so no invoice was made. Refund the payment and close this order as refunded, or free a VIP place, or an Owner or Manager raises the limit, and then create the invoices';
  await open('owner', { on_list: 10, received: 1 }, { setup: s => {
    const order = { id: 'vo-1', order_id: 'VIP-TEST-0001', provider: 'hitpay', status: 'recorded', is_test: false, livemode: true, unit_amount: 94,
      quantity: 1, amount_total: 94, amount_paid: 94, payer_name: 'Test Payer', paid_at: `${TODAY}T03:00:00Z`, created_at: `${TODAY}T03:00:00Z`,
      hitpay_payment_id: 'test-payment', people: [{ person_id: 'p-1', position: 1, name: 'Test Payer', match: 'exact', days: DAYS }] };
    Object.assign(s.handlers, {
      web_orders_list: () => ({ channel: null, can_switch: false, orders: [] }),
      event_vip_orders_list: () => ({ settings: { mode: 'live', code: 'TEST-CLASS', store_name: 'North Store', hitpay_method_name: 'HitPay' }, can_close: true, orders: [order] }),
      event_vip_order_invoice: () => { Object.assign(order, { status: 'needs_review', review_reason: WHY }); return { status: 'needs_review', review_reason: WHY, invoice_nos: [] }; },
      event_vip_order_close_refunded: () => { Object.assign(order, { status: 'dismissed', review_reason: 'Refunded outside the app: test' }); s.vip.received = 0; return { ok: true }; },
    });
  } });
  await tab('Website orders');
  await d.click(d.button('Create invoices'));
  await d.click(modal().querySelector('[data-confirm]'));
  assert.ok(alertIn(document.querySelector('[data-vip-orders]')).includes(`VIP-TEST-0001 still waits: ${WHY}`));
  assert.equal(chip().textContent, 'VIP places: 11 of 10 taken · 1 over the limit');
  await d.click(d.button('Close as refunded'));
  await d.setValue(modal().querySelector('textarea, input'), 'Refunded in HitPay (test)');
  await d.click([...modal().querySelectorAll('button')].find(b => b.textContent.trim() === 'Close as refunded'));
  assert.equal(chip().textContent, 'VIP places: 10 of 10 taken · full');
});

test('Website orders: a transfer says until when it holds its VIP places, that this is over, or that its money is confirmed', async () => {
  const stamp = h => new Date(Date.parse(`${TODAY}T04:00:00Z`) + h * 3600e3).toISOString();
  const base = { provider: 'paynow', status: 'recorded', is_test: false, livemode: true, unit_amount: 94, quantity: 1, amount_total: 94, amount_paid: 94,
    payer_name: 'Test Payer', paid_on: TODAY, created_at: stamp(0) };
  const person = (n, more = {}) => ({ person_id: `p-${n}`, position: 1, name: `Test Person ${n}`, match: 'exact', days: DAYS, ticket: 'vip', amount: 94, ...more });
  const orders = [
    { ...base, id: 'o-1', order_id: 'VIP-TEST-HELD', vip_held_until: stamp(24), vip_hold_over: false, money_confirmed_at: null, people: [person(1)] },
    { ...base, id: 'o-2', order_id: 'VIP-TEST-OVER', vip_held_until: stamp(-1), vip_hold_over: true, money_confirmed_at: null, quantity: 3,
      people: [person(2), person(3, { ticket: 'upgrade', amount: 84 }), person(4, { ticket: 'standard', amount: 10 })] },
    { ...base, id: 'o-3', order_id: 'VIP-TEST-CONFIRMED', status: 'needs_review', review_reason: 'VIP is full (test)', vip_held_until: null, vip_hold_over: null, money_confirmed_at: stamp(1), people: [person(5)] },
    { ...base, id: 'o-4', order_id: 'VIP-TEST-HITPAY', provider: 'hitpay', paid_at: stamp(0), vip_held_until: null, vip_hold_over: null, money_confirmed_at: null, people: [person(6)] },
    { ...base, id: 'o-5', order_id: 'VIP-TEST-INVOICED', status: 'invoiced', vip_held_until: null, vip_hold_over: null, money_confirmed_at: stamp(1), people: [person(7)] },
    { ...base, id: 'o-6', order_id: 'VIP-TEST-BEFORE-566', people: [person(8)] },
  ];
  await open('manager', { transfers: 1 }, { setup: s => Object.assign(s.handlers, {
    web_orders_list: () => ({ channel: null, can_switch: false, orders: [] }),
    event_vip_orders_list: () => ({ settings: { mode: 'live', code: 'TEST-CLASS', store_name: 'North Store', hitpay_method_name: 'HitPay' }, can_close: true, orders }),
  }) });
  await tab('Website orders');
  const said = Object.fromEntries([...document.querySelectorAll('[data-vip-order]')].map(r => [r.dataset.vipOrder, r.querySelector('[data-vip-hold]')?.textContent ?? null]));
  assert.deepEqual(said, {
    'VIP-TEST-HELD': `Its VIP place is held on the website until ${model.fmtDateTime(stamp(24))}. Confirm the money before then.`,
    'VIP-TEST-OVER': `Its 2 VIP places are no longer held (since ${model.fmtDateTime(stamp(-1))}). Confirmed now, the order gets them only if they are still free.`,
    'VIP-TEST-CONFIRMED': `Money confirmed on ${model.fmtDateTime(stamp(1))}.`,
    'VIP-TEST-HITPAY': null, 'VIP-TEST-INVOICED': null, 'VIP-TEST-BEFORE-566': null,
  });
  assert.match(model.fmtDateTime(stamp(24)), /12:00 ?pm|12:00/, 'by the clock in Singapore');
});

// ── the invoice form ───────────────────────────────────────────────────────
const hint = () => document.querySelector('[data-ticket-vip-places]');
async function ticket(vip, adding, readAgain = null, setup) {
  server = globalThis.__server = makeServer('staff', { limit: 10, on_list: 7, received: 0, transfers: 0, checkouts: 0, ...vip });
  setup?.(server);
  await d.mount(React.createElement(TicketVipPlaces, { eventId: 'ev-1', adding, readAgain }));
}

test('the invoice form says how many VIP places are left, and warns before a sale that has none', async () => {
  await ticket({}, 2);
  assert.equal(hint().textContent, 'VIP places: 3 of 10 left.');
  assert.ok(!hint().classList.contains('alert'));
  await ticket({}, 4);
  assert.match(hint().textContent, /^Only 3 of 10 VIP places left, and this adds 4 people\. The invoice will be refused until a VIP is cancelled, or an Owner or Manager raises the limit on the event's page\./);
  await ticket({ on_list: 10 }, 1);
  assert.match(hint().textContent, /^VIP is full: all 10 places are taken\..*Someone who is a VIP at this event already takes no extra place\.$/);
  assert.ok(hint().classList.contains('alert-warning'));
  await ticket({ on_list: 10 }, 0);
  assert.equal(hint().textContent, 'VIP places: 0 of 10 left.', 'correcting an invoice whose people have their places is no warning');
});

test('the invoice form: who has no confirmed payment yet on the website stops no sale, and staff are told that it goes ahead of them', async () => {
  await ticket({ on_list: 8, transfers: 1, checkouts: 1 }, 2);
  assert.equal(hint().textContent, 'VIP places: 2 of 10 left. On the website 2 people have no confirmed VIP payment yet (1 by a transfer to confirm, 1 in a checkout open now): this sale goes ahead of them.');
  assert.ok(!hint().classList.contains('alert'));
  await ticket({ on_list: 8, checkouts: 1 }, 0);
  assert.equal(hint().textContent, 'VIP places: 2 of 10 left.', 'nobody is added: nobody is passed');
  // A payment that has arrived does take a place.
  await ticket({ on_list: 8, received: 2 }, 1);
  assert.match(hint().textContent, /^VIP is full: all 10 places are taken\./);
});

test('the invoice form says nothing without a limit, without 560, or when the read fails', async () => {
  await ticket({ limit: null }, 3);
  none(hint());
  for (const gone of [MISSING, NO_ANSWER, () => null, () => []]) {
    await ticket({}, 3, null, s => { s.handlers.event_vip_places = gone; });
    none(hint());
    assert.equal(d.text(), '');
  }
});

test('the invoice form reads the places again when a save is refused', async () => {
  await ticket({ on_list: 9 }, 1);
  let refused;
  await d.mount(React.createElement(() => {
    const [why, setWhy] = React.useState(null);
    refused = setWhy;
    return React.createElement(TicketVipPlaces, { eventId: 'ev-1', adding: 1, readAgain: why });
  }));
  assert.equal(hint().textContent, 'VIP places: 1 of 10 left.');
  const before = server.count('event_vip_places');
  server.vip.on_list = 10; // someone else took the last place
  await mod.act(async () => refused('VIP is full: …'));
  await d.tick();
  assert.equal(server.count('event_vip_places'), before + 1);
  assert.match(hint().textContent, /^VIP is full: all 10 places are taken\./);
});

test('the invoice form counts what the whole invoice adds, and shows the server\'s refusal as it is', async () => {
  const page = readFileSync(join(REPO, 'src/pages/InvoicesPage.tsx'), 'utf8');
  assert.match(page, /<TicketVipPlaces key=\{o\.event_id\} eventId=\{o\.event_id\} adding=\{atEvent\(cLines\) - atEvent\(originalDrafts\)\} readAgain=\{cErr\} \/>/);
  assert.match(page, /setCErr\(goodsRefusal\(error\.message\) \?\? error\.message\)/);
  const { goodsRefusal } = await import('../../../src/lib/invoices/handover.mjs');
  assert.equal(goodsRefusal('VIP is full: "Test January Class" takes 10 VIP people in all, and this would make 11. Cancel a VIP first, or an Owner or Manager can raise the limit on the event\'s page.'), null);
});
