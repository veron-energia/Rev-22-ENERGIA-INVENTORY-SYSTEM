// Special & Rentals and the Consignment page on a made-up database (571): the
// reads they make one by one, and the combined ones that give the same rows in
// one request. Everyone and everything here is invented.
import { setupDom, bundle, driver } from '../ui/page-harness.mjs';
import { road } from '../ui/road.mjs';

const live = { is_active: true, deleted_at: null };
const at = day => `2026-12-${day}T02:00:00Z`;
const special = (n, name, over = {}) => ({ id: `sp-${n}`, product_id: `p-${n}`, name, sku: `FX-${n}`, description: null, sale_price: 0, rate_day: 0, rate_week: 0, rate_month: 0, rate_year: 0,
  late_fee_per_day: 0, is_consignment: false, ...live, ...over });
const sale = (n, over = {}) => ({ id: `s-${n}`, sale_no: `SPS-2026-000${n}`, special_product_id: 'sp-2', customer_id: 'c-1', quantity: 1, unit_price: 300, total_amount: 300, status: 'completed',
  warehouse_id: null, source_store_id: null, store_id: 'st-a', invoice_id: null, supplier_id: null, deliver_to: null, payment_method_id: null, sold_by: 'olive', created_by: 'olive', notes: null,
  stock_returned: null, created_at: at(10 + n), ...over });
const rental = (n, over = {}) => ({ id: `r-${n}`, rental_no: `RNT-2026-000${n}`, special_product_id: 'sp-1', customer_id: 'c-1', quantity: 1, rate_type: 'day', rate_amount: 30, periods: 2, rental_fee: 60,
  start_date: '2026-12-01', expected_return_date: '2026-12-03', late_fee_per_day: 5, late_fee_total: 0, late_days: 0, status: 'active', warehouse_id: 'wh-1', source_store_id: null, store_id: 'st-a',
  invoice_id: `inv-${n}`, invoice_item_id: null, late_fee_invoice_id: null, payment_method_id: null, sold_by: null, created_by: 'sam', notes: null, returned_at: null, return_condition: null,
  stock_returned: null, fulfilled_at: at('01'), activated_at: at('01'), cancelled_at: null, created_at: at(`0${n}`), ...over });

