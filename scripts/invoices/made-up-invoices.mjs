// The Invoices page on a made-up database (571): the reads it makes one by one,
// and the combined ones that give the same rows in one request. Everyone and
// everything here is invented.
import { setupDom, bundle, driver } from '../ui/page-harness.mjs';
import { road } from '../ui/road.mjs';

const live = { is_active: true, deleted_at: null };
const D = '2026-12-20';
export const PEOPLE = [
  { id: 'olive', full_name: 'Olive Owner', role: 'owner', work_phone: null, ...live },
  { id: 'max', full_name: 'Max Manager', role: 'manager', work_phone: null, ...live },
  { id: 'ann', full_name: 'Ann Staff', role: 'staff', work_phone: null, ...live },
  { id: 'ivy', full_name: 'Ivy Stock', role: 'inventory_manager', work_phone: null, ...live },
];
const invoice = (id, no, over = {}) => ({ id, invoice_no: no, store_id: 'orchard', customer_id: 'cust-a', status: 'paid', subtotal: 100, total_amount: 100, paid_amount: 100,
  discount_total: 0, manual_discount: 0, foc_total: 0, is_exchange: false, is_topup: false, locked_at: null, edit_count: 0, created_by: 'ann', created_at: `${D}T02:00:00Z`,
  business_date: D, notes: null, print_note: null, deleted_at: null, fulfil_warehouse_id: null, affiliate_id: null, discount_voucher_id: null, ...over });
const line = (id, invoice_id, over = {}) => ({ id, invoice_id, line_kind: 'product', product_id: 'soap', quantity: 1, unit_price: 100, line_total: 100, line_discount: 0, foc_quantity: 0, foc_amount: 0,
  item_name_snapshot: 'Made-up Soap', line_voucher_id: null, promotion_id: null, ...over });
const pay = (id, invoice_id, amount, method = 'cash', name = 'Cash') => ({ id, invoice_id, payment_method_id: method, amount, entry_kind: 'receipt', corrects_payment_id: null, created_at: `${D}T03:00:00Z`, effective_at: `${D}T03:00:00Z`, payment_methods: { name } });

