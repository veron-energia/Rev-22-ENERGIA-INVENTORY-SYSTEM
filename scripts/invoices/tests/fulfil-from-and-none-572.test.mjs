// The page changes of 572 (the audit's L28 and L31; the Owner, 25 Dec 2026: "Yes, build them"), on Invoices:
//   - "None" is offered as the affiliate of an unpaid invoice, and shown once it is chosen. It was not offered, and clearing the
//     customer's referrer did nothing: they still earned. Edit and Correct Invoice no longer say that the referrer earns where the
//     invoice has a choice of its own, and the table of a change made elsewhere names "None".
//   - "Fulfil from" is not offered on the invoice of an exchange, whose items left the store with the exchange.
//   - The words on a warehouse's goods say what still leaves it, and what the store gives.
// The database side is warehouse-once-own-payments-none-572.sql.
//
// The real page in jsdom, opened as a person would. Every person is invented.
// Run: node --test scripts/invoices/tests/fulfil-from-and-none-572.test.mjs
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

const live = { is_active: true, deleted_at: null };
const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(new Date());
const PEOPLE = [{ id: 'owner', full_name: 'Olive Owner', role: 'owner', ...live }, { id: 'bo', full_name: 'Bo Manager', role: 'manager', ...live }, { id: 'ann', full_name: 'Ann Staff', role: 'staff', ...live }];
const AFFILIATES = [{ affiliate_id: 'aff-rita', customer_id: 'rita', full_name: 'Rita Referrer', phone: '+61255504561' }, { affiliate_id: 'aff-ada', customer_id: 'ada', full_name: 'Ada Affiliate', phone: '+61255504563' }];
const invoice = (id, over = {}) => ({ id, invoice_no: id.toUpperCase(), store_id: 'store', customer_id: 'cust', status: 'unpaid', subtotal: 40, total_amount: 40, paid_amount: 0, paid_at: null, discount_total: 0, manual_discount: null,
  affiliate_id: null, affiliate_selection_explicit: false, fulfil_warehouse_id: null, is_exchange: false, exchange_id: null, is_topup: false, locked_at: null, edit_count: 0, created_by: 'owner', created_at: `${today}T01:00:00Z`,
  business_date: today, notes: null, deleted_at: null, ...over });
const INVOICES = () => [
  invoice('inv-new'),                                                    // its customer was referred by Rita
  invoice('inv-none', { affiliate_selection_explicit: true }),           // "None" chosen before
  invoice('inv-alone', { customer_id: 'cust2' }),                        // a customer nobody referred
  invoice('inv-ada', { affiliate_id: 'aff-ada', affiliate_selection_explicit: true }),
  invoice('inv-paid', { status: 'paid', paid_amount: 40, paid_at: `${today}T01:00:00Z` }),
  invoice('inv-part', { status: 'partially_paid', paid_amount: 10 }),
  invoice('inv-wh', { status: 'partially_paid', paid_amount: 10, fulfil_warehouse_id: 'wh' }),
  invoice('ex-new', { is_exchange: true, exchange_id: 'ex-1' }),
  invoice('ex-part', { is_exchange: true, exchange_id: 'ex-2', status: 'partially_paid', paid_amount: 10 }),
  invoice('ex-there', { is_exchange: true, exchange_id: 'ex-3', status: 'partially_paid', paid_amount: 10, fulfil_warehouse_id: 'wh' }),
];