export function madeUpTables() {
  return {
    special_products: [
      special(1, 'Fixture Machine', { description: 'Old note', rate_day: 30, rate_week: 150, rate_month: 400, late_fee_per_day: 5 }),
      special(2, 'Fixture Chair', { sale_price: 300, is_active: false }),
      special(3, 'Fixture Bed', { sale_price: 900, is_consignment: true }),
      special(4, 'Fixture Lamp', { sale_price: 120, is_consignment: true }),
      special(5, 'Fixture Old Machine', { deleted_at: at('02'), is_active: false }),
    ],
    warehouses: [{ id: 'wh-2', name: 'Warehouse South', ...live }, { id: 'wh-1', name: 'Warehouse North', ...live }, { id: 'wh-9', name: 'Closed Warehouse', is_active: false, deleted_at: null },
      { id: 'wh-8', name: 'Deleted Warehouse', is_active: true, deleted_at: at('02') }],
    stores: [
      { id: 'st-b', name: 'Fixture Van', paynow_uen: 'T00FX0002B', policy_text: 'Van policy', ...live },
      { id: 'st-a', name: 'Fixture Main Store', paynow_uen: 'T00FX0001A', policy_text: 'Main store policy', ...live },
      { id: 'st-c', name: 'Closed Store', paynow_uen: 'T00FX0003C', policy_text: 'Closed store policy', is_active: false, deleted_at: null },
      { id: 'st-d', name: 'Deleted Store', paynow_uen: 'T00FX0004D', policy_text: 'Deleted store policy', is_active: false, deleted_at: at('03') },
    ],
    warehouse_inventory: [['wh-1', 'p-1', 4], ['wh-2', 'p-1', 1], ['wh-1', 'p-2', 0], ['wh-1', 'p-3', 2], ['wh-1', 'p-8', 50]].map(([warehouse_id, product_id, current_qty]) => ({ warehouse_id, product_id, current_qty })),
    store_inventory: [['st-a', 'p-1', 2], ['st-b', 'p-2', 3], ['st-c', 'p-2', 1]].map(([store_id, product_id, current_qty]) => ({ store_id, product_id, current_qty })),
    suppliers: [{ id: 'sup-2', name: 'Supplier B', phone: null, ...live }, { id: 'sup-1', name: 'Supplier A', phone: '+6561000001', ...live }, { id: 'sup-3', name: 'Supplier Gone', phone: null, is_active: false, deleted_at: null }],
    product_suppliers: [{ product_id: 'p-3', supplier_id: 'sup-1' }, { product_id: 'p-3', supplier_id: 'sup-2' }, { product_id: 'p-3', supplier_id: 'sup-3' }],
    // The product behind a special one may have been switched off, or deleted.
    products: [1, 2, 3, 4, 5].map(n => ({ id: `p-${n}`, name: `Product ${n}`, default_cost_price: n * 100, is_active: n !== 2, deleted_at: n === 1 ? at('02') : null })),
    payment_methods: [{ id: 'paynow', name: 'PayNow', is_wallet_credit: false, ...live }, { id: 'wallet', name: 'Paid Credit', is_wallet_credit: true, ...live }, { id: 'old', name: 'Old Card', is_wallet_credit: false, is_active: false, deleted_at: null }],
    profiles: [{ id: 'olive', full_name: 'Olive Owner', ...live }, { id: 'sam', full_name: 'Sam Former', is_active: false, deleted_at: null }, { id: 'dora', full_name: 'Dora Deleted', is_active: false, deleted_at: at('01') }],
    customers: [{ id: 'c-1', full_name: 'Aria Made-Up', phone: '+61491570156', email: 'aria@example.invalid', referred_by: null, deleted_at: null },
      { id: 'c-2', full_name: 'Bram Made-Up', phone: null, email: null, referred_by: 'c-1', deleted_at: at('02') }, { id: 'c-3', full_name: 'Cleo Not-Here', phone: '+61491570158', email: null, referred_by: null, deleted_at: null },
      // Only ever rented, never bought.
      { id: 'c-4', full_name: 'Dana Made-Up', phone: '+61491570159', email: 'dana@example.invalid', referred_by: null, deleted_at: null }],
    special_sales: [
      sale(1, { warehouse_id: 'wh-1', invoice_id: 'inv-s1' }),
      sale(2, { special_product_id: 'sp-3', store_id: 'st-b', supplier_id: 'sup-1', deliver_to: '12 Example Road', invoice_id: 'inv-s2', total_amount: 900, unit_price: 900, customer_id: 'c-2' }),
      sale(3, { special_product_id: 'sp-3', status: 'pending', invoice_id: 'inv-s3', total_amount: 900, unit_price: 900 }),
      sale(4, { store_id: null, status: 'paid', payment_method_id: 'paynow', sold_by: 'dora', customer_id: 'c-2', warehouse_id: 'wh-9' }),
      sale(5, { special_product_id: 'sp-1', status: 'pending', invoice_id: 'inv-s5' }),
    ],
    rentals: [
      rental(1),
      rental(2, { status: 'returned', late_fee_total: 15, late_days: 3, late_fee_invoice_id: 'inv-late', return_condition: 'good', returned_at: at('06'), stock_returned: true, store_id: 'st-c' }),
      rental(3, { status: 'cancelled', stock_returned: false, source_store_id: 'st-b', warehouse_id: null, cancelled_at: at('07'), customer_id: 'c-2', store_id: 'st-d' }),
      rental(4, { status: 'awaiting_fulfilment', warehouse_id: null, invoice_item_id: 'li-4', fulfilled_at: null, activated_at: null, start_date: '2027-01-31', expected_return_date: '2027-02-02' }),
      rental(5, { special_product_id: 'sp-5', customer_id: 'c-4', status: 'paid', store_id: null, source_store_id: null, expected_return_date: '2027-12-01' }),
    ],
    invoices: [...['s1', 's3', 's5', '1', '2', '4', '5'].map(n => ({ id: `inv-${n}`, invoice_no: `INV-2026-${n}`, status: 'paid' })), { id: 'inv-s2', invoice_no: 'INV-2026-s2', status: 'refunded' },
      { id: 'inv-3', invoice_no: 'INV-2026-3', status: 'cancelled' }, { id: 'inv-late', invoice_no: 'INV-2026-late', status: 'partially_paid' }, { id: 'inv-other', invoice_no: 'INV-2026-other', status: 'paid' }],
    invoice_items: [{ id: 'li-4', quantity: 1, rental_rate_type: 'day', rental_periods: 2, line_total: 60, foc_quantity: 0, is_foc: false, line_discount: 10, line_discount_type: 'manual', line_discount_percent: null }],
  };
}

const place = (location_type, warehouse_id, warehouse_name, on_hand, reserved = 0) => ({ location_type, warehouse_id, warehouse_name, on_hand, reserved, available: on_hand - reserved });