export function madeUpTables() {
  return {
    invoices: [
      invoice('one', 'INV-1', { print_note: 'Thank you, One' }),
      invoice('two', 'INV-2', { status: 'unpaid', customer_id: 'cust-b', total_amount: 80, subtotal: 80, paid_amount: 0, notes: 'Two pays on Friday' }),
      invoice('part', 'INV-3', { status: 'partially_paid', customer_id: 'cust-c', total_amount: 250, subtotal: 300, discount_total: 50, discount_voucher_id: 'v-old', paid_amount: 100, locked_at: null }),
      invoice('gone', 'INV-4', { status: 'cancelled', total_amount: 60, subtotal: 60, paid_amount: 60 }),
      invoice('swap', 'INV-5', { is_exchange: true, total_amount: 0, paid_amount: 0, exchange_credit_total: 100, store_id: 'closed-store', locked_at: `${D}T03:00:00Z` }),
      invoice('promo', 'INV-6', { total_amount: 500, subtotal: 500, paid_amount: 500 }),
    ],
    invoice_items: [line('l-one', 'one'), line('l-two', 'two', { unit_price: 80, line_total: 80 }), line('l-part', 'part', { quantity: 3, line_total: 300 }), line('l-gone', 'gone', { unit_price: 60, line_total: 60 }),
      line('l-swap', 'swap'), line('l-promo', 'promo', { line_kind: 'promotion', product_id: null, promotion_id: 'p-set', item_name_snapshot: 'Made-up Set', unit_price: 500, line_total: 500 })],
    invoice_payments: [pay('pay-one', 'one', 100), pay('pay-part', 'part', 100, 'wallet', 'Paid Credit'), pay('pay-gone', 'gone', 60), pay('pay-promo-1', 'promo', 300), pay('pay-promo-2', 'promo', 200, 'card', 'Card')],
    invoice_service_staff: [{ invoice_id: 'one', staff_id: 'ann' }],
    invoice_refunds: [{ id: 'r-part', invoice_id: 'part', payment_id: 'pay-part', amount: 20, credit_returned: 20, created_at: `${D}T04:00:00Z`, reason: 'Made up' }],
    invoice_revisions: [{ id: 'rev-1', invoice_id: 'one', revision_no: 1, edited_by: 'olive', edit_reason: 'A typing mistake', edited_at: `${D}T05:00:00Z` }],
    invoice_promotion_selections: [{ id: 'sel-1', invoice_item_id: 'l-promo', group_id: 'g-1', product_id: 'oil', quantity: 1 }],
    customers: [
      { id: 'cust-a', full_name: 'Aria Made-Up', phone: '+61491570156', email: 'aria@example.invalid', referred_by: null, date_of_birth: null, notes: null, ...live },
      { id: 'cust-b', full_name: 'Bram Made-Up', phone: 'LEGACY-NO-PHONE-CUST-000002', email: null, referred_by: null, date_of_birth: null, notes: null, ...live },
      { id: 'cust-c', full_name: 'Cleo Made-Up', phone: '+61491570157', email: null, referred_by: 'cust-a', date_of_birth: null, notes: null, ...live },
    ],
    stores: [{ id: 'orchard', name: 'Made-up Orchard', code: 'MO', ...live }, { id: 'marina', name: 'Made-up Marina', code: 'MM', ...live }, { id: 'closed-store', name: 'Closed Store', code: 'CS', is_active: false, deleted_at: null }],
    payment_methods: [{ id: 'cash', name: 'Cash', is_wallet_credit: false, ...live }, { id: 'card', name: 'Card', is_wallet_credit: false, ...live }, { id: 'wallet', name: 'Paid Credit', is_wallet_credit: true, ...live }],
    profiles: PEOPLE,
    products: [{ id: 'soap', name: 'Made-up Soap', sku: 'SOAP', product_type: 'own', ...live }, { id: 'oil', name: 'Made-up Oil', sku: 'OIL', product_type: 'own', ...live }],
    store_product_prices: [{ id: 'sp-1', store_id: 'orchard', product_id: 'soap', selling_price: 100, member_price: 100, availability: 'available', ...live }],
    vouchers: [{ id: 'v-now', name: 'Made-up Voucher', code: 'NOW', ...live }, { id: 'v-old', name: 'Old Voucher', code: 'OLD', is_active: false, deleted_at: null }],
    promotions: [{ id: 'p-set', name: 'Made-up Set', ...live }], promotion_choice_groups: [{ id: 'g-1', promotion_id: 'p-set', name: 'Choose one' }],
    promotion_items: [{ id: 'pi-1', promotion_id: 'p-set', product_id: 'soap', quantity: 2 }], promotion_choice_options: [{ id: 'o-1', group_id: 'g-1', product_id: 'oil' }],
    store_inventory: [{ store_id: 'orchard', product_id: 'soap', current_qty: 9 }], special_products: [], unlimited_therapy_packages: [], unlimited_therapy_store_prices: [],
    voucher_store_prices: [], promotion_store_prices: [], therapy_services: [], therapy_service_stores: [], suppliers: [], product_suppliers: [], class_vouchers: [],
    special_sales: [], rentals: [], warehouses: [{ id: 'main', name: 'Main Warehouse', ...live }],
  };
}