/** The page, signed in as `role`, against a database that keeps what it is told. The calls it made, and `one(id)`: the invoice as saved. */
async function open(role = 'owner') {
  const invoices = INVOICES(), calls = [], one = id => invoices.find(i => i.id === id);
  const data = {
    invoices, profiles: PEOPLE,
    invoice_items: invoices.map(i => ({ id: `line-${i.id}`, invoice_id: i.id, line_kind: 'product', product_id: 'socks', quantity: 1, unit_price: 40, line_total: 40, foc_quantity: 0, line_discount: 0, line_discount_type: null, price_source: i.is_exchange ? 'exchange' : null })),
    invoice_payments: invoices.filter(i => i.paid_amount).map(i => ({ id: `pay-${i.id}`, invoice_id: i.id, payment_method_id: 'cash', amount: i.paid_amount, created_at: `${today}T01:00:00Z`, entry_kind: 'receipt' })),
    stores: [{ id: 'store', name: 'Made-up Store', code: 'MU', ...live }],
    warehouses: [{ id: 'wh', name: 'Made-up Warehouse', ...live }, { id: 'wh2', name: 'Another Warehouse', ...live }],
    customers: [{ id: 'cust', full_name: 'Made Up', phone: '+61255504562', referred_by: 'rita', ...live }, { id: 'cust2', full_name: 'Made Up Too', phone: '+61255504564', referred_by: null, ...live },
      { id: 'rita', full_name: 'Rita Referrer', phone: '+61255504561', referred_by: null, ...live }],
    payment_methods: [{ id: 'cash', name: 'Made-up Cash', ...live }],
    products: [{ id: 'socks', name: 'Made-up Socks', sku: 'SOCK', product_type: 'own', ...live }],
    store_product_prices: [{ store_id: 'store', product_id: 'socks', selling_price: 40, member_price: 40, non_member_price: 40, availability: 'available', ...live }],
    store_inventory: [{ store_id: 'store', product_id: 'socks', current_qty: 9 }],
    invoice_service_staff: invoices.map(i => ({ invoice_id: i.id, staff_id: 'ann' })),
  };
  const rpc = {
    invoice_list_page: () => ({ rows: invoices.map(i => ({ ...i, customer_name: 'Made Up' })), total: invoices.length, pages: 1, summary: { matching: invoices.length, total_amount: 280, outstanding: 250, paid: 30 } }),
    invoice_financial_position: a => { const i = one(a.p_invoice_id); return { total: i.total_amount, net_received: i.paid_amount, outstanding: i.total_amount - i.paid_amount, refund_due: 0, refunded: 0, status: i.status }; },
    invoice_display_names: () => ({ service_staff: [{ id: 'ann', name: 'Ann Staff', work_phone: null }] }),
    active_affiliates_for_picker: () => AFFILIATES,
    exchange_invoice_details: () => ({ found: false }),
    // What the database answers: the invoice's own affiliate, "None", or the customer's referrer.
    invoice_effective_affiliate: a => {
      const i = one(a.p_invoice_id), own = AFFILIATES.find(x => x.affiliate_id === i.affiliate_id), who = own ?? (i.customer_id === 'cust' && !i.affiliate_selection_explicit ? AFFILIATES[0] : null);
      return who ? { found: true, has_affiliate: true, source: own ? 'invoice' : 'referrer', ...who, is_registered_affiliate: true, is_active_affiliate: true, tier2_name: null } : { found: true, has_affiliate: false, source: 'none' };
    },
    set_invoice_affiliate: a => { Object.assign(one(a.p_invoice_id), { affiliate_id: a.p_affiliate_id, affiliate_selection_explicit: true }); return { success: true }; },
    set_invoice_fulfilment_warehouse: a => { one(a.p_invoice_id).fulfil_warehouse_id = a.p_warehouse_id; return { success: true }; },
    // Only one with a warehouse: nothing is handed over before it is paid.
    invoice_goods_status: a => {
      const i = one(a.p_invoice_id);
      return i.fulfil_warehouse_id ? { invoice_id: i.id, invoice_no: i.invoice_no, status: i.status, store_id: 'store', store_name: 'Made-up Store', open: true, fulfil_from_warehouse: true, required_total: 1, collected_total: 0,
        to_collect_total: 1, out_total: 0, can_hand_over: false, can_record_return: false, products: [{ product_id: 'socks', name: 'Made-up Socks', required: 1, collected: 0, to_collect: 1, out: 0, in_store: 9, via: [] }], history: [] } : null;
    },
    preview_invoice_correction: a => ({ invoice_no: one(a.p_invoice_id).invoice_no, status: one(a.p_invoice_id).status, effects: [], needs_review: [], blocking: false }),
    correct_invoice: a => a.p_header.expected_edit_count === one(a.p_invoice_id).edit_count ? { success: true } : { refused: 'This invoice was changed by another user' },
  };
  const answer = give => { const q = new Proxy({}, { get: (_, k) => k === 'then' ? (ok, no) => Promise.resolve(give()).then(ok, no) : () => q }); return q; };
  globalThis.__supabase = {
    from: table => {
      const eq = []; let single = false;
      const rows = () => (data[table] ?? []).filter(r => eq.every(([c, v]) => (r[c] ?? null) === v));
      const q = new Proxy({}, { get(_, k) {
        if (k === 'then') return (ok, no) => Promise.resolve({ data: structuredClone(single ? rows()[0] ?? null : rows()), error: null, count: rows().length }).then(ok, no);
        if (k === 'eq' || k === 'is') return (c, v) => { eq.push([c, v]); return q; };
        if (k === 'single' || k === 'maybeSingle') return () => { single = true; return q; };
        return () => q;
      } });
      return q;
    },
    rpc: (name, args) => {
      calls.push({ name, args });
      // As the real one answers before 571 is in: the page then reads the customers itself.
      if (name === 'customer_picker') return answer(() => ({ data: null, error: { code: 'PGRST202', message: 'no such function' } }));
      return answer(() => { const data = rpc[name]?.(args) ?? null; return data?.refused ? { data: null, error: { message: data.refused } } : { data: structuredClone(data), error: null }; });
    },
    channel: () => { const c = { on: () => c, subscribe: () => c }; return c; },
    removeChannel: async () => {},
  };
  const me = PEOPLE.find(p => p.role === role);
  globalThis.__auth = { profile: me, assignments: [], session: null, user: { id: me.id } };
  await d.mount(mod.React.createElement(mod.MemoryRouter, null, mod.React.createElement(mod.InvoicesPage)));
  await d.tick();
  return Object.assign(calls, { one });
}
async function view(no) {
  const row = [...document.querySelectorAll('tr')].find(r => r.textContent.includes(no) && r.querySelector('button'));
  assert.ok(row, `${no} is in the list`);
  await d.click([...row.querySelectorAll('button')].find(b => b.textContent.trim() === 'View'));
  await d.tick();
}
const sent = (calls, name) => calls.filter(c => c.name === name).map(c => c.args);