/** What the page's functions answer from these tables. */
export function madeUpFunctions(t) {
  const waits = r => !r.warehouse_id && !r.source_store_id && !r.supplier_id;
  const waiting = kind => r => ({ doc_kind: kind, doc_id: r.id, doc_no: r.rental_no ?? r.sale_no, invoice_no: t.invoices.find(i => i.id === r.invoice_id)?.invoice_no ?? null, special_product_id: r.special_product_id,
    product_name: t.special_products.find(p => p.id === r.special_product_id)?.name, customer_name: t.customers.find(c => c.id === r.customer_id)?.full_name ?? null, store_name: 'Fixture Main Store', quantity: r.quantity,
    rate_type: r.rate_type ?? null, periods: r.periods ?? null, start_date: r.start_date ?? null, expected_return_date: r.expected_return_date ?? null, rental_fee: r.rental_fee ?? null, created_at: r.created_at });
  return {
    special_docs_awaiting_fulfilment: () => [...t.rentals.filter(r => r.status === 'awaiting_fulfilment' && waits(r)).map(waiting('rental')), ...t.special_sales.filter(s => s.status === 'pending' && waits(s)).map(waiting('special_sale'))],
    special_waiting_collected: ({ p_doc_ids }) => [{ doc_kind: 'rental', doc_id: 'r-4', how: 'collected' }, { doc_kind: 'special_sale', doc_id: 's-3', how: 'delivered' }].filter(m => p_doc_ids.includes(m.doc_id)),
    special_product_availability: ({ p_special_product_id: id }) => (id === 'sp-1' ? [place('warehouse', 'wh-1', 'Warehouse North', 4, 1), place('store', 'st-a', 'Fixture Main Store', 2, 2)] : id === 'sp-3' ? [place('warehouse', 'wh-1', 'Warehouse North', 2)] : []),
    products_available_as_special: () => [{ product_id: 'p-8', name: 'Fixture Kettle', sku: 'FX-8', total_stock: 50 }, { product_id: 'p-7', name: 'Fixture Tray', sku: null, total_stock: 0 }]
      .filter(p => !t.special_products.some(s => s.product_id === p.product_id)),
    fulfil_special_doc: ({ p_doc_id, p_warehouse_id }) => {
      const doc = [...t.rentals, ...t.special_sales].find(x => x.id === p_doc_id);
      if (!waits(doc)) throw { code: 'P0001', message: `${doc.rental_no ?? doc.sale_no} is not waiting any more.` };
      Object.assign(doc, { warehouse_id: p_warehouse_id, status: doc.rental_no ? 'active' : 'completed' }); return null;
    },
    upsert_special_product_from_product: ({ p_id, p_product_id, p_sale_price }) => {
      if (p_id) { t.special_products.find(p => p.id === p_id).sale_price = p_sale_price; return p_id; }
      t.special_products.push(special('new', 'Fixture Kettle', { id: 'sp-new', product_id: p_product_id, sale_price: p_sale_price })); return 'sp-new';
    },
    set_special_product_consignment: ({ p_id, p_on }) => { t.special_products.find(p => p.id === p_id).is_consignment = p_on; return null; },
  };
}

const by = (key, up = true) => (a, b) => (a[key] < b[key] ? -1 : a[key] > b[key] ? 1 : 0) * (up ? 1 : -1);
const only = (columns, rows) => rows.map(r => Object.fromEntries(columns.split(',').map(c => [c, r[c] ?? null])));
const active = rows => rows.filter(r => r.is_active && !r.deleted_at).sort(by('name'));