/** What the page's functions answer from these tables. */
export function madeUpFunctions(t, role) {
  const inv = id => t.invoices.find(i => i.id === id);
  const manages = role === 'owner' || role === 'manager';
  return {
    invoice_list_page(a) {
      const rows = t.invoices.filter(i => !i.deleted_at && (!a.p_status || i.status === a.p_status) && (!a.p_search || `${i.invoice_no}`.toLowerCase().includes(a.p_search.toLowerCase())))
        .sort((x, y) => (x.invoice_no < y.invoice_no ? 1 : -1));
      const sum = k => rows.reduce((s, r) => s + Number(r[k]), 0);
      // The list's own narrow shape (324): no notes, no discount, no flags.
      const narrow = r => pick(r, 'id,invoice_no,store_id,customer_id,status,total_amount,paid_amount,business_date,created_at,edit_count,credit_paid,money_paid');
      return { rows: rows.slice(a.p_offset, a.p_offset + a.p_limit).map(r => ({ ...narrow(r), customer_name: t.customers.find(c => c.id === r.customer_id)?.full_name })), total: rows.length,
        pages: Math.ceil(rows.length / a.p_limit), limit: a.p_limit, summary: { matching: rows.length, total_amount: sum('total_amount'), outstanding: 0, paid: sum('paid_amount') } };
    },
    invoice_events: a => a.p_invoice_ids.map(id => ({ invoice_id: id, event_name: id === 'one' ? 'Made-up Fair' : null })),
    invoice_list_goods_out: a => a.p_invoice_ids.filter(id => id === 'two').map(id => ({ invoice_id: id, quantity: 2 })),
    my_assigned_store_id: () => (role === 'staff' ? 'orchard' : null),
    my_assigned_stores: () => (role === 'staff' ? [{ store_id: 'orchard', store_name: 'Made-up Orchard', is_default: true }] : []),
    active_foc_reasons: () => [{ id: 'gift', name: 'A gift' }],
    active_affiliates_for_picker: () => [{ affiliate_id: 'aff-1', customer_id: 'cust-a', full_name: 'Aria Made-Up', phone: '+61491570156', store_id: null }, { affiliate_id: 'aff-2', customer_id: 'cust-d', full_name: 'Dana Made-Up', phone: null, store_id: null }],
    invoice_display_names: a => ({ customer_name: t.customers.find(c => c.id === inv(a.p_invoice_id)?.customer_id)?.full_name, store_name: t.stores.find(s => s.id === inv(a.p_invoice_id)?.store_id)?.name,
      created_by_name: 'Ann Staff', names: { soap: 'Made-up Soap', oil: 'Made-up Oil' }, lines: {}, service_staff: a.p_invoice_id === 'one' ? [{ id: 'ann', name: 'Ann Staff', work_phone: null }] : [] }),
    invoice_goods_status: a => ({ invoice_id: a.p_invoice_id, invoice_no: inv(a.p_invoice_id)?.invoice_no, status: inv(a.p_invoice_id)?.status, store_id: inv(a.p_invoice_id)?.store_id, open: a.p_invoice_id === 'two', required_total: 1, collected_total: 0, to_collect_total: 1, out_total: 0,
      can_hand_over: a.p_invoice_id === 'two', can_record_return: false, products: [{ product_id: 'soap', name: 'Made-up Soap', required: 1, collected: 0, to_collect: 1, out: 0, in_store: 9, via: [] }], history: [], specials: [] }),
    invoice_bill_to_source: a => `Source of ${a.p_invoice_id}`,
    invoice_payment_credit_sources: a => (a.p_invoice_id === 'part' ? { 'pay-part': ['Credit Package'] } : {}),
    invoice_financial_position: a => { const i = inv(a.p_invoice_id); const closed = i.status === 'cancelled';
      return { status: i.status, total: i.total_amount, net_received: i.paid_amount, outstanding: closed ? 0 : i.total_amount - i.paid_amount, refund_due: closed ? i.paid_amount : 0, refunded: 0 }; },
    invoice_event_guests: a => (a.p_invoice_id === 'one' ? { event: { event_id: 'fair', event_name: 'Made-up Fair', source: 'event_day' }, lines: [] } : { event: null, lines: [] }),
    exchange_invoice_details: a => (inv(a.p_invoice_id)?.is_exchange ? { found: true, exchange_no: 'EXC-9', original_invoice_no: 'INV-0', returned_items: [], replacement_items: [], net_topup: 0 } : { found: false }),
    invoice_action_plan: () => ({ overrides: [], lines: [], sources: [] }),
    invoice_effective_affiliate: a => (a.p_invoice_id === 'two' ? { found: true, has_affiliate: true, source: 'customer', affiliate_id: 'aff-1', full_name: 'Aria Made-Up', is_registered_affiliate: true, is_active_affiliate: true } : { found: true, has_affiliate: false }),
    invoice_revision_history: a => (a.p_invoice_id === 'one' ? [{ revision_no: 1, edited_at: `${D}T05:00:00Z`, edited_by_name: 'Olive Owner', old_total: 90, from_status: 'paid', edit_reason: 'A typing mistake' }] : []),
    invoice_request_status: a => (a.p_invoice_id === 'part' ? { invoice_id: 'part', pending: true, request: { action: 'refund', requested_at: `${D}T06:00:00Z`, requested_by: 'Ann Staff' } } : { invoice_id: a.p_invoice_id, pending: false, request: null }),
    customer_credit_balances: a => ({ customer_id: a.p_customer_id, available_total: a.p_customer_id === 'cust-b' ? 30 : 0, categories: { paid: a.p_customer_id === 'cust-b' ? 30 : 0 } }),
    invoice_wallet_availability: a => ({ invoice_id: a.p_invoice_id, customer_id: inv(a.p_invoice_id)?.customer_id, methods: [] }),
    invoice_credit_receivers: a => ({ invoice_id: a.p_invoice_id, customer_id: inv(a.p_invoice_id)?.customer_id, lines: [] }),
    staff_may_correct_invoice: () => true,
    invoice_refund_options: a => ({ financial: madeUpFunctions(t, role).invoice_financial_position(a), lines: [], benefits: [], sources: [], stock: [], review_notes: [`Figures of ${a.p_invoice_id}`] }),
    invoice_rentals_awaiting_return: a => { if (!manages) throw { code: '42501', message: 'Owners and Managers only' }; return a.p_invoice_id === 'gone' ? [{ rental_id: 'rent-1', rental_no: 'R-1', item: 'Made-up Machine', quantity: 1 }] : []; },
    invoice_benefit_review_options: () => { if (!manages) throw { code: 'P0001', message: 'Owners and Managers only' }; return { lines: [] }; },
    document_links: a => { if (!manages) throw { code: '42501', message: 'Owners and Managers only' }; return a.p_doc_id === 'one' ? [{ send_id: 's', pdf_path: 'made-up.pdf', sent_at: `${D}T07:00:00Z`, channel: 'whatsapp', sent_to: null, sent_by_name: 'Ann Staff', status: 'sent', copy_present: true, withdrawn_at: null, withdrawn_by_name: null }] : []; },
    events_list: () => [], legacy_reward_voucher_options: () => [], credit_packages_for_store: () => [], premium_bundles_for_store: () => [], event_ticket_options_for_sale: () => [], invoice_transferable_benefits: () => [],
    record_document_printed: () => null, commission_basis_lines: () => null,
  };
}