// The Affiliate box: the block under the word "Affiliate" that stands alone.
const box = () => [...document.querySelectorAll('div')].find(x => x.childElementCount === 0 && x.textContent === 'Affiliate')?.parentElement ?? null;
const said = () => box().textContent.replace(/\s+/g, ' ');
const field = () => box().querySelector('button');
/** Opens the field and presses the entry with these words. */
async function pick(label, scope = box) {
  await d.click(scope().querySelector('button'));
  const row = [...scope().querySelectorAll('div')].filter(x => x.childElementCount <= 1 && x.textContent.trim() === label).pop();
  assert.ok(row, `the list has "${label}"`);
  await d.click(row);
  await d.tick();
}
const NONE = 'None — no affiliate for this invoice';
const CHOSEN = 'None chosen: no affiliate earns on this invoice, not the customer\'s referrer either.';
const REFERRER = 'From this customer\'s referrer: Rita Referrer earns Tier 1.';

test('"None" is offered first, sent as no affiliate, and shown once it is chosen', async () => {
  const calls = await open();
  await view('INV-NEW');
  assert.equal(said().includes(REFERRER), true, 'nobody chose: the customer\'s referrer earns');
  assert.equal(field().textContent, 'Rita Referrer');
  await d.click(field());
  const list = box().textContent;
  assert.equal(list.indexOf(NONE) > 0 && list.indexOf(NONE) < list.indexOf('Ada Affiliate'), true, 'above the affiliates');
  await d.click(field());
  await pick(NONE);
  assert.deepEqual(sent(calls, 'set_invoice_affiliate'), [{ p_invoice_id: 'inv-new', p_affiliate_id: null }]);
  assert.equal(field().textContent, NONE);
  assert.equal(said().includes(CHOSEN), true);
  assert.equal(said().includes('Rita Referrer'), false, 'the referrer is no longer named');
  assert.equal(said().includes('This customer has no referrer'), false, 'they have one');
});