/** The combined reads, as the database puts them together (571). */
export function madeUpViews(t, f) {
  const documents = () => [...t.special_sales, ...t.rentals];
  const named = (rows, ids) => rows.filter(r => ids.includes(r.id));
  const waitingIds = () => f.special_docs_awaiting_fulfilment().map(w => w.doc_id);
  return {
    special_page: () => ({
      products: () => t.special_products.filter(p => !p.deleted_at).sort(by('name')),
      products_all: () => only('id,name,product_id', t.special_products),
      sales: () => [...t.special_sales].sort(by('created_at', false)),
      rentals: () => [...t.rentals].sort(by('created_at', false)),
      customers: () => only('id,full_name,phone,email,referred_by', named(t.customers, documents().map(d => d.customer_id))),
      invoices: () => only('id,invoice_no,status', named(t.invoices, documents().flatMap(d => [d.invoice_id, d.late_fee_invoice_id]))),
      waiting: () => f.special_docs_awaiting_fulfilment(),
      waiting_marks: () => (waitingIds().length ? f.special_waiting_collected({ p_doc_ids: waitingIds() }) : []),
      waiting_availability: () => Object.fromEntries([...new Set(f.special_docs_awaiting_fulfilment().map(w => w.special_product_id))].map(id => {
        try { return [id, { data: f.special_product_availability({ p_special_product_id: id }), error: null }]; }
        catch (e) { return [id, { data: null, error: { code: e.code ?? 'P0001', message: e.message } }]; }
      })),
      products_available: () => f.products_available_as_special(),
    }),
    app_lists: () => ({
      warehouses: () => active(t.warehouses), payment_methods: () => active(t.payment_methods), stores: () => active(t.stores), stores_all: () => [...t.stores].sort(by('name')),
      suppliers: () => only('id,name,phone,is_active,deleted_at', [...t.suppliers].sort(by('name'))), product_suppliers: () => only('product_id,supplier_id', t.product_suppliers),
      product_costs: () => only('id,default_cost_price', t.products),
      warehouse_inventory: () => only('warehouse_id,product_id,current_qty', t.warehouse_inventory), store_inventory: () => only('store_id,product_id,current_qty', t.store_inventory),
    }),
  };
}

/** The two pages on such a database: `open()` answers nothing by itself. */
export async function specialPages({ tree = '.', plugins = [] } = {}) {
  const dom = setupDom('https://energia.invalid/special');
  const prints = [], sheets = [];
  globalThis.__print = o => { prints.push(o); return true; };
  globalThis.__sheet = p => { sheets[0] = p; return null; };
  const mod = await bundle(`
    import React from 'react';
    export { default as SpecialPage } from '${tree}/src/pages/SpecialPage';
    export { default as ConsignmentPage } from '${tree}/src/pages/ConsignmentPage';
    export * as partReads from '${tree}/src/lib/partReads';
    export { MemoryRouter } from 'react-router-dom';
    export { createRoot } from 'react-dom/client';
    export { act } from 'react';
    export { React };`, { stubAuth: true, plugins: [...plugins, { name: 'paper and sheets, and customers by id', setup(b) {
    b.onResolve({ filter: /(^|\/)supabase$/ }, () => ({ path: 'supabase', namespace: 'special' }));
    // The page's own way to its customers by id, asked of the made-up database.
    b.onLoad({ filter: /^supabase$/, namespace: 'special' }, () => ({ loader: 'js', contents: `export const supabase = new Proxy({}, { get: (_, k) => globalThis.__supabase[k] });
      export const fetchCustomersByIds = async ids => { const wanted = [...new Set(ids.filter(Boolean))]; if (!wanted.length) return [];
        return (await supabase.from('customers').select('id, full_name, phone, email, referred_by').in('id', wanted)).data ?? []; };` }));
    b.onResolve({ filter: /\/lib\/printDoc$/ }, () => ({ path: 'print', namespace: 'special' }));
    b.onLoad({ filter: /^print$/, namespace: 'special' }, () => ({ loader: 'js', contents: `export const esc = s => String(s ?? ''); export const money = n => 'S$' + Number(n ?? 0).toFixed(2); export const printA5Document = o => globalThis.__print(o);` }));
    b.onResolve({ filter: /\/components\/ExcelExport$/ }, () => ({ path: 'excel', namespace: 'special' }));
    b.onLoad({ filter: /^excel$/, namespace: 'special' }, () => ({ loader: 'js', contents: 'export const ExcelExportButton = p => globalThis.__sheet(p);' }));
  } }] });
  const d = driver(mod, dom);
  return {
    dom, mod, d, prints,
    /** What Export Excel would write now: its headings, then its rows. */
    sheet: () => { const { columns, rows } = sheets[0]; return [columns.map(c => c.header), ...rows.map(r => columns.map(c => c.value(r)))]; },
    async open({ view = 'special', role = 'owner', with571 = true, change } = {}) {
      mod.partReads.forgetAbsent?.();
      const tables = madeUpTables();
      const base = { tables, rpc: {}, views: {}, fail: {} };
      base.rpc = madeUpFunctions(tables);
      if (with571) base.views = madeUpViews(tables, base.rpc);
      change?.(base);
      const db = road(base);
      globalThis.__supabase = db.client;
      globalThis.__auth = { profile: { id: 'olive', full_name: 'Olive Owner', role } };
      prints.length = 0;
      await d.mount(mod.React.createElement(mod.MemoryRouter, null, mod.React.createElement(view === 'consignment' ? mod.ConsignmentPage : mod.SpecialPage)));
      return db;
    },
  };
}
