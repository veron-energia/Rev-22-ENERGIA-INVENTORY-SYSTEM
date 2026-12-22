// Selling the tickets of an event with paid entry (561) on the invoice form:
// the real Invoices page, rendered in jsdom against the invoice preview's
// in-memory stand-in, which records every call. It talks to nothing;
// scripts/events/tests/standard-ticket-561.sql is what tests the database.
//
// It checks what the form promises:
//   * Standard: each person has days of their own and a phone or a customer
//     record; the line has one price, so no discount and no price box, and it
//     takes no VIP place;
//   * someone is let in free by FOC on a Standard ticket, with a reason, always
//     for everyone on its line; never on an upgrade;
//   * VIP upgrade: the people are chosen from the event's Standard guests, the
//     ones who cannot be upgraded say why, and nothing is typed;
//   * a correction sends a person's days only when they were changed in it, and
//     leaves alone someone who is VIP by now;
//   * the full VIP ticket and every other event's tickets are sold as before;
//   * staff without access to the event are not offered the upgrade, are named
//     nobody, and are told who can sell it.
//
// Every name and phone here is invented.
// Run: node --test scripts/events/tests/paid-entry-invoice.test.mjs
process.env.TZ = 'America/Los_Angeles';

import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { setupDom, driver } from '../../ui/page-harness.mjs';

const REPO = fileURLToPath(new URL('../../../', import.meta.url));
const dom = setupDom('https://invoices.invalid/');
dom.window.scrollTo = () => {};
const built = await build({
  stdin: {
    contents: `
      import React from 'react';
      export { default as InvoicesPage } from './src/pages/InvoicesPage';
      export { linkStands, entryPerson, entryLineProblem, peopleForTicket } from './src/components/events/EntryTicket';
      export { MemoryRouter } from 'react-router-dom';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react';
      export { React };`,
    loader: 'tsx', resolveDir: REPO,
  },
  bundle: true, write: false, format: 'esm', jsx: 'automatic', platform: 'browser',
  loader: { '.css': 'empty' }, logLevel: 'silent',
  define: { 'process.env.NODE_ENV': '"development"', 'import.meta.env': '{"DEV":false}' },
  plugins: [{ name: 'stand-ins', setup(b) {
    b.onResolve({ filter: /(^|\/)(lib\/)?supabase$/ }, () => ({ path: `${REPO}scripts/events/invoice-preview/supabase-stub.ts` }));
    b.onResolve({ filter: /(^|\/)context\/AuthContext$/ }, () => ({ path: `${REPO}scripts/events/invoice-preview/auth-stub.tsx` }));
  } }],
});
const mod = await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));
const { React, MemoryRouter, InvoicesPage, act } = mod;
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

const ALL = ['2027-01-02', '2027-01-03', '2027-01-04'];
const wait = async ms => { await act(async () => { await new Promise(r => setTimeout(r, ms)); }); await d.tick(3); };
const calls = name => window.__calls.filter(c => c.name === name);
const last = name => calls(name).at(-1);
const open = async () => {
  window.__calls.length = 0;
  await d.mount(React.createElement(MemoryRouter, null, React.createElement(InvoicesPage)));
};
const modal = () => [...document.querySelectorAll('.modal')].at(-1);
const text = el => el?.textContent.replace(/\s+/g, ' ').trim() ?? null;
const field = label => document.querySelector(`[aria-label="${label}"]`);
const person = (n, what) => field(`Ticket person ${n} ${what}`);
const day = (n, name) => [...document.querySelectorAll('[data-person-days] input')].find(i => i.getAttribute('aria-label') === `Ticket person ${n} ${name}`);
const ticked = n => [...document.querySelectorAll(`[data-person-days][aria-label="Ticket person ${n} days"] input`)].map(i => i.checked);
const refusal = () => text([...modal().querySelectorAll('.alert-error, .alert-danger')].at(-1));
// A missing element is compared as short text: a failed comparison of a page element prints the whole page.
const none = (el, message) => assert.equal(el?.outerHTML.slice(0, 160) ?? null, null, message);