test('clearing the field is "None" as well, and somebody can be chosen after it', async () => {
  const calls = await open('manager');
  await view('INV-NEW');
  await pick('Clear selection');
  assert.equal(field().textContent, NONE);
  assert.equal(said().includes(CHOSEN), true);
  await pick('Ada Affiliate');
  assert.deepEqual(sent(calls, 'set_invoice_affiliate').map(a => a.p_affiliate_id), [null, 'aff-ada']);
  assert.equal(field().textContent, 'Ada Affiliate');
  assert.equal(said().includes('Chosen for this invoice: Ada Affiliate earns Tier 1.'), true);
  assert.equal(said().includes(CHOSEN), false);
});

test('one that had "None" says so when it is opened, to Staff as well, who cannot change it', async () => {
  await open();
  await view('INV-NONE');
  assert.equal(field().textContent, NONE);
  assert.equal(said().includes(CHOSEN), true);
  await open('staff');
  await view('INV-NONE');
  assert.equal(said().includes(CHOSEN), true);
  assert.equal(!!field(), false, 'no field');
  assert.equal(said().includes('Only an Owner or Manager can change the affiliate after the invoice is made.'), true);
});

test('where nobody chose and nobody referred the customer, the words are as before', async () => {
  await open();
  await view('INV-ALONE');
  assert.equal(field().textContent, 'Search affiliate name, phone or email…');
  assert.equal(said().includes('This customer has no referrer, so no affiliate is credited unless you choose one.'), true);
  assert.equal(said().includes(CHOSEN), false);
});

// "Fulfil from": the select under those words.
const from = () => [...document.querySelectorAll('div')].find(x => x.childElementCount === 0 && x.textContent === 'Fulfil from')?.parentElement.querySelector('select') ?? null;

test('"Fulfil from" is not offered on the invoice of an exchange, and is on every other', async () => {
  const calls = await open();
  for (const [no, there] of [['INV-NEW', true], ['INV-PART', true], ['EX-NEW', false], ['EX-PART', false]]) {
    await open();
    await view(no);
    assert.equal(document.body.textContent.includes('Made-up Socks'), true, `${no} is open`);
    assert.equal(!!from(), there, no);
  }
  assert.deepEqual(sent(calls, 'set_invoice_fulfilment_warehouse'), []);
  await open('staff');
  await view('INV-NEW');
  assert.equal(!!from(), false, 'Staff are not offered it, as before');
});

test('should one of an exchange have a warehouse, it can be set back to the store', async () => {
  const calls = await open('manager');
  await view('EX-THERE');
  assert.equal(from().value, 'wh');
  await d.setValue(from(), '');
  await d.tick();
  assert.deepEqual(sent(calls, 'set_invoice_fulfilment_warehouse'), [{ p_invoice_id: 'ex-there', p_warehouse_id: null }]);
  assert.equal(!!from(), false, 'and then it is not offered any more');
});

// Edit and Correct Invoice.
async function press(label) {
  const button = [...document.querySelectorAll('button')].filter(b => b.textContent.trim() === label && !b.disabled).pop();
  assert.equal(!!button, true, `there is a button "${label}" to press`);
  await d.click(button);
  await d.tick();
}
const words = el => (el?.textContent ?? '').replace(/\s+/g, ' ').trim();
const form = () => document.querySelector('[data-testid="invoice-editor"]');
const NOTE = 'Commission referrer: Rita Referrer earns Tier 1 on this invoice.';

