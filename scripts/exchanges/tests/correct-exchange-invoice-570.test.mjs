// Correct Invoice on the invoice of an exchange (570; the Owner, 24 Dec 2026).
//
// Every save of one was refused: the page sends 0 for "no discount" and the invoice holds none. The database now takes both
// for the same, and refuses only what is the exchange's own: items, prices, discount and store. The form says so first: these
// are shown but locked, everything else can be corrected. The database side is correct-exchange-invoice-570.sql.
//
// The real page in jsdom, opened and saved as a person would. Every person is invented.
// Run: node --test scripts/exchanges/tests/correct-exchange-invoice-570.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';

const dom = setupDom();
const mod = await bundle(`
  import React from 'react';
  export { default as InvoicesPage } from './src/pages/InvoicesPage';
  export { exchangeInvoiceDates } from './src/components/invoices/ExchangeCorrection';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { stubAuth: true });
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

const live = { is_active: true, deleted_at: null };
const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(new Date());
const first = `${today.slice(0, 7)}-01`;
const at = '2026-09-25T04:00:00Z';   // an exchange of September, long past
const DATED = 'An exchange can be dated from the 1st of this month, and not before the original sale.';
const PAID = `${DATED} A payment keeps its own date, which the sales reports go by; if that is wrong too, change it under Payment.`;
const PEOPLE = [{ id: 'owner', full_name: 'Olive Owner', role: 'owner', ...live }, { id: 'ann', full_name: 'Ann Staff', role: 'staff', ...live }, { id: 'bo', full_name: 'Bo Manager', role: 'manager', ...live },
  { id: 'ada', full_name: 'Ada Admin', role: 'admin', ...live }, { id: 'ivy', full_name: 'Ivy Stock', role: 'inventory_manager', ...live }];
const invoice = (id, over = {}) => ({ id, invoice_no: id.toUpperCase(), store_id: 'store', customer_id: 'cust', status: 'paid', subtotal: 468, total_amount: 0, paid_amount: 0, paid_at: `${today}T01:00:00Z`,
  discount_total: 468, manual_discount: null, exchange_credit_total: 468, is_exchange: true, exchange_id: `ex-${id}`, locked_at: `${today}T01:00:00Z`, edit_count: 0, created_by: 'owner', created_at: `${today}T01:00:00Z`,
  business_date: today, notes: 'Exchange EXC-1 of invoice INV-1', deleted_at: null, ...over });
const INVOICES = [
  invoice('ex-even'),
  invoice('ex-off', { subtotal: 600, discount_total: 500, manual_discount: 32, manual_discount_reason: 'Regular customer', total_amount: 100, paid_amount: 100 }),
  invoice('ex-old', { created_at: at, business_date: '2026-09-25' }),
  invoice('ex-undated', { created_at: at, business_date: null }),
  invoice('sale', { is_exchange: false, exchange_id: null, exchange_credit_total: 0, subtotal: 468, discount_total: 0, manual_discount: 0, total_amount: 468, paid_amount: 468 }),
];
const line = i => ({ id: `line-${i.id}`, invoice_id: i.id, line_kind: 'product', product_id: 'corset', quantity: 1, unit_price: i.subtotal, line_total: i.subtotal, foc_quantity: 0,
  line_discount: i.is_exchange ? 468 : 0, line_discount_type: null, price_source: i.is_exchange ? 'exchange' : null });
const tables = () => ({
  invoices: structuredClone(INVOICES),
  invoice_items: INVOICES.map(line),
  invoice_payments: INVOICES.filter(i => i.paid_amount).map(i => ({ id: `pay-${i.id}`, invoice_id: i.id, payment_method_id: 'cash', amount: i.paid_amount, created_at: `${today}T01:00:00Z`, entry_kind: 'receipt' })),
  invoice_service_staff: INVOICES.map(i => ({ invoice_id: i.id, staff_id: 'ann' })),
  profiles: PEOPLE,
  stores: [{ id: 'store', name: 'Made-up Store', code: 'MU', ...live }, { id: 'other', name: 'Another Store', code: 'AN', ...live }],
  customers: [{ id: 'cust', full_name: 'Made Up', phone: '+61255504562', ...live }],
  payment_methods: [{ id: 'cash', name: 'Made-up Cash', ...live }],
  products: [{ id: 'corset', name: 'Made-up Corset', sku: 'CORS', product_type: 'own', ...live }],
  store_product_prices: [{ store_id: 'store', product_id: 'corset', selling_price: 468, member_price: 468, non_member_price: 468, availability: 'available', ...live }],
  store_inventory: [{ store_id: 'store', product_id: 'corset', current_qty: 9 }],
});

/** The page, signed in as `role`; `refuses` is what the database answers to a save. */
async function open(role = 'owner', refuses = null) {
  const data = tables(), calls = [], thenable = answer => { const q = new Proxy({}, { get: (_, k) => k === 'then' ? (ok, no) => Promise.resolve(answer()).then(ok, no) : () => q }); return q; };
  const rpc = {
    invoice_list_page: () => ({ rows: data.invoices.map(i => ({ ...i, customer_name: 'Made Up' })), total: data.invoices.length, pages: 1, summary: { matching: 5, total_amount: 568, outstanding: 0, paid: 568 } }),
    invoice_financial_position: a => { const i = data.invoices.find(x => x.id === a.p_invoice_id); return { total: i.total_amount, net_received: i.paid_amount, outstanding: 0, refund_due: 0, refunded: 0, status: i.status }; },
    invoice_display_names: () => ({ service_staff: [{ id: 'ann', name: 'Ann Staff', work_phone: null }] }),
    invoice_effective_affiliate: () => ({ found: true, has_affiliate: false }),
    exchange_invoice_details: a => a.p_invoice_id === 'sale' ? { found: false } : { found: true, exchange_no: 'EXC-1', original_invoice_no: 'INV-1', returned_items: [], replacement_items: [], net_topup: 0 },
    preview_invoice_correction: a => ({ invoice_no: a.p_invoice_id, status: 'paid', effects: [], needs_review: [], blocking: false }),
    correct_invoice: () => ({ success: true }),
  };
  globalThis.__supabase = {
    from: table => {
      const eq = []; let one = false;
      const rows = () => (data[table] ?? []).filter(r => eq.every(([c, v]) => (r[c] ?? null) === v));
      const q = new Proxy({}, { get(_, k) {
        if (k === 'then') return (ok, no) => Promise.resolve({ data: structuredClone(one ? rows()[0] ?? null : rows()), error: null, count: rows().length }).then(ok, no);
        if (k === 'eq' || k === 'is') return (c, v) => { eq.push([c, v]); return q; };
        if (k === 'single' || k === 'maybeSingle') return () => { one = true; return q; };
        return () => q;
      } });
      return q;
    },
    rpc: (name, args) => { calls.push({ name, args }); return thenable(() => name === 'correct_invoice' && refuses ? { data: null, error: { message: refuses } } : { data: structuredClone(rpc[name]?.(args) ?? null), error: null }); },
    channel: () => { const c = { on: () => c, subscribe: () => c }; return c; },
    removeChannel: async () => {},
  };
  const me = PEOPLE.find(p => p.role === role);
  globalThis.__auth = { profile: me, assignments: [], session: null, user: { id: me.id } };
  await d.mount(mod.React.createElement(mod.MemoryRouter, null, mod.React.createElement(mod.InvoicesPage)));
  await d.tick();
  return calls;
}
const button = label => [...document.querySelectorAll('button')].filter(b => b.textContent.trim() === label && !b.disabled).pop();
const press = async label => { assert.ok(button(label), `there is a button "${label}" to press`); await d.click(button(label)); await d.tick(); };
async function correct(no) {
  const row = [...document.querySelectorAll('tr')].find(r => r.textContent.includes(no) && r.querySelector('button'));
  assert.ok(row, `${no} is in the list`);
  await d.click([...row.querySelectorAll('button')].find(b => b.textContent.trim() === 'View'));
  await d.tick();
  await press('Correct Invoice');
}
const form = () => document.querySelector('[data-testid="invoice-editor"]');
const words = id => document.querySelector(`[data-testid="${id}"]`)?.textContent.replace(/\s+/g, ' ').trim() ?? null;
const label = text => [...form().querySelectorAll('label')].find(l => l.textContent.trim().startsWith(text));
/** The control a label belongs to, and whether it can be used: by itself, and through a locked block around it. */
const control = text => label(text)?.querySelector('input,select,textarea') ?? label(text)?.parentElement.querySelector('input,select,textarea,button');
const usable = text => { const c = control(text); assert.ok(c, `there is a field "${text}"`); return !c.disabled && !c.closest('fieldset[disabled]'); };
const FIELDS = ['Invoice business date', 'Note printed on the invoice', 'Internal notes', 'Referrer / affiliate', 'Raised by', 'Store *', 'Customer *', 'Served by', 'Items', 'Manual Discount (S$)'];
const open_fields = () => FIELDS.filter(usable);
/** Saves as the form asks for it, and returns what the page sent. */
async function save(calls, reason = 'Made-up reason') {
  await press('Review Changes');
  await press('Save the correction');
  await d.setValue(document.querySelector('[placeholder="e.g. Wrong quantity keyed at the till"]'), reason);
  await press('Save correction');
  const sent = calls.filter(c => c.name === 'correct_invoice');
  assert.equal(sent.length, 1, 'saved once');
  return sent[0].args;
}
const NOTE = 'ℹ️This invoice comes from an exchange, so its items, prices, discount and store stay as they are. You can correct everything else. The exchange itself then shows the new customer, date and “Raised by” too.';

test('the invoice of an exchange: its items, discount and store are locked, everything else is open', async () => {
  await open();
  await correct('EX-EVEN');
  assert.equal(words('exchange-correction-note'), NOTE);
  assert.deepEqual(open_fields(), ['Invoice business date', 'Note printed on the invoice', 'Internal notes', 'Referrer / affiliate', 'Raised by', 'Customer *', 'Served by']);
  const lines = document.querySelector('[data-testid="invoice-exchange-lines"]');
  assert.equal([...lines.querySelectorAll('input,select,button,textarea')].filter(x => !x.closest('fieldset[disabled]')).length, 0, 'nothing in the block of items can be used');
  assert.ok(lines.textContent.includes('Made-up Corset'), 'the item is still shown');
  assert.ok(form().textContent.includes('The goods of the exchange came back to this store and left from there.'), 'why the store is locked');
});

test('a correction of it is sent whole: the changes, and the rest as it is', async () => {
  const calls = await open();
  await correct('EX-EVEN');
  await d.setValue(document.querySelector('[data-testid="invoice-internal-notes"]'), 'The box was opened');
  await d.click([...label('Served by').parentElement.querySelectorAll('button')].find(b => b.textContent === 'Bo Manager'));
  await d.setValue(control('Raised by'), 'ann');
  const { p_header: h, p_items: items, p_reason: reason } = await save(calls);
  assert.deepEqual([h.notes, h.service_staff, h.created_by, reason], ['The box was opened', ['ann', 'bo'], 'ann', 'Made-up reason']);
  assert.deepEqual([h.manual_discount, h.manual_discount_reason, h.discount_voucher_id, h.store_id, h.customer_id, h.business_date], [0, null, null, 'store', 'cust', today]);
  assert.deepEqual(items.map(x => [x.invoice_item_id, x.kind, x.product_id, x.quantity, x.unit_price, x.foc_quantity ?? 0, x.line_voucher_id ?? null, x.line_discount_type ?? null]), [['line-ex-even', 'product', 'corset', 1, 468, 0, null, null]], 'its line as saved');
});

test('an exchange with a manual discount: shown, locked, and sent as it is', async () => {
  const calls = await open();
  await correct('EX-OFF');
  assert.equal(control('Manual Discount (S$)').value, '32');
  assert.equal(usable('Manual Discount (S$)'), false);
  assert.equal(words('invoice-preview-total'), 'Total: S$100.00');
  assert.equal(words('exchange-date-hint'), PAID, 'with S$100 paid on it');
  await d.setValue(document.querySelector('[data-testid="invoice-print-note"]'), 'Thank you');
  const { p_header: h } = await save(calls);
  assert.deepEqual([h.print_note, h.manual_discount, h.manual_discount_reason], ['Thank you', 32, 'Regular customer']);
});

test('its date: from the 1st of this month; one from an earlier month keeps it', async () => {
  await open();
  await correct('EX-EVEN');
  const date = () => control('Invoice business date');
  assert.deepEqual([date().min, date().max, date().disabled], [first, today, false]);
  assert.equal(words('exchange-date-hint'), DATED);
  for (const [no, value] of [['EX-OLD', '2026-09-25'], ['EX-UNDATED', '']]) {
    const calls = await open();
    await correct(no);
    assert.deepEqual([date().value, date().disabled], [value, true], no);
    assert.equal(words('exchange-date-hint'), 'This exchange is from an earlier month, which may already be in Xero, so its date stays as it is.');
    assert.equal(form().textContent.includes('pending review'), false, 'and nobody is asked to enter one');
    await d.setValue(document.querySelector('[data-testid="invoice-internal-notes"]'), 'Later');
    assert.equal((await save(calls)).p_header.business_date, value || null, 'sent as it is');
  }
  assert.deepEqual(mod.exchangeInvoiceDates('2027-01-31', '2027-01-31'), { min: '2027-01-01', fixed: false, hint: DATED });
  assert.deepEqual([mod.exchangeInvoiceDates('2027-01-31', '2027-01-31', true).hint, mod.exchangeInvoiceDates('2026-12-31', '2027-01-31', true).hint],
    [PAID, 'This exchange is from an earlier month, which may already be in Xero, so its date stays as it is.'], 'with a payment on it');
  assert.deepEqual(['2027-01-01', '2026-12-31', ''].map(day => mod.exchangeInvoiceDates(day, '2027-01-31').fixed), [false, true, true]);
});

test('what the database refuses is said on the form, and nothing typed is lost', async () => {
  const calls = await open('owner', 'An exchange cannot be dated before the original sale (3 Dec 2026).');
  await correct('EX-EVEN');
  await d.setValue(document.querySelector('[data-testid="invoice-internal-notes"]'), 'Kept');
  await save(calls);
  assert.ok(form().textContent.includes('An exchange cannot be dated before the original sale (3 Dec 2026).'));
  assert.equal(document.querySelector('[data-testid="invoice-internal-notes"]').value, 'Kept');
});

test('a Manager corrects it too, without "Raised by"', async () => {
  await open('manager');
  await correct('EX-EVEN');
  assert.equal(words('exchange-correction-note'), NOTE);
  assert.deepEqual([label('Raised by') ?? null, usable('Served by'), usable('Store *')], [null, true, false]);
});

test('"Raised by" offers whoever may raise an exchange; on every other invoice everybody, as before', async () => {
  const offered = () => [...control('Raised by').options].map(o => o.textContent.trim());
  const some = ['— Unchanged —', 'Olive Owner · owner', 'Ann Staff · staff', 'Bo Manager · manager', 'Ada Admin · admin'];
  await open();
  await correct('EX-EVEN');
  assert.deepEqual(offered(), some);
  await open();
  await correct('SALE');
  assert.deepEqual(offered(), [...some, 'Ivy Stock · inventory manager']);
});

test('every other invoice: nothing is locked, and no word about exchanges', async () => {
  await open();
  await correct('SALE');
  assert.deepEqual(open_fields(), FIELDS);
  assert.deepEqual([words('exchange-correction-note'), words('exchange-date-hint'), words('invoice-exchange-lines')], [null, null, null]);
  assert.equal(control('Invoice business date').min, '');
  assert.ok(form().textContent.includes('Moving the invoice returns its stock to the current store and takes it from the new one.'));
});
