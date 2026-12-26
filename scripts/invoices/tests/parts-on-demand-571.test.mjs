// The Invoices page fetches two files only when they are likely to be needed
// (571): what draws a copy as a PDF or a picture, once an invoice is open, and
// the Add a customer window with its phone field, once the page is. A button
// pressed before its file is here waits for it; a file that cannot be had is said
// there, and the invoice being written stays.
//
// The Add a customer window is there from the press, over the form, so nothing
// behind it can be pressed while its file is on its way. It goes with the form or
// the row it was opened for: never over another invoice, never into another row.
//
//   node --test scripts/invoices/tests/parts-on-demand-571.test.mjs
import { test, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { invoicesPage } from '../made-up-invoices.mjs';
import { bundle, driver, fakeSupabase } from '../../ui/page-harness.mjs';
import { partsThroughTheTest } from '../../ui/parts.mjs';

const parts = partsThroughTheTest();
const saved = globalThis.__saved = [];
const copies = { name: 'copies', setup(b) {
  b.onResolve({ filter: /\/copyFiles$/ }, () => ({ path: 'copies', namespace: 'made up' }));
  b.onLoad({ filter: /^copies$/, namespace: 'made up' }, () => ({ loader: 'js', contents: `
    export const documentPdfBlob = () => new Blob(['made up']);
    export const documentImageBlob = documentPdfBlob;
    export const downloadDocumentPdf = (pdf, name) => { globalThis.__saved.push(name); };
    export const creditBalanceShown = () => 'none';` }));
} };
let page, d, idle;
/** A browser that has just been opened: neither file is here, and nothing is remembered. */
beforeEach(async () => {
  if (page) { await d.unmount(); page.dom.window.close(); }
  parts.newPage();
  page = await invoicesPage([parts.plugin, copies]);
  d = page.d; idle = [];
  page.dom.window.requestIdleCallback = fn => idle.push(fn);
  page.dom.window.cancelIdleCallback = id => { idle[id - 1] = null; };
});
after(async () => { await d.unmount(); page.dom.window.close(); });
const tick = () => d.tick(3);
/** The browser has nothing else to do. */
const nowIdle = async () => { const due = idle; idle = []; due.forEach(fn => fn?.()); await tick(); };
// The page also writes to the console what it says on screen here.
for (const say of ['error', 'warn']) { const was = console[say]; console[say] = (...a) => { if (!/The invoice copy could not be saved|The send was not logged/.test(String(a[0]))) was(...a); }; }

const PART_NOT_LOADED = 'A part of the app could not be loaded. Check the connection, reload the page and try again.';
const NO_WINDOW = 'This window could not be loaded. Your invoice stays as it is. Try again, or add the customer on the Customers page in another tab and then pick them here.';
const WAITING = 'Add a customer✕Loading…';
const text = el => el.textContent.replace(/\s+/g, ' ').trim();
const top = () => [...document.querySelectorAll('[role="dialog"]')].at(-1) ?? null;
const seen = () => (top() ? text(top()) : 'no window');
const row = no => [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith(no));
const note = () => top().querySelector('[data-testid="invoice-internal-notes"]');
/** A window over the whole page is in front of it: a press cannot reach it. (The harness can, as a Tab and Enter could.) */
const covered = el => { const over = [...document.querySelectorAll('[data-modal-overlay], .quick-customer-backdrop')].at(-1); return !!over && !over.contains(el); };
const escape = async () => { await page.mod.act(async () => { document.dispatchEvent(new page.dom.window.KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true })); }); await tick(); };
const newInvoice = async db => { await d.click(d.button('New Invoice')); await db.settle(tick); await d.setValue(note(), 'keep me'); return top(); };