/** New Invoice for Customer One at the van, with an event ticket line. */
async function newTicket(option) {
  await open();
  await d.click(d.button('New Invoice'));
  const selects = () => [...modal().querySelectorAll('select')];
  await d.setValue(selects().find(s => [...s.options].some(o => o.value === 'st-van')), 'st-van');
  await d.click([...modal().querySelectorAll('button')].find(b => b.textContent.startsWith('Search name, ID, phone')));
  await wait(260);
  await d.click([...modal().querySelectorAll('div')].find(x => x.children.length === 0 && x.textContent === 'Customer One'));
  await d.tick();
  await d.setValue(selects().find(s => [...s.options].some(o => o.value === 'event_ticket')), 'event_ticket');
  if (option) await choose(option);
}
/** Chooses a ticket by what its row starts with. */
async function choose(option) {
  const line = modal().querySelector('.invoice-editor-line');
  await d.click([...line.querySelectorAll('button')][0]);
  const row = [...line.querySelectorAll('div')].find(x => x.children.length === 0 && x.textContent.startsWith(`🎟 ${option}`));
  assert.ok(row, `${option} is offered`);
  await d.click(row);
}
const STANDARD = 'Preview January Class — Standard', UPGRADE = 'Preview January Class — VIP upgrade', VIP = 'Preview January Class — 3 Days', OLD = 'Preview Birthday — 1 Day';
const create = () => d.click(d.button('Create Invoice'));
// A new line's saved id is sent as null, on every kind of line.
const sold = () => last('create_invoice_with_details')?.args.p_items.map(({ invoice_item_id, ...l }) => { assert.equal(invoice_item_id, null); return l; });