const pick = (row, columns) => Object.fromEntries(columns.split(',').map(c => [c, row[c] ?? null]));
const by = (rows, k) => [...rows].sort((a, b) => (a[k] < b[k] ? -1 : 1));

/** The combined functions of 571, as CONTRACT.md writes them, over the same tables and functions. */
export function madeUpViews(t, f) {
  const active = (name, order = 'name') => by(t[name].filter(r => r.is_active && !r.deleted_at), order);
  const there = name => t[name].filter(r => !r.deleted_at);
  return {
    app_lists: () => ({
      stores: () => active('stores'), products: () => active('products'), payment_methods: () => active('payment_methods'),
      wallet_method_ids: () => t.payment_methods.filter(m => m.is_wallet_credit).map(m => ({ id: m.id })),
      store_product_prices: () => there('store_product_prices'), vouchers: () => active('vouchers'), promotions: () => active('promotions'),
      promotion_choice_groups: () => t.promotion_choice_groups, promotion_items: () => t.promotion_items, promotion_choice_options: () => t.promotion_choice_options,
      store_inventory: () => t.store_inventory, profiles_active: () => t.profiles.filter(p => p.is_active).map(p => pick(p, 'id,full_name,role,work_phone,is_active')),
      my_assigned_store_id: f.my_assigned_store_id, my_assigned_stores: f.my_assigned_stores, special_products: () => active('special_products'),
      therapy_packages: () => active('unlimited_therapy_packages', 'duration_months'), therapy_store_prices: () => there('unlimited_therapy_store_prices'),
      voucher_store_prices: () => there('voucher_store_prices'), promotion_store_prices: () => there('promotion_store_prices'), active_foc_reasons: f.active_foc_reasons,
      therapy_services: () => by(t.therapy_services.filter(s => s.is_active), 'name'), therapy_service_stores: () => t.therapy_service_stores,
      suppliers: () => by(t.suppliers, 'name').map(s => pick(s, 'id,name,phone,is_active,deleted_at')), product_suppliers: () => t.product_suppliers, class_vouchers: () => t.class_vouchers,
    }),
    invoice_list_view(a) {
      const page = f.invoice_list_page(a), ids = page.rows.map(r => r.id);
      const open = page.rows.filter(r => ['draft', 'unpaid', 'partially_paid'].includes(r.status)).map(r => r.id);
      return { page: () => page, phones: () => t.customers.filter(c => page.rows.some(r => r.customer_id === c.id)).map(c => pick(c, 'id,phone')),
        payment_methods: () => t.invoice_payments.filter(p => ids.includes(p.invoice_id)).map(p => ({ invoice_id: p.invoice_id, payment_methods: p.payment_methods })),
        events: () => f.invoice_events({ p_invoice_ids: ids }), goods_out: () => (open.length ? f.invoice_list_goods_out({ p_invoice_ids: open }) : []) };
    },
    invoice_open({ p_invoice_id }) {
      const a = { p_invoice_id }, inv = t.invoices.find(i => i.id === p_invoice_id) ?? null;
      const of = name => t[name].filter(r => r.invoice_id === p_invoice_id);
      const position = () => f.invoice_financial_position(a);
      return {
        invoice: () => inv, names: () => f.invoice_display_names(a), goods: () => f.invoice_goods_status(a), bill_to: () => f.invoice_bill_to_source(a), payment_sources: () => f.invoice_payment_credit_sources(a),
        items: () => of('invoice_items'), payments: () => of('invoice_payments'), service_staff: () => of('invoice_service_staff').map(s => pick(s, 'staff_id')), financial: position, event_guests: () => f.invoice_event_guests(a),
        refunds: () => of('invoice_refunds').map(r => pick(r, 'id,payment_id,amount,credit_returned,created_at,reason')),
        promotion_items: () => t.promotion_items.filter(p => of('invoice_items').some(i => i.line_kind === 'promotion' && i.promotion_id === p.promotion_id)),
        promotion_selections: () => t.invoice_promotion_selections.filter(s => of('invoice_items').some(i => i.id === s.invoice_item_id)),
        vouchers: () => t.vouchers.filter(v => v.id === inv?.discount_voucher_id || of('invoice_items').some(i => i.line_voucher_id === v.id)),
        exchange: () => (inv?.is_exchange ? f.exchange_invoice_details(a) : null), revisions: () => of('invoice_revisions').sort((x, y) => y.revision_no - x.revision_no),
        customer: () => t.customers.filter(c => c.id === inv?.customer_id).map(c => pick(c, 'id,full_name,phone,email,referred_by,date_of_birth')),
        effective_affiliate: () => f.invoice_effective_affiliate(a), revision_history: () => f.invoice_revision_history(a), request: () => f.invoice_request_status(a),
        credit_balances: () => (inv?.customer_id ? f.customer_credit_balances({ p_customer_id: inv.customer_id }) : null), wallet_availability: () => (inv?.customer_id ? f.invoice_wallet_availability(a) : null),
        credit_receivers: () => (inv?.customer_id && !['paid', 'cancelled', 'refunded', 'completed_foc'].includes(inv.status) ? f.invoice_credit_receivers(a) : null),
        cancel_plan: () => (position().status === 'cancelled' && position().refund_due > 0.005 ? f.invoice_action_plan({ ...a, p_action: 'cancel', p_lines: [] }) : null),
        refund_options: () => f.invoice_refund_options(a), waiting_sales: () => of('special_sales'), waiting_rentals: () => of('rentals'), staff_may_correct: () => f.staff_may_correct_invoice(a),
        rentals_awaiting_return: () => f.invoice_rentals_awaiting_return(a), benefit_review: () => f.invoice_benefit_review_options(a), document_links: () => f.document_links({ p_doc_kind: 'invoice', p_doc_id: p_invoice_id }),
        warehouses: () => by(there('warehouses'), 'name').map(w => pick(w, 'id,name')),
      };
    },
  };
}