test('the list fetches no copies; what is not here yet is waited for, and what cannot be had is said', async () => {
  const db = await page.open(); await db.settle(tick);
  await nowIdle();
  assert.deepEqual(parts.asked.splice(0), ['QuickCustomerModal']);
  await d.click(d.button('View', row('INV-1')));
  await nowIdle();
  assert.deepEqual(parts.asked, [], 'not while the invoice itself is still on its way');
  await db.settle(tick);
  assert.deepEqual(parts.asked, [], 'nor before the browser is idle');
  const mend = parts.break('copyFiles');
  await nowIdle();
  assert.deepEqual(parts.asked, ['copyFiles', 'copyFiles again']);
  assert.ok(!seen().includes(PART_NOT_LOADED), 'nobody asked for a copy');

  await d.click(d.button('PDF', top())); await db.settle(tick);
  assert.ok(seen().includes(`Could not save (${PART_NOT_LOADED}).`), seen().slice(0, 600));
  const window = { closed: false, close() { this.closed = true; }, document: {}, location: {} };
  page.dom.window.open = () => window;
  await d.click(d.button('WhatsApp', top())); await db.settle(tick);
  assert.ok(seen().includes(`⚠${PART_NOT_LOADED}`));
  assert.equal(window.closed, true);
  assert.deepEqual(db.sent.filter(s => s.name === 'record_document_send').map(s => [s.args.p_channel, s.args.p_status, s.args.p_error]), [['whatsapp', 'failed', PART_NOT_LOADED]]);
  assert.deepEqual(saved, []);
  assert.deepEqual(parts.asked, ['copyFiles', 'copyFiles again', 'copyFiles again', 'copyFiles again'], 'every press reached the server');

  mend(); const here = parts.hold('copyFiles');
  await d.click(d.button('PDF', top())); await db.settle(tick);
  assert.deepEqual(saved, []);
  assert.ok(!seen().includes('Could not save'));
  here(); await tick();
  assert.deepEqual(saved, ['INV-1.pdf']);
  assert.ok(seen().includes('Saved without the credit balance — no room on the page.'), 'and what only the drawing knows is said');
  const asked = parts.asked.length;
  await d.click(d.button('PDF', top())); await db.settle(tick);
  assert.deepEqual([saved.length, parts.asked.length], [2, asked], 'fetched once');
});

test('Add a customer is fetched with the page, before a form is open: what goes from the server later takes nothing away', async () => {
  parts.asked.length = 0;
  // An Inventory Manager, who adds no customer, never fetches it.
  let db = await page.open({ role: 'inventory_manager' }); await db.settle(tick); await nowIdle();
  assert.deepEqual(parts.asked, []);

  db = await page.open({ role: 'staff' }); await nowIdle();
  assert.deepEqual(parts.asked, [], 'the page itself first');
  await db.settle(tick);
  assert.deepEqual(parts.asked, []);
  await nowIdle();
  assert.deepEqual(parts.asked, ['QuickCustomerModal']);
  parts.break('QuickCustomerModal');   // a new version of the app, or no connection
  const form = await newInvoice(db);
  await d.click(d.button('Add customer', form));
  assert.equal(document.querySelector('#qc-title').textContent.trim(), 'Add a customer');
  assert.equal(!!document.querySelector('.quick-customer input[type="tel"]'), true, 'with its phone field');
  await d.click(d.button('Close without saving'));
  assert.equal(note().value, 'keep me');
  assert.equal(parts.asked.length, 1);
});

test('pressed while its file is on its way: the window is there at once, over the form; closed, it does not come back by itself', async () => {
  const come = parts.hold('QuickCustomerModal');
  const db = await page.open(); await db.settle(tick); await nowIdle();
  const form = await newInvoice(db);
  await d.click(d.button('Add customer', form));
  assert.equal(seen(), WAITING);
  for (const name of ['Cancel', 'Create Invoice', 'Close', 'Add customer']) assert.equal(covered(d.button(name, form)), true, name);
  assert.equal(covered(d.button('Close', top())), false);
  await escape();
  assert.equal(top() === form, true, 'Escape closes that window only');
  assert.equal(note().value, 'keep me');
  await d.click(d.button('Add customer', form));
  assert.equal(seen(), WAITING);
  await d.click(d.button('Close', top()));
  assert.equal(top() === form, true);
  come(); await tick();
  assert.equal(top() === form, true, 'nobody waits for it any more');
  await d.click(d.button('Add customer', form));
  assert.equal(!!document.querySelector('#qc-title'), true);
  await d.click(d.button('Close without saving'));
  assert.equal(note().value, 'keep me');
});