// ── Standard ───────────────────────────────────────────────────────────────
test('Standard: every person has days of their own and a phone, and what is sent is what was ticked', async () => {
  await newTicket(STANDARD);
  assert.equal(person(1, 'name').value, 'Customer One', 'the invoice\'s customer comes first, as on any ticket');
  assert.equal(person(1, 'phone').value, '+65 9123 0001');
  assert.deepEqual(ticked(1), [false, false, false], 'no day is taken for granted');
  assert.match(text(modal().querySelector('[data-entry-note]')), /^Once per person, for any or all of the 3 days\. Tick the days each person comes; they can be changed later on the event's Guests page, at no charge\. No discount on this ticket; to let someone in free, choose FOC as the discount, with a reason\. FOC is for everyone on the line\.$/);
  assert.equal(person(1, 'phone').placeholder, 'Phone');

  await create();
  assert.match(refusal(), /"Preview January Class — Standard": tick the day\(s\) Customer One is coming\./);
  assert.equal(calls('create_invoice_with_details').length, 0);

  await d.toggle(day(1, 'Sat, 2 Jan'));
  none(modal().querySelector('.alert-warning'), 'Saturday has room');
  await d.toggle(day(1, 'Mon, 4 Jan'));
  assert.match(text(modal().querySelector('.alert-warning')), /Over capacity: Mon, 4 Jan \(6 of 5\)\. You can still sell the ticket\./, 'only the day they come counts');

  await d.click(d.button('+ Add person', modal()));
  assert.deepEqual(ticked(2), [true, false, true], 'the next person starts with the days of the one before');
  await d.setValue(person(2, 'name'), 'Guest Friend');
  await create();
  assert.match(refusal(), /give a phone number for Guest Friend \(a family can share one\)\./);
  await d.setValue(person(2, 'phone'), ' +65 9123 0055 ');
  await d.toggle(day(2, 'Mon, 4 Jan'));
  await create();
  assert.deepEqual(sold(), [{
    kind: 'event_ticket', event_ticket_option_id: 'eo-std', quantity: 2, event_days: ALL,
    attendees: [
      { name: 'Customer One', phone: '+65 9123 0001', customer_id: 'c-1', days: ['2027-01-02', '2027-01-04'] },
      { name: 'Guest Friend', phone: '+65 9123 0055', customer_id: null, days: ['2027-01-02'] }],
  }], 'one line, two people, each with their days, and no discount, FOC or price');
});

test('Standard has one price and takes no VIP place', async () => {
  await newTicket(VIP);
  const discount = () => field('Line 1 discount');
  assert.ok(discount(), 'the full VIP ticket keeps the discounts it had');
  await d.setValue(discount(), 'foc');
  assert.ok(field('Line 1 free quantity'), 'and FOC, for an Owner');
  assert.match(text(modal()), /VIP places/i, 'it takes a VIP place');
  await d.setValue(discount(), 'percentage');
  await choose(STANDARD);
  assert.deepEqual([...discount().options].map(o => o.value), ['', 'foc'], 'Standard takes FOC and no other discount');
  assert.equal(discount().value, '', 'the discount it had is gone');
  none(field('Line 1 discount percent'));
  assert.equal(/VIP places/i.test(text(modal().querySelector('.invoice-choice-group'))), false, 'no VIP place');
  await d.toggle(day(1, 'Sun, 3 Jan'));
  await create();
  const [line] = sold();
  assert.equal(line.event_ticket_option_id, 'eo-std');
  assert.deepEqual(Object.keys(line).sort(), ['attendees', 'event_days', 'event_ticket_option_id', 'kind', 'quantity'], 'nothing about a discount is sent');
});

// ── let in free ────────────────────────────────────────────────────────────
const freeOptions = () => [...field('Line 1 free quantity').options].map(o => o.textContent);
test('a Standard ticket given free: with a reason, for everyone on its line, and nothing to pay', async () => {
  await newTicket(STANDARD);
  await d.toggle(day(1, 'Sun, 3 Jan'));
  await d.setValue(field('Line 1 discount'), 'foc');
  assert.deepEqual(freeOptions(), ['All 1 free']);
  await create();
  assert.match(refusal(), /Line 1: Give the FOC reason\./);
  assert.equal(calls('create_invoice_with_details').length, 0);
  await d.setValue(field('Line 1 FOC note'), 'Guests of the speaker');
  await d.click(d.button('+ Add person', modal()));
  await d.setValue(person(2, 'name'), 'Guest Friend');
  await d.setValue(person(2, 'phone'), '+65 9123 0055');
  assert.deepEqual(freeOptions(), ['All 2 free'], 'someone added to the line is free too, and one of two is not offered');
  assert.match(text(modal()), /free S\$20\.00/);
  await create();
  const [line] = sold();
  assert.deepEqual([line.event_ticket_option_id, line.quantity, line.foc_quantity, line.foc_reason], ['eo-std', 2, 2, 'Guests of the speaker']);
  assert.equal('unit_price' in line || 'line_discount_type' in line, false, 'no price and no other discount goes with it');
  assert.deepEqual(line.attendees.map(a => a.days), [['2027-01-03'], ['2027-01-03']]);

  await newTicket(STANDARD);
  await d.setValue(field('Line 1 discount'), 'foc');
  await d.click(d.button('+ Add person', modal()));
  await d.click(modal().querySelectorAll('[title="Remove this person"]')[1]);
  assert.deepEqual(freeOptions(), ['All 1 free'], 'and one taken off is not counted');
});

test('FOC follows the ticket chosen: all of a Standard line, and never an upgrade', async () => {
  await newTicket(VIP);
  await d.click(d.button('+ Add person', modal()));
  await d.setValue(field('Line 1 discount'), 'foc');
  await d.setValue(field('Line 1 free quantity'), '1');
  await choose(STANDARD);
  assert.deepEqual([field('Line 1 discount').value, field('Line 1 free quantity').value, ...freeOptions()], ['foc', '2', 'All 2 free'], 'one of two VIP tickets free becomes both Standard ones');
  await choose(UPGRADE);
  none(field('Line 1 discount'), 'an upgrade is never free');
  await d.tick();
  await d.click(modal().querySelector('[data-standard-guest="g-s4"]'));
  await create();
  assert.deepEqual(Object.keys(sold()[0]).sort(), ['attendees', 'event_days', 'event_ticket_option_id', 'kind', 'quantity']);
});

test('another name typed over the customer\'s does not take the customer\'s record with it', async () => {
  await newTicket(STANDARD);
  await d.setValue(person(1, 'name'), 'Guest Cousin');
  await d.toggle(day(1, 'Sun, 3 Jan'));
  await create();
  assert.deepEqual(sold()[0].attendees, [{ name: 'Guest Cousin', phone: '+65 9123 0001', customer_id: null, days: ['2027-01-03'] }]);
});

// ── VIP upgrade ────────────────────────────────────────────────────────────
test('VIP upgrade: the person is chosen from the Standard tickets, and one that cannot be says why', async () => {
  await newTicket(UPGRADE);
  await d.tick();
  assert.deepEqual(last('event_standard_guests').args, { p_event_id: 'ev-2', p_customer_id: 'c-1', p_search: null });
  none(person(1, 'name'), 'no name is typed');
  none(field('Line 1 discount'), 'no discount on the upgrade');
  assert.equal(text(modal().querySelector('[data-entry-note]')), 'VIP on all 3 days, for someone whose Standard ticket is paid. No discount on this ticket.');
  await create();
  assert.match(refusal(), /"Preview January Class — VIP upgrade": choose who is upgraded to VIP\./);
  const row = id => modal().querySelector(`[data-standard-guest="${id}"]`);
  assert.equal(row('g-s3').disabled, true);
  assert.match(text(row('g-s3')), /Guest Owing.*is not paid in full yet\. Take that payment first, then sell the VIP upgrade\./);
  await d.click(row('g-s3'));
  none(modal().querySelector('[data-upgrade-person]'), 'someone who cannot be upgraded is not added');

  await d.setValue(field('Find a Standard guest'), '9104');
  await wait(330);
  assert.equal(last('event_standard_guests').args.p_search, '9104', 'found by name, phone or invoice number');
  none(row('g-s5'), 'only what matches is listed');
  await d.click(row('g-s4'));
  assert.match(text(modal().querySelector('[data-upgrade-person]')), /Guest Paid · \+65 9123 0014 · Standard INV-2026-9104/);
  await wait(330);
  none(row('g-s4'), 'and is not offered twice');
  assert.match(text(modal()), /VIP places/i, 'an upgrade takes a VIP place');
  await create();
  assert.deepEqual(sold(), [{
    kind: 'event_ticket', event_ticket_option_id: 'eo-up', quantity: 1, event_days: ALL,
    attendees: [{ name: 'Guest Paid', phone: '+65 9123 0014', customer_id: null, upgrade_of: 'g-s4' }],
  }]);
});

test('changing between an upgrade and another ticket never mixes chosen and typed people', async () => {
  await newTicket(UPGRADE);
  await d.tick();
  await d.click(modal().querySelector('[data-standard-guest="g-s4"]'));
  await choose(STANDARD);
  assert.equal(person(1, 'name').value, 'Customer One', 'back to the invoice\'s customer');
  none(person(2, 'name'));
  await choose(UPGRADE);
  none(modal().querySelector('[data-upgrade-person]'), 'and nobody is upgraded until chosen');
});

// ── the full VIP ticket, and every other event ─────────────────────────────
test('the full VIP ticket is sold as before, with a word about the upgrade', async () => {
  await newTicket(VIP);
  assert.match(text(modal().querySelector('[data-entry-note="vip"]')), /^Covers Sat, 2 Jan and Sun, 3 Jan and Mon, 4 Jan\. For someone with a paid Standard ticket, choose the VIP upgrade instead\. Someone let in free \(FOC\) pays this full price\.$/);
  assert.equal(document.querySelectorAll('[data-person-days]').length, 0, 'VIP covers every day');
  await create();
  assert.deepEqual(sold(), [{
    kind: 'event_ticket', event_ticket_option_id: 'eo-vip', quantity: 1, event_days: ALL,
    attendees: [{ name: 'Customer One', phone: '+65 9123 0001', customer_id: 'c-1' }],
  }]);
});

test('another event\'s ticket is untouched: its days for everyone, the phone optional, the discounts, the customer kept', async () => {
  await newTicket(OLD);
  none(modal().querySelector('[data-person-days]'));
  none(modal().querySelector('[data-upgrade-guests]'));
  assert.equal(person(1, 'phone').placeholder, 'Phone (optional)');
  assert.ok(field('Line 1 discount'));
  await d.toggle([...modal().querySelectorAll('.invoice-choice-group input[type=checkbox]')][1]);
  await d.setValue(person(1, 'name'), 'Guest Cousin');
  await d.setValue(person(1, 'phone'), '');
  await create();
  assert.deepEqual(sold(), [{
    kind: 'event_ticket', event_ticket_option_id: 'eo-1', quantity: 1, event_days: ['2026-10-20'],
    attendees: [{ name: 'Guest Cousin', phone: null, customer_id: 'c-1' }],
  }]);
});

// ── an invoice already made ────────────────────────────────────────────────
async function openInvoice(no) {
  await open();
  const row = [...document.querySelectorAll('tr')].find(r => r.textContent.includes(no));
  assert.ok(row, `${no} is listed`);
  await d.click([...row.querySelectorAll('button')].find(b => b.textContent.trim() === 'View') ?? row);
  await d.tick();
}
const edit = async () => { await d.click([...modal().querySelectorAll('button')].find(b => ['Edit Invoice', 'Edit', 'Correct Invoice'].includes(b.textContent.trim()))); await d.tick(); };
const review = async () => { await d.click(d.button('Review Changes')); await d.tick(); return last('preview_invoice_correction')?.args.p_header.items; };

test('a Standard invoice shows each person with their own days, and is made free as a whole; an upgrade never is', async () => {
  await openInvoice('INV-2026-9101');
  assert.match(text(modal()), /For: Customer One \(Sat, 2 Jan, Sun, 3 Jan\), Customer Two \(Mon, 4 Jan\)/);
  assert.equal(/Days: /.test(text(modal())), false, 'not one set of days for all of them');
  const foc = () => [...modal().querySelectorAll('button')].find(b => b.textContent.trim() === 'Make FOC');
  const free = () => [...modal().querySelectorAll('option')].map(o => o.textContent).filter(t => /free|full FOC/.test(t));
  await d.click(foc());
  assert.deepEqual(free(), ['All 2 (full FOC)'], 'not one of the two');
  assert.match(text(modal().querySelector('[data-foc-whole-line]')), /^A Standard ticket is free for everyone on its line\. Someone who pays goes on a line of their own first, with Edit Invoice\.$/);
  await d.setValue(modal().querySelector('#foc-note'), 'Guests of the speaker');
  await d.click(d.button('Apply FOC'));
  assert.deepEqual(last('apply_line_foc').args, { p_invoice_item_id: 'ii-std', p_foc_quantity: 2, p_reason_id: null, p_reason_text: 'Guests of the speaker' });
  await openInvoice('INV-2026-9102');
  none(foc(), 'an upgrade');
  await openInvoice('INV-2026-9001');
  await d.click(foc());
  assert.deepEqual(free(), ['1 free', 'All 2 (full FOC)'], 'another event\'s ticket as before');
  none(modal().querySelector('[data-foc-whole-line]'));
});

test('correcting it sends a person\'s days only when they were changed, and leaves someone who is VIP by now', async () => {
  await openInvoice('INV-2026-9101');
  await edit();
  assert.deepEqual(ticked(1), [true, true, false]);
  assert.equal(person(2, 'name').disabled, true);
  assert.equal(person(2, 'phone').disabled, true);
  assert.match(text(modal().querySelector('[data-person-vip]')), /VIP now, by the upgrade on INV-2026-9102\. Change that invoice first\./);
  assert.deepEqual([...modal().querySelectorAll('[title="Remove this person"]')].map(b => b.disabled), [false, true]);
  none(field('Line 1 unit price'), 'one price');
  assert.deepEqual([...field('Line 1 discount').options].map(o => o.value), ['', 'foc']);
  const one = { guest_id: 'g-s1', name: 'Customer One', phone: '+65 9123 0001', customer_id: 'c-1' };
  const two = { guest_id: 'g-s2', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2' };
  assert.deepEqual((await review())[0].attendees, [one, two], 'nothing about days: those on the guest list stand');

  await openInvoice('INV-2026-9101');
  await edit();
  await d.toggle(day(1, 'Sun, 3 Jan'));
  await d.toggle(day(1, 'Mon, 4 Jan'));
  assert.deepEqual((await review())[0].attendees, [{ ...one, days: ['2027-01-02', '2027-01-04'] }, two]);
});

test('correcting a free Standard ticket: it stays free for everyone on it, or for nobody', async () => {
  await openInvoice('INV-2026-9106');
  assert.match(text(modal()), /FOC — free S\$20\.00 · Guests of the speaker/);
  assert.ok(d.button('Remove FOC'));
  await edit();
  assert.equal(field('Line 1 discount').value, 'foc');
  assert.deepEqual((await review())[0].foc_quantity, 2, 'sent back as it is');
  await openInvoice('INV-2026-9106');
  await edit();
  await d.click(d.button('+ Add person', modal()));
  await d.setValue(person(3, 'name'), 'Guest Freest');
  await d.setValue(person(3, 'phone'), '+65 9123 0023');
  const [line] = await review();
  assert.deepEqual([line.quantity, line.foc_quantity, line.foc_reason], [3, 3, 'Guests of the speaker'], 'someone added comes in free too');
  await openInvoice('INV-2026-9106');
  await edit();
  await d.setValue(field('Line 1 discount'), '');
  const [paid] = await review();
  assert.equal(paid.foc_quantity ?? 0, 0, 'or it is taken off, and all of them pay');
});

test('correcting an upgrade keeps who it is for', async () => {
  await openInvoice('INV-2026-9102');
  await edit();
  assert.match(text(modal().querySelector('[data-upgrade-person]')), /1\. ?Customer Two · \+65 9123 0002/);
  const [line] = await review();
  assert.deepEqual(line.attendees, [{ guest_id: 'g-v2', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', upgrade_of: 'g-s2' }]);
});

// ── staff without access to the event ──────────────────────────────────────
const DENIED = 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.';
const offered = () => [...modal().querySelector('.invoice-editor-line').querySelectorAll('div')]
  .filter(x => x.children.length === 0 && x.textContent.startsWith('🎟 Preview January Class')).map(x => x.textContent.split(' — ')[1].replace(' (VIP)', ''));
const openTickets = async () => d.click(modal().querySelector('.invoice-editor-line').querySelector('button'));
/** Runs as staff of a store that is not the class's. */
const outside = async fn => { window.__noEventAccess = true; try { await fn(); } finally { window.__noEventAccess = false; } };

test('the upgrade is offered to staff with access to the event, and to nobody else', async () => {
  await newTicket(null);
  await openTickets();
  assert.deepEqual(offered().sort(), ['3 Days', 'Standard', 'VIP upgrade']);
  await outside(async () => {
    await newTicket(null);
    await openTickets();
    assert.deepEqual(offered().sort(), ['3 Days', 'Standard'], 'the other two are still sold there');
    await newTicket(VIP);
    assert.match(text(modal().querySelector('[data-entry-note="vip"]')), /Mon, 4 Jan\. Someone with a Standard ticket is made VIP by staff with access to this event\.$/);
    assert.equal(calls('event_standard_guests').length, 0, 'and no Standard guest is asked for');
    await choose(STANDARD);
    await d.toggle(day(1, 'Sun, 3 Jan'));
    await create();
    assert.equal(sold()[0].event_ticket_option_id, 'eo-std', 'a Standard ticket is sold there as before');
  });
});

test('a page still showing the upgrade after their access went: nobody is named, and the refusal says who can', async () => {
  await newTicket(null);
  await outside(async () => {
    await choose(UPGRADE);
    await d.tick();
    assert.equal(text(modal().querySelector('[data-upgrade-denied]')), DENIED);
    none(field('Find a Standard guest'), 'nothing to search in');
    none(modal().querySelector('[data-standard-guest]'), 'and nobody is listed');
    assert.equal(/Guest Paid|Guest Owing|Could not load|Choose who is upgraded/.test(text(modal())), false);
    await create();
    assert.equal(calls('create_invoice_with_details').length, 0, 'there is nobody to sell it to');
  });
  await newTicket(UPGRADE);
  await d.tick();
  await d.click(modal().querySelector('[data-standard-guest="g-s4"]'));
  await outside(async () => {
    await create();
    assert.equal(refusal(), `⚠${DENIED}`, 'someone chosen before that: the database refuses, in the same words');
    assert.match(text(modal().querySelector('[data-upgrade-person]')), /Guest Paid/, 'and the form stays as it was');
  });
});

test('an upgrade on their own store\'s invoice: shown, not changed there, and sent back as it is', async () => {
  await outside(async () => {
    await openInvoice('INV-2026-9102');
    await edit();
    assert.match(text(modal().querySelector('[data-upgrade-person]')), /1\. ?Customer Two · \+65 9123 0002/);
    assert.equal(text(modal().querySelector('[data-upgrade-denied]')), DENIED);
    none(field('Find a Standard guest'));
    none(field('Remove Customer Two'));
    const [line] = await review();
    assert.equal(line.event_ticket_option_id, 'eo-up', 'the rest of the invoice can still be corrected');
    assert.deepEqual(line.attendees, [{ guest_id: 'g-v2', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', upgrade_of: 'g-s2' }]);
  });
  await openInvoice('INV-2026-9102');
  await edit();
  none(modal().querySelector('[data-upgrade-denied]'), 'with access: the list to choose from');
  assert.ok(field('Find a Standard guest') && field('Remove Customer Two'));
});

// ── the small rules ────────────────────────────────────────────────────────
test('whose customer record a name is', () => {
  const fits = (name, linked_as) => mod.linkStands({ name, customer_id: 'c', linked_as });
  for (const [name, was] of [['Ann Lim', 'Ann Lim'], ['Lim Mei Ann', 'Ann Lim'], ['ann  lim', 'Ann Lim'], ['Anne Lim', 'Ann Lim'], ['Ann', 'Ann Lim'], ['Ann Lim', undefined]]) {
    assert.equal(fits(name, was), true, `${name} is ${was}`);
  }
  for (const [name, was] of [['Ben Lim', 'Ann Lim'], ['Ben', 'Ann Lim'], ['', 'Ann Lim'], ['Jo Tan', 'Joe Lim']]) {
    assert.equal(fits(name, was), false, `${name} is not ${was}`);
  }
  assert.equal(mod.linkStands({ name: 'Ann Lim' }), false, 'no record at all');
});

test('a ticket of an event without paid entry is neither asked for more nor sent anything more', () => {
  const p = { name: 'Ann Lim', customer_id: 'c', linked_as: 'Someone Else', days: ['2027-01-02'], upgrade_of: 'x' };
  assert.deepEqual(mod.entryPerson(p, null), {});
  assert.deepEqual(mod.entryPerson(p, undefined), {});
  assert.equal(mod.entryLineProblem(null, [{ name: 'Ann Lim' }]), null);
  const people = [p];
  assert.equal(mod.peopleForTicket(people, null, undefined, () => ({ name: 'x' })), people);
  const saved = [{ guest_id: 'g', name: 'Ann Lim' }];
  assert.equal(mod.peopleForTicket(saved, 'standard', 'upgrade', () => ({ name: 'x' })), saved, 'a saved person is never dropped by changing the ticket');
});