let times = 0;
/** The real page in jsdom, with that database behind it, as a browser has it that was just opened; `plugins` for esbuild. */
export async function invoicesPage(plugins = []) {
  const dom = setupDom();
  const mod = await bundle(`
    export const opened = ${times += 1};
    import React from 'react';
    export { default as InvoicesPage } from './src/pages/InvoicesPage';
    export { forgetAbsent } from './src/lib/partReads';
    export { MemoryRouter } from 'react-router-dom';
    export { createRoot } from 'react-dom/client';
    export { act } from 'react';
    export { React };
  `, { stubAuth: true, plugins });
  const d = driver(mod, dom);
  return {
    d, dom, mod,
    /** Open the page as `role`. `with571: false`: a database without the combined functions. */
    async open({ role = 'owner', with571 = true, tables = madeUpTables(), at = '/invoices', change } = {}) {
      mod.forgetAbsent();
      const rpc = madeUpFunctions(tables, role);
      const db = road({ tables, rpc, views: with571 ? madeUpViews(tables, rpc) : {} });
      change?.(db);
      globalThis.__supabase = db.client;
      const me = PEOPLE.find(p => p.role === role);
      globalThis.__auth = { profile: me, assignments: [], session: { user: { id: me.id } }, user: { id: me.id } };
      await d.mount(mod.React.createElement(mod.MemoryRouter, { initialEntries: [at] }, mod.React.createElement(mod.InvoicesPage)));
      return db;
    },
    /** What a person sees, spaces put together. */
    seen: () => document.body.textContent.replace(/\s+/g, ' ').trim(),
    /** The rows of the list, as text. */
    rows: () => [...document.querySelectorAll('.table-wrap table tbody tr')].map(r => r.textContent.replace(/\s+/g, ' ').trim()),
  };
}