test('Edit and Correct Invoice say that the customer\'s referrer earns only where that is so', async () => {
  for (const [no, button, there] of [['INV-NEW', 'Edit Invoice', true], ['INV-NONE', 'Edit Invoice', false], ['INV-ADA', 'Edit Invoice', false], ['INV-PAID', 'Correct Invoice', true]]) {
    await open();
    await view(no);
    await press(button);
    assert.equal(words(form()).includes('Made Up'), true, `${no} is open`);
    assert.equal(words(form()).includes(NOTE), there, no);
    assert.equal(words(form()).includes('Commission referrer'), there, `${no}, in no other words either`);
  }
  // On the paid one, still open: somebody is chosen in the form, then nobody.
  const chosen = () => [...form().querySelectorAll('label')].find(l => l.textContent === 'Referrer / affiliate').parentElement;
  await pick('Ada Affiliate', chosen);
  assert.equal(words(form()).includes('Commission referrer'), false, 'somebody was just chosen');
  await pick('Clear selection', chosen);
  assert.equal(words(form()).includes('Commission referrer'), false, 'and nobody: that is "None"');
});

test('a new invoice says who the customer\'s referrer is, as before', async () => {
  await open();
  await press('New Invoice');
  await d.setValue([...form().querySelectorAll('select')].find(s => [...s.options].some(o => o.value === 'store')), 'store');
  await d.click([...form().querySelectorAll('button')].find(b => b.textContent.startsWith('Search name, ID, phone')));
  await mod.act(async () => { await new Promise(done => setTimeout(done, 260)); }); // the search waits a moment before it asks
  await d.tick();
  await d.click([...form().querySelectorAll('div')].find(x => x.childElementCount === 0 && x.textContent === 'Made Up'));
  await d.tick();
  assert.equal(words(form()).includes(NOTE), true);
});

test('when somebody else chose "None" while it was edited, the table of what changed says so', async () => {
  const calls = await open();
  await view('INV-NEW');
  await press('Edit Invoice');
  Object.assign(calls.one('inv-new'), { affiliate_selection_explicit: true, edit_count: 1 });
  await press('Review Changes');
  await press('Save the correction');
  await press('Review the current invoice');
  const row = [...document.querySelectorAll('.invoice-conflict-table tbody tr')].map(r => [...r.querySelectorAll('td')].map(words)).find(r => r[0] === 'Affiliate');
  assert.deepEqual(row, ['Affiliate', 'none', 'None chosen']);
  assert.equal(words(form()).includes('Commission referrer'), false, 'and the referrer is no longer said to earn');
});

const STORE = 'What it sent and came back in good condition, and what a promotion contains, comes from the store.';
const SENDS = `This invoice is fulfilled from a warehouse. When it is paid in full, the warehouse sends what it has not sent yet. ${STORE}`;

test('an invoice with a warehouse says what still leaves it, and what the store gives', async () => {
  await open();
  await view('INV-WH');
  assert.equal(words(document.querySelector('[data-testid="invoice-goods"]')).startsWith('Goods — 0 collected, 1 to collect (fulfilled from a warehouse)'), true);
  assert.equal(words(from().parentElement).includes(`Choosing a warehouse takes the goods out of warehouse stock instead of this store's. ${STORE}`), true, 'under "Fulfil from"');
  const amount = () => document.querySelector('.invoice-payment-row input[type="number"]');
  assert.equal(words(document.body).includes(SENDS), false, 'no payment entered yet');
  await d.setValue(amount(), '5');
  assert.equal(words(document.body).includes(SENDS), true, 'a part payment');
  await d.setValue(amount(), '30');
  assert.equal(words(document.body).includes(SENDS), false, 'paid in full: they leave now');
  await open();
  await view('INV-PART');
  await d.setValue(amount(), '5');
  assert.equal(words(document.body).includes('fulfilled from a warehouse'), false, 'none where the store gives everything');
});