/** As another tab of this browser says that these invoices changed. */
const changedElsewhere = async ids => {
  const tab = new BroadcastChannel('energia:invoices');
  tab.postMessage({ type: 'invoices-changed', ids, from: 'another tab' });
  await new Promise(r => setTimeout(r, 20)); tab.close(); await tick();
};
const edit = async (db, no) => { if (top()) await d.click(d.button('Close', top())); await d.click(d.button('View', row(no))); await db.settle(tick); await d.click(d.button('Edit Invoice', top())); await db.settle(tick); };
for (const [how, leave] of [
  ['closed', async form => { await d.click(d.button('Cancel', form)); assert.equal(seen(), 'no window'); }],
  ['begun again', async () => { await d.click(d.button('New Invoice')); assert.ok(seen().startsWith('New Invoice')); }],
  ['given up for the invoice as it is now', async (form, db) => {
    await changedElsewhere(['two']); await db.settle(tick);
    await d.click(d.button('Discard my entries and reopen', form)); await db.settle(tick);
    assert.ok(seen().startsWith('Invoice INV-2'));
  }],
]) {
  test(`a form ${how} takes its Add a customer window with it: it never opens over another invoice, nor sets its customer`, async () => {
    const come = parts.hold('QuickCustomerModal');
    const db = await page.open(); await db.settle(tick);
    if (how.startsWith('given up')) await edit(db, 'INV-2'); else await newInvoice(db);
    const form = top();
    await d.click(d.button('Add customer', form));
    assert.equal(seen(), WAITING);
    await leave(form, db);
    if (how === 'begun again') await d.click(d.button('Cancel', top()));
    await edit(db, 'INV-2');
    const other = seen();
    assert.ok(other.startsWith('Edit Invoice') && other.includes('Bram Made-Up'), other.slice(0, 300));
    come(); await tick();
    assert.equal(seen(), other, 'the next form is left alone');
    assert.equal(!!document.querySelector('#qc-title'), false);
    await d.click(d.button('Add customer', top()));
    assert.equal(!!document.querySelector('#qc-title'), true, 'and opens it at a press of its own');
  });
}

test('one that cannot be had says another way than a reload, and Try again asks the server each time; the invoice stays', async () => {
  const mend = parts.break('QuickCustomerModal'); parts.asked.length = 0;
  const db = await page.open(); await db.settle(tick); await nowIdle();
  assert.deepEqual(parts.asked, ['QuickCustomerModal', 'QuickCustomerModal again']);
  const form = await newInvoice(db);
  assert.equal(seen().includes('could not be loaded'), false, 'nothing is said before it is asked for');
  await d.click(d.button('Add customer', form));
  assert.equal(seen(), `Add a customer✕${NO_WINDOW}Try again`);
  assert.doesNotMatch(NO_WINDOW, /reload/i);
  await d.click(d.button('Try again', top()));
  assert.equal(seen(), `Add a customer✕${NO_WINDOW}Try again`);
  assert.deepEqual(parts.asked.slice(2), ['QuickCustomerModal again', 'QuickCustomerModal again']);
  await d.click(d.button('Close', top()));
  assert.equal(note().value, 'keep me');
  await d.click(d.button('Add customer', form));
  mend();
  await d.click(d.button('Try again', top()));
  assert.equal(!!document.querySelector('#qc-title'), true);
  await d.click(d.button('Close without saving'));
  assert.equal(note().value, 'keep me');
});

