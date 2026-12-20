// Served by on Correct Invoice, when someone who served the invoice has left (562; the owner, 20 Dec 2026).
//
// The form sends everyone ticked, but had a chip only for people who can be chosen today. So someone who had left
// was sent without being shown, the database refused the save, and nobody could untick them. Now they have a ticked
// chip that says so. The database side is former-staff-served-by-562.sql.
//
// The real page in jsdom, opened and saved as a person would. Every person is invented.
// Run: node --test scripts/invoices/tests/former-staff-served-by-562.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';

const dom = setupDom();
const mod = await bundle(`
  import React from 'react';
  export { default as InvoicesPage } from './src/pages/InvoicesPage';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { stubAuth: true });
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

const at = '2026-09-01T01:00:00Z';
const live = { is_active: true, deleted_at: null };
const PEOPLE = [
  { id: 'owner', full_name: 'Olive Owner', role: 'owner', ...live },
  { id: 'ann', full_name: 'Ann Staff', role: 'staff', ...live },
  { id: 'bo', full_name: 'Bo Manager', role: 'manager', ...live },
  { id: 'lee', full_name: 'Lee Moved', role: 'admin', ...live },
  { id: 'kim', full_name: 'Kim Left', role: 'staff', is_active: false, deleted_at: null },
];
const invoice = (id, over = {}) => ({ id, invoice_no: id.toUpperCase(), store_id: 'store', customer_id: 'cust', status: 'paid', subtotal: 100, total_amount: 100,
  paid_amount: 100, paid_at: at, discount_total: 0, manual_discount: 0, edit_count: 0, created_by: 'owner', created_at: at, business_date: '2026-09-01', deleted_at: null, ...over });
const SERVED = { 'inv-left': ['ann', 'kim', 'lee'], 'inv-here': ['ann'], 'inv-unpaid': ['kim'] };
const tables = () => ({
  invoices: [invoice('inv-left'), invoice('inv-here'), invoice('inv-unpaid', { status: 'unpaid', paid_amount: 0, paid_at: null })],
  invoice_items: Object.keys(SERVED).map(id => ({ id: `line-${id}`, invoice_id: id, line_kind: 'product', product_id: 'socks', quantity: 1, unit_price: 100, line_total: 100, foc_quantity: 0 })),
  invoice_payments: ['inv-left', 'inv-here'].map(id => ({ id: `pay-${id}`, invoice_id: id, payment_method_id: 'cash', amount: 100, created_at: at, entry_kind: 'receipt' })),
  invoice_service_staff: Object.entries(SERVED).flatMap(([invoice_id, staff]) => staff.map(staff_id => ({ invoice_id, staff_id }))),
  profiles: PEOPLE,
  stores: [{ id: 'store', name: 'Made-up Store', code: 'MU', ...live }],
  customers: [{ id: 'cust', full_name: 'Made Up', phone: '+61255504562', ...live }],
  payment_methods: [{ id: 'cash', name: 'Made-up Cash', ...live }],
  products: [{ id: 'socks', name: 'Made-up Socks', sku: 'SOCK', product_type: 'own', ...live }],
  store_product_prices: [{ store_id: 'store', product_id: 'socks', selling_price: 100, member_price: 100, non_member_price: 100, availability: 'available', ...live }],
  store_inventory: [{ store_id: 'store', product_id: 'socks', current_qty: 9 }],
});

/** The page, signed in as `role`. Reads answer their table's rows (equality filters applied); `missing` tables cannot be read. */
async function open(role = 'owner', { missing = [] } = {}) {
  const data = tables(), calls = [];
  const thenable = answer => { const q = new Proxy({}, { get: (_, k) => k === 'then' ? (ok, no) => Promise.resolve(answer()).then(ok, no) : () => q }); return q; };
  const rpc = {
    invoice_list_page: () => ({ rows: data.invoices.map(i => ({ ...i, customer_name: 'Made Up' })), total: 3, pages: 1, summary: { matching: 3, total_amount: 300, outstanding: 100, paid: 200 } }),
    invoice_financial_position: a => { const i = data.invoices.find(x => x.id === a.p_invoice_id); return { total: 100, net_received: i.paid_amount, outstanding: 100 - i.paid_amount, refund_due: 0, refunded: 0, status: i.status }; },
    // As 354 and 540 answer it: everyone on the list, whatever their login is now.
    invoice_display_names: a => ({ service_staff: SERVED[a.p_invoice_id].map(id => ({ id, name: PEOPLE.find(p => p.id === id).full_name, work_phone: null })) }),
    invoice_effective_affiliate: () => ({ found: true, has_affiliate: false }),
    preview_invoice_correction: a => ({ invoice_no: a.p_invoice_id, status: 'paid', effects: [], needs_review: [], blocking: false }),
    correct_invoice: () => ({ success: true }),
    staff_may_correct_invoice: () => true,
    my_assigned_stores: () => role === 'staff' ? [{ store_id: 'store', store_name: 'Made-up Store', is_default: true }] : [],
    my_assigned_store_id: () => role === 'staff' ? 'store' : null,
  };
  globalThis.__supabase = {
    from: table => {
      const eq = []; let one = false;
      const rows = () => (data[table] ?? []).filter(r => eq.every(([c, v]) => (r[c] ?? null) === v));
      const q = new Proxy({}, { get(_, k) {
        if (k === 'then') return (ok, no) => Promise.resolve(missing.includes(table) ? { data: null, error: { message: 'Failed to fetch' } }
          : { data: structuredClone(one ? rows()[0] ?? null : rows()), error: null, count: rows().length }).then(ok, no);
        if (k === 'eq' || k === 'is') return (c, v) => { eq.push([c, v]); return q; };
        if (k === 'single' || k === 'maybeSingle') return () => { one = true; return q; };
        return () => q;
      } });
      return q;
    },
    rpc: (name, args) => { calls.push({ name, args }); return thenable(() => ({ data: structuredClone(rpc[name]?.(args) ?? null), error: null })); },
    channel: () => { const c = { on: () => c, subscribe: () => c }; return c; },
    removeChannel: async () => {},
  };
  const me = { ...PEOPLE[0], role, id: role === 'owner' ? 'owner' : 'ann' };
  globalThis.__auth = { profile: me, assignments: [], session: null, user: { id: me.id } };
  await d.mount(mod.React.createElement(mod.MemoryRouter, null, mod.React.createElement(mod.InvoicesPage)));
  await d.tick();
  return calls;
}
const button = label => [...document.querySelectorAll('button')].filter(b => b.textContent.trim() === label && !b.disabled).pop();
const press = async label => { assert.ok(button(label), `there is a button "${label}" to press`); await d.click(button(label)); await d.tick(); };
async function correct(no, label = 'Correct Invoice') {
  const row = [...document.querySelectorAll('tr')].find(r => r.textContent.includes(no) && r.querySelector('button'));
  assert.ok(row, `${no} is in the list`);
  await d.click([...row.querySelectorAll('button')].find(b => b.textContent.trim() === 'View'));
  await d.tick();
  await press(label);
}
const servedBy = () => [...document.querySelectorAll('.modal label')].find(l => l.textContent.startsWith('Served by')).parentElement;
const chips = () => [...servedBy().querySelectorAll('button')].map(b => b.textContent);
const GONE = 'Once you save without Kim Left, they cannot be added to this invoice again.';
/** Saves as the form asks for it, and returns the people the page sent. */
async function save(calls, paid = true) {
  await press('Review Changes');
  await press('Save the correction');
  if (paid) {
    await d.setValue(document.querySelector('[placeholder="e.g. Wrong quantity keyed at the till"]'), 'Made-up reason');
    await press('Save correction');
  }
  const sent = calls.filter(c => c.name === 'correct_invoice');
  assert.equal(sent.length, 1, 'saved once');
  return sent[0].args.p_header.service_staff;
}

test('someone who left has a ticked chip that says so, and so has someone whose role changed', async () => {
  const calls = await open();
  await correct('INV-LEFT');
  assert.deepEqual(chips(), ['Olive Owner', '✓ Ann Staff', 'Bo Manager', '✓ Kim Left (former staff)', '✓ Lee Moved (now Admin)']);
  assert.ok(!servedBy().textContent.includes('Once you save without'), 'nothing to warn about');
  assert.deepEqual(await save(calls), ['ann', 'kim', 'lee'], 'left alone, everyone is sent');
  const summary = calls.find(c => c.name === 'preview_invoice_correction');
  assert.deepEqual(summary.args.p_header.service_staff, ['ann', 'kim', 'lee'], 'to the summary too');
});

test('they can be unticked, which says it is for good, and ticked again until it is saved', async () => {
  const calls = await open();
  await correct('INV-LEFT');
  await press('✓ Kim Left (former staff)');
  assert.deepEqual(chips(), ['Olive Owner', '✓ Ann Staff', 'Bo Manager', 'Kim Left (former staff)', '✓ Lee Moved (now Admin)'], 'the chip stays');
  assert.ok(servedBy().textContent.includes(GONE));
  await press('Kim Left (former staff)');
  assert.ok(chips().includes('✓ Kim Left (former staff)'), 'back');
  assert.ok(!servedBy().textContent.includes('Once you save without'));
  await press('✓ Kim Left (former staff)');
  await press('✓ Lee Moved (now Admin)');
  assert.ok(servedBy().textContent.includes('Once you save without Kim Left and Lee Moved, they cannot be added to this invoice again.'));
  await press('Bo Manager');
  assert.deepEqual(await save(calls), ['ann', 'bo'], 'sent without them, and with the one added');
});

test('an unpaid invoice, and staff of the store, have the same chips', async () => {
  const calls = await open('staff');
  await correct('INV-UNPAID', 'Edit Invoice');
  assert.deepEqual(chips(), ['Olive Owner', 'Ann Staff', 'Bo Manager', '✓ Kim Left (former staff)']);
  assert.deepEqual(await save(calls, false), ['kim']);
  await open('staff');
  await correct('INV-LEFT');
  assert.ok(chips().includes('✓ Kim Left (former staff)'));
});

test('an invoice nobody has left, and a new one, offer only people who are here', async () => {
  await open();
  await correct('INV-HERE');
  assert.deepEqual(chips(), ['Olive Owner', '✓ Ann Staff', 'Bo Manager']);
  // A new invoice opened after a correction that had someone who left.
  await open();
  await correct('INV-LEFT');
  assert.equal(chips().length, 5);
  await d.click([...document.querySelectorAll('.modal-header button, .modal button')].find(b => b.getAttribute('aria-label') === 'Close' || b.textContent.trim() === 'Cancel'));
  await d.tick();
  await press('New Invoice');
  await d.setValue([...document.querySelectorAll('.modal select')].find(s => [...s.options].some(o => o.value === 'store')), 'store');
  await d.tick();
  assert.deepEqual(chips(), ['Olive Owner', 'Ann Staff', 'Bo Manager']);
});

test('when the staff list could not be read, nobody is called former staff', async () => {
  const calls = await open('owner', { missing: ['profiles'] });
  await correct('INV-LEFT');
  assert.deepEqual(chips(), []);
  assert.ok(!servedBy().textContent.includes('former staff'));
  assert.deepEqual(await save(calls), ['ann', 'kim', 'lee'], 'and everyone is still sent');
});