for (const [name, props, preview] of [
  ['PremiumBundleSplitPanel', { bundleId: 'made-up-bundle' }, { bundle_name: 'Made-up Bundle', free_voucher_total: 0, allowed_vouchers: [] }],
  ['CreditPackageSplitPanel', { creditPackageId: 'made-up-package' }, { package_name: 'Made-up Package', reward_voucher_total: 0 }],
]) {
  test(`${name}: the new customer goes to the person whose + was pressed, whoever is taken off meanwhile`, async () => {
    await d.unmount();
    const mod = await bundle(`
      export const opened = '${name}';
      import React from 'react';
      export { ${name} as Panel } from './src/components/${name}';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react';
      export { React };`, { stubAuth: true, plugins: [parts.plugin] });
    d = driver(mod, page.dom);
    globalThis.__auth = { profile: { id: 'ann', role: 'staff' } };
    const db = globalThis.__supabase = fakeSupabase({ tables: { customers: [{ id: 'new', full_name: 'Nia Made-Up', phone: null, email: null, notes: null }] }, rpc: {
      premium_bundle_benefit_preview: () => ({ found: true, customer_price: 600, paid_credit_total: 600, bonus_total: 60, ...preview }),
      credit_package_benefit_preview: () => ({ found: true, customer_price: 600, paid_credit_total: 600, bonus_total: 60, ...preview }),
      customer_match_candidates: () => ({ candidates: [], used: 0, remaining: 3 }),
      create_customer_quick: () => ({ customer_id: 'new', full_name: 'Nia Made-Up' }),
    } });
    const come = parts.hold('QuickCustomerModal');
    await d.mount(mod.React.createElement(mod.Panel, { storeId: 'orchard', serviceStaff: [], affiliateId: null, notes: null, onCreated() {}, onCancel() {}, ...props }));
    const people = () => [...document.querySelectorAll('tbody tr')];
    const paying = () => people().map(r => [r.querySelector('input[type="number"]').value, /Nia Made-Up/.test(r.textContent)]);
    const typed = async amounts => { for (const [i, amount] of amounts.entries()) await d.setValue(people()[i].querySelector('input[type="number"]'), amount); };
    await d.click(d.button('+ Add another person'));
    await typed(['100', '200', '300']);

    await d.click(d.button('+', people()[1]));
    assert.equal(seen(), WAITING);
    assert.equal(covered(d.button('×', people()[0])), true, 'nobody can be taken off with the mouse');
    await d.click(d.button('×', people()[0]));   // with the keyboard, then
    assert.deepEqual(paying(), [['200', false], ['300', false]]);
    assert.equal(seen(), WAITING);
    come(); await tick();
    const field = label => [...document.querySelectorAll('.quick-customer .qc-field')].find(l => l.textContent.startsWith(label)).querySelector('input');
    await d.setValue(field('First name'), 'Nia');
    await d.setValue(document.querySelector('#qc-phone'), '91418503');
    await d.click(d.button('Add customer', document.querySelector('.quick-customer')));
    assert.deepEqual(db.calls.filter(c => c.rpc === 'create_customer_quick').length, 1);
    assert.deepEqual(paying(), [['200', true], ['300', false]]);
    assert.equal(seen(), 'no window');

    // Taken off themselves: their window goes too. One after them: it stays.
    await d.click(d.button('+ Add another person')); await d.click(d.button('+ Add another person'));
    await typed(['200', '300', '400', '500']);
    await d.click(d.button('+', people()[2]));
    await d.click(d.button('×', people()[3]));
    assert.equal(!!document.querySelector('#qc-title'), true);
    await d.click(d.button('×', people()[2]));
    assert.deepEqual([paying(), !!document.querySelector('#qc-title')], [[['200', true], ['300', false]], false]);
  });
}
