// 571: the nine combined reads and the customer box against the page's own separate reads, both through a real PostgREST, for every kind
// of login: the same data, columns, order and errors. (faster-reads-571.sql asks the same inside the database.)
//
// A disposable local PostgREST (its own secret, never a hosted project's) on a database with 571, with rows in it. rows-571.sql makes
// those for the parts that are seldom filled (goods taken early, items waiting for a warehouse, copies of invoices sent):
//   POSTGREST_URL=http://127.0.0.1:5502 POSTGREST_SECRET_FILE=/path/to/its/secret node scripts/speed/tests/combined-reads-571.mjs [open,list,lists,sales,cards,special,event,exchanges,report,box]
// WHO=staff,owner only for these logins; PARTS=1 also says for each part how often it had rows / was empty / was refused.
import { readFileSync } from 'node:fs';
import { createHmac, createHash } from 'node:crypto';
const base = process.env.POSTGREST_URL ?? 'http://127.0.0.1:5502';
if (!/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(base)) throw new Error('only a local PostgREST');
const secret = readFileSync(process.env.POSTGREST_SECRET_FILE, 'utf8').trim();   // the local server's own; never printed
const b64 = v => Buffer.from(typeof v === 'string' ? v : JSON.stringify(v)).toString('base64url');
const token = (sub, role = 'authenticated') => { const now = Math.floor(Date.now() / 1000); const b = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ ...(sub ? { sub } : {}), role, aud: 'authenticated', iat: now, exp: now + 7200 })}`; return `${b}.${createHmac('sha256', secret).update(b).digest('base64url')}`; };
const nothing = '00000000-0000-4000-8000-000000000571', md5 = t => createHash('md5').update(t).digest('hex');
let who = null, tok = null;
async function ask(method, path, body, headers = {}) {
  const r = await fetch(base + path, { method, headers: { ...(tok ? { authorization: 'Bearer ' + tok } : {}), 'content-type': 'application/json', ...headers }, body: body === undefined ? undefined : JSON.stringify(body) });
  const t = await r.text(); let j = null; try { j = t ? JSON.parse(t) : null; } catch { j = t; }
  if (headers.prefer === 'count=exact') return r.ok ? { data: Number(r.headers.get('content-range')?.split('/')[1]), error: null } : { data: null, error: { code: j?.code, message: j?.message } };
  return r.ok ? { data: j, error: null } : { data: null, error: { code: j?.code, message: j?.message } };
}
// as supabase-js builds them: select without its spaces, filters as parameters
const get = (table, select, q = {}) => { const p = new URLSearchParams(); p.set('select', select.replace(/\s+/g, '')); for (const [k, v] of Object.entries(q)) p.append(k, v); return ask('GET', `/${table}?${p}`); };
const rpc = (fn, args = {}) => ask('POST', `/rpc/${fn}`, args);
const count = (table, q) => { const p = new URLSearchParams({ select: 'id', ...q }); return ask('HEAD', `/${table}?${p}`, undefined, { prefer: 'count=exact' }); };
const all = async (table, select = '*', q = {}, order = ['id']) => { const rows = []; for (let o = 0; ; o += 1000) { const r = await get(table, select, { ...q, order: order.map(c => c + '.asc').join(','), offset: o, limit: 1000 }); if (r.error) return r; rows.push(...r.data); if (r.data.length < 1000) return { data: rows, error: null }; } };
const list = ids => `in.(${ids.join(',')})`;
const none = { data: [], error: null }, nul = { data: null, error: null };
const same = (a, b) => { if (a === b) return true; if (typeof a !== typeof b || a === null || b === null || typeof a !== 'object') return false; if (Array.isArray(a) !== Array.isArray(b)) return false; const ka = Object.keys(a), kb = Object.keys(b); return ka.length === kb.length && ka.every(k => k in b && same(a[k], b[k])); };
const columns = (a, b) => { const f = r => Array.isArray(r?.data) && r.data[0] && typeof r.data[0] === 'object' ? Object.keys(r.data[0]).join() : ''; return f(a) === f(b); };
let compared = 0, refused = 0, empty = 0, bad = 0; const seen = {};
function check(label, part, want, got, norm = x => x) {
  compared++; if (want.error) refused++; else if (want.data === null || (Array.isArray(want.data) && !want.data.length)) empty++;
  const s = seen[part] ??= { data: 0, empty: 0, refused: 0 }; if (want.error) s.refused++; else if (want.data === null || (Array.isArray(want.data) && !want.data.length)) s.empty++; else s.data++;
  if (got === undefined || !same(norm(want.data), norm(got.data)) || !same(want.error, got.error) || !columns(want, got)) { bad++; if (bad <= 12) console.log(`DIFFERENT  ${who}  ${label}  ${part}\n   separate: ${JSON.stringify(want)?.slice(0, 260)}\n   combined: ${JSON.stringify(got)?.slice(0, 260)}`); }
}
const byId = d => Array.isArray(d) ? [...d].sort((a, b) => (a.id < b.id ? -1 : 1)) : d;
const byInvoice = d => { if (!Array.isArray(d)) return d; const m = {}; for (const r of d) (m[r.invoice_id] ??= []).push(r); return m; };   // the page files them by invoice: the order inside one counts
const byKey = d => Array.isArray(d) ? d.map(r => JSON.stringify(r)).sort() : d;
async function invoiceOpen(id) {
  const c = await rpc('invoice_open', { p_invoice_id: id }); if (c.error) return check(id, '(the call)', nul, c);
  const e = {}, one = [];
  const run = (k, p) => one.push(p.then(r => { e[k] = r; }));
  const inv = await get('invoices', '*', { id: `eq.${id}` }); const row = inv.data?.[0] ?? null; e.invoice = inv.error ? inv : { data: row, error: null };
  const i = { p_invoice_id: id };
  run('names', rpc('invoice_display_names', i)); run('goods', rpc('invoice_goods_status', i)); run('bill_to', rpc('invoice_bill_to_source', i)); run('payment_sources', rpc('invoice_payment_credit_sources', i));
  run('payments', get('invoice_payments', '*', { invoice_id: `eq.${id}` })); run('service_staff', get('invoice_service_staff', 'staff_id', { invoice_id: `eq.${id}` })); run('event_guests', rpc('invoice_event_guests', i));
  run('refunds', get('invoice_refunds', 'id,payment_id,amount,credit_returned,created_at,reason', { invoice_id: `eq.${id}` })); run('effective_affiliate', rpc('invoice_effective_affiliate', i)); run('revision_history', rpc('invoice_revision_history', i)); run('request', rpc('invoice_request_status', i));
  run('revisions', get('invoice_revisions', 'id, invoice_id, revision_no, edited_by, edit_reason, edited_at', { invoice_id: `eq.${id}`, order: 'revision_no.desc' }));
  run('staff_may_correct', rpc('staff_may_correct_invoice', i)); run('refund_options', rpc('invoice_refund_options', i)); run('rentals_awaiting_return', rpc('invoice_rentals_awaiting_return', i)); run('benefit_review', rpc('invoice_benefit_review_options', i)); run('document_links', rpc('document_links', { p_doc_kind: 'invoice', p_doc_id: id }));
  const cols = 'id,status,warehouse_id,source_store_id,invoice_item_id,special_products(name)'; run('waiting_sales', get('special_sales', `${cols},sale_no`, { invoice_id: `eq.${id}` })); run('waiting_rentals', get('rentals', `${cols},rental_no`, { invoice_id: `eq.${id}` }));
  run('warehouses', get('warehouses', 'id,name', { deleted_at: 'is.null', order: 'name.asc' }));
  e.items = await get('invoice_items', '*', { invoice_id: `eq.${id}` }); e.financial = await rpc('invoice_financial_position', i);
  const its = e.items.data ?? []; const promo = its.filter(x => x.line_kind === 'promotion' && x.promotion_id).map(x => x.promotion_id), vs = [...new Set([...its.map(x => x.line_voucher_id), row?.discount_voucher_id].filter(Boolean))];
  run('promotion_items', promo.length ? get('promotion_items', '*', { promotion_id: list(promo) }) : Promise.resolve(none)); run('promotion_selections', its.length ? get('invoice_promotion_selections', '*', { invoice_item_id: list(its.map(x => x.id)) }) : Promise.resolve(none)); run('vouchers', vs.length ? get('vouchers', '*', { id: list(vs) }) : Promise.resolve(none));
  run('exchange', row?.is_exchange ? rpc('exchange_invoice_details', i) : Promise.resolve(nul));
  run('cancel_plan', e.financial.error ? Promise.resolve(e.financial) : e.financial.data?.status === 'cancelled' && Number(e.financial.data?.refund_due ?? 0) > 0.005 ? rpc('invoice_action_plan', { ...i, p_action: 'cancel', p_lines: [] }) : Promise.resolve(nul));
  const cu = row?.customer_id; run('customer', cu ? get('customers', 'id, full_name, phone, email, referred_by, date_of_birth', { id: list([cu]) }) : Promise.resolve(none)); run('credit_balances', cu ? rpc('customer_credit_balances', { p_customer_id: cu }) : Promise.resolve(nul)); run('wallet_availability', cu ? rpc('invoice_wallet_availability', i) : Promise.resolve(nul));
  run('credit_receivers', cu && !['paid', 'cancelled', 'refunded', 'completed_foc'].includes(row.status) ? rpc('invoice_credit_receivers', i) : Promise.resolve(nul));
  await Promise.all(one); const grouped = f => d => { if (!Array.isArray(d)) return d; const m = {}; for (const r of d) (m[r[f]] ??= []).push(r); return m; }, sets = d => d && Object.fromEntries(Object.entries(d).map(([k, v]) => [k, ['lines', 'sources', 'stock', 'benefits', 'therapy_sessions'].includes(k) ? byKey(v) : v]));
  // read by a list of ids, or put together without an order: today's own read gives two orders, by the plan the server picks
  const loose = { promotion_items: grouped('promotion_id'), promotion_selections: grouped('invoice_item_id'), vouchers: byId, refund_options: sets };
  for (const k of Object.keys(e)) check(id, k, e[k], c.data[k], loose[k]); if (Object.keys(c.data).length !== Object.keys(e).length) check(id, '(number of parts)', { data: Object.keys(e).length }, { data: Object.keys(c.data).length });
}
async function listView(a) {
  const c = await rpc('invoice_list_view', a); if (c.error) return check(JSON.stringify(a), '(the call)', nul, c); const L = JSON.stringify(a);
  const page = await rpc('invoice_list_page', a); check(L, 'page', page, c.data.page); const rows = page.data?.rows ?? []; const ids = rows.map(r => r.id), cu = [...new Set(rows.map(r => r.customer_id).filter(Boolean))], open = rows.filter(r => ['draft', 'unpaid', 'partially_paid'].includes(r.status)).map(r => r.id);
  check(L, 'phones', cu.length ? await get('customers', 'id, phone', { id: list(cu) }) : none, c.data.phones, byId);
  check(L, 'payment_methods', ids.length ? await get('invoice_payments', 'invoice_id, payment_methods(name)', { invoice_id: list(ids) }) : none, c.data.payment_methods, byInvoice);
  check(L, 'events', ids.length ? await rpc('invoice_events', { p_invoice_ids: ids }) : none, c.data.events, byKey); check(L, 'goods_out', open.length ? await rpc('invoice_list_goods_out', { p_invoice_ids: open }) : none, c.data.goods_out, byKey);
}
const act = { deleted_at: 'is.null', is_active: 'eq.true' }, byName = { order: 'name.asc' };
async function appLists() {
  const c = await rpc('app_lists', { p_parts: null }); if (c.error) return check('all', '(the call)', nul, c); const e = {}, run = [];
  const add = (k, p) => run.push(Promise.resolve(p).then(r => { e[k] = r; }));
  add('stores', get('stores', '*', { ...act, ...byName })); add('stores_all', get('stores', '*', byName)); add('products', get('products', '*', { ...act, ...byName })); add('product_costs', get('products', 'id,default_cost_price')); add('payment_methods', get('payment_methods', '*', { ...act, ...byName })); add('wallet_method_ids', get('payment_methods', 'id', { is_wallet_credit: 'eq.true' }));
  add('store_product_prices', all('store_product_prices', '*', { deleted_at: 'is.null' })); add('store_prices_active', get('store_product_prices', 'store_id,product_id,selling_price,is_active', { is_active: 'eq.true' })); add('store_price_pairs', all('store_product_prices', 'store_id,product_id', act)); add('vouchers', get('vouchers', '*', { ...act, ...byName })); add('promotions', get('promotions', '*', { ...act, ...byName }));
  for (const t of ['promotion_choice_groups', 'promotion_items', 'promotion_choice_options', 'therapy_service_stores']) add(t, get(t, '*')); add('store_inventory', get('store_inventory', 'store_id,product_id,current_qty')); add('warehouse_inventory', get('warehouse_inventory', 'warehouse_id,product_id,current_qty')); add('profiles_active', get('profiles', 'id,full_name,role,work_phone,is_active', act)); add('profile_names', get('profiles', 'id,full_name'));
  add('my_assigned_store_id', rpc('my_assigned_store_id')); add('my_assigned_stores', rpc('my_assigned_stores')); add('special_products', get('special_products', '*', { ...act, ...byName })); add('therapy_packages', get('unlimited_therapy_packages', '*', { ...act, order: 'duration_months.asc' })); add('therapy_store_prices', get('unlimited_therapy_store_prices', '*', { deleted_at: 'is.null' })); add('voucher_store_prices', get('voucher_store_prices', '*', { deleted_at: 'is.null' })); add('promotion_store_prices', get('promotion_store_prices', '*', { deleted_at: 'is.null' }));
  add('active_foc_reasons', rpc('active_foc_reasons')); add('therapy_services', get('therapy_services', '*', { is_active: 'eq.true', ...byName })); add('suppliers', get('suppliers', 'id,name,phone,is_active,deleted_at', byName)); add('product_suppliers', get('product_suppliers', 'product_id,supplier_id')); add('class_vouchers', get('class_vouchers', 'voucher_id')); add('warehouses', get('warehouses', '*', { ...act, ...byName }));
  add('exchange_affiliates', get('customer_affiliates', 'id, customer_id, status, manually_suspended', { deleted_at: 'is.null' }).then(async r => { if (r.error) return r; const p = r.data.length ? await get('customers', 'id, full_name, phone', { id: list([...new Set(r.data.map(x => x.customer_id))]) }) : none; const m = new Map((p.data ?? []).map(x => [x.id, x])); return { data: r.data.map(x => ({ ...x, customer: m.has(x.customer_id) ? { full_name: m.get(x.customer_id).full_name, phone: m.get(x.customer_id).phone } : null })), error: null }; }));
  add('my_store_staff', rpc('my_assigned_stores').then(r => r.data?.length === 1 ? rpc('store_commission_staff', { p_store_id: r.data[0].store_id }) : none));
  await Promise.all(run); for (const k of Object.keys(e)) check('all', k, e[k], c.data[k]); if (Object.keys(c.data).length !== Object.keys(e).length) check('all', '(number of parts)', { data: Object.keys(e).length }, { data: Object.keys(c.data).length });
}
async function salesView(a) {
  const c = await rpc('dashboard_sales_view', a), L = JSON.stringify(a); if (c.error) return check(L, '(the call)', nul, c); const { p_store_id, ...b } = a;
  check(L, 'sales', await rpc('dashboard_sales', a), c.data.sales); check(L, 'by_store', await rpc('dashboard_sales_by_store', b), c.data.by_store); check(L, 'credit', await rpc('dashboard_credit_spend', a), c.data.credit); check(L, 'credit_by_store', await rpc('dashboard_credit_by_store', b), c.data.credit_by_store);
}
async function cards(from, to) {
  const c = await rpc('dashboard_cards', { p_parts: null, p_foc_from: from, p_foc_to: to }); if (c.error) return check('cards', '(the call)', nul, c); const e = {};
  e.transfers_pending = await count('transfer_requests', { status: 'eq.pending' }); e.approvals_pending = await count('approval_requests', { request_type: 'in.(invoice_refund,invoice_cancel,adjustment)', status: 'eq.pending' }); e.summary = await rpc('dashboard_summary'); e.today = await rpc('dashboard_sales', { p_period: 'day' });
  for (const t of ['products', 'warehouses', 'stores']) e[t + '_count'] = await count(t, { deleted_at: 'is.null' }); e.rentals = await all('rentals', 'id,status,expected_return_date', { status: 'in.(paid,active)' }); e.transfer_alerts = await rpc('transfer_receipt_alerts'); e.customer_sources = await rpc('report_customer_sources', { p_from: null, p_to: null }); e.negative_stock = await rpc('tiktok_negative_stock_alerts'); e.alerts = await rpc('dashboard_alerts_summary'); e.foc_lines = await rpc('report_foc_lines', { p_from: from, p_to: to, p_store_id: null }); e.store_names = await get('stores', 'id,name');
  const [wh, st, pr, ws, ss] = await Promise.all([all('warehouse_inventory'), all('store_inventory'), all('products', 'id,name,sku'), all('warehouses', 'id,name'), all('stores', 'id,name')]); const P = new Map(pr.data.map(x => [x.id, x])), W = new Map(ws.data.map(x => [x.id, x.name])), S = new Map(ss.data.map(x => [x.id, x.name])); const low = [];
  for (const [kind, rows, places, key] of [['warehouse', wh.data, W, 'warehouse_id'], ['store', st.data, S, 'store_id']]) for (const i of rows) if (i.low_stock_threshold > 0 && i.current_qty <= i.low_stock_threshold && P.get(i.product_id)) low.push({ kind, name: P.get(i.product_id).name, sku: P.get(i.product_id).sku, place: places.get(i[key]) ?? null, current_qty: i.current_qty, low_stock_threshold: i.low_stock_threshold });
  e.low_stock = { data: low, error: null };
  for (const k of Object.keys(e)) check('cards', k, e[k], c.data[k], k === 'customer_sources' || k === 'foc_lines' ? x => x : x => x); if (Object.keys(c.data).length !== Object.keys(e).length) check('cards', '(number of parts)', { data: Object.keys(e).length }, { data: Object.keys(c.data).length });
}
async function special() {
  const c = await rpc('special_page', { p_parts: null }); if (c.error) return check('special', '(the call)', nul, c); const e = {};
  e.products = await get('special_products', '*', { deleted_at: 'is.null', ...byName }); e.products_all = await get('special_products', 'id,name,product_id'); e.sales = await get('special_sales', '*', { order: 'created_at.desc' }); e.rentals = await get('rentals', '*', { order: 'created_at.desc' });
  const docs = [...(e.sales.data ?? []), ...(e.rentals.data ?? [])], cu = [...new Set(docs.map(x => x.customer_id).filter(Boolean))], iv = [...new Set(docs.flatMap(x => [x.invoice_id, x.late_fee_invoice_id]).filter(Boolean))];
  e.customers = cu.length ? await get('customers', 'id, full_name, phone, email, referred_by', { id: list(cu) }) : none; e.invoices = iv.length ? await get('invoices', 'id,invoice_no,status', { id: list(iv) }) : none;
  e.waiting = await rpc('special_docs_awaiting_fulfilment'); const w = e.waiting.data ?? []; e.waiting_marks = e.waiting.error ? e.waiting : w.length ? await rpc('special_waiting_collected', { p_doc_ids: w.map(r => r.doc_id) }) : none;
  const av = {}; for (const id of [...new Set(w.map(r => r.special_product_id))]) av[id] = await rpc('special_product_availability', { p_special_product_id: id }); e.waiting_availability = e.waiting.error ? e.waiting : { data: av, error: null }; e.products_available = await rpc('products_available_as_special');
  for (const k of Object.keys(e)) check('special', k, e[k], c.data[k], ['customers', 'invoices'].includes(k) ? byId : k === 'waiting_marks' ? byKey : x => x); if (Object.keys(c.data).length !== Object.keys(e).length) check('special', '(number of parts)', { data: Object.keys(e).length }, { data: Object.keys(c.data).length });
}
async function eventView(id) {
  const c = await rpc('event_view', { p_event_id: id }); if (c.error) return check(id, '(the call)', nul, c); const p = { p_event_id: id };
  for (const [k, f] of Object.entries({ guests: 'event_guest_list', extras: 'event_web_guest_extras', vip_places: 'event_vip_places', entry: 'event_entry', planning: 'event_planning_list', staff_notes: 'event_staff_notes_list' })) check(id, k, await rpc(f, p), c.data[k]);
}
async function exchanges() {
  const c = await rpc('exchanges_page'); if (c.error) return check('exchanges', '(the call)', nul, c); const ex = await get('product_exchanges', '*', { order: 'created_at.desc' }), cu = [...new Set((ex.data ?? []).map(x => x.customer_id).filter(Boolean))];
  check('exchanges', 'exchanges', ex, c.data.exchanges); check('exchanges', 'invoices', await get('invoices', 'id, invoice_no, exchange_id, instalment_method_id, instalment_months', { is_exchange: 'eq.true' }), c.data.invoices, byId); check('exchanges', 'stores', await get('stores', '*', { ...act, ...byName }), c.data.stores); check('exchanges', 'customers', cu.length ? await get('customers', 'id, full_name, phone, email, referred_by', { id: list(cu) }) : none, c.data.customers, byId);
}
async function report() {
  const c = await rpc('report_core'); if (c.error) return check('report', '(the call)', nul, c);
  check('report', 'invoices', await all('invoices', '*', { deleted_at: 'is.null' }), c.data.invoices); check('report', 'stores', await all('stores'), c.data.stores); check('report', 'items', await all('invoice_items', 'id,product_id,special_product_id,quantity,line_total,line_discount,invoice_id,line_kind,voucher_id,promotion_id,topup_amount,line_voucher_id'), c.data.items); check('report', 'refunds', await all('invoice_refunds', 'id,invoice_id,request_id,amount,credit_returned,outcome'), c.data.refunds);
  const rows = []; for (let o = 0; ; o += 1000) { const r = await ask('POST', `/rpc/invoice_sales_ledger?order=sales_date.asc,event_id.asc&offset=${o}&limit=1000`, {}); if (r.error) { check('report', 'ledger', r, c.data.ledger); return; } rows.push(...r.data); if (r.data.length < 1000) break; } check('report', 'ledger', { data: rows, error: null }, c.data.ledger);
}
// the customer picker: SearchSelect.tsx as it is today, against customer_picker
const { phoneSearchFilters } = await import('../../../src/lib/customers/phoneSearch.mjs');
async function picker(query) {
  const raw = query.trim().replace(/[,()]/g, ' '); const p = new URLSearchParams({ select: 'id,full_name,phone,email,notes', deleted_at: 'is.null', order: 'full_name.asc', limit: '50' });
  if (raw) { const like = `%${raw}%`, idFilter = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(raw) ? `,id.eq.${raw}` : '', phone = phoneSearchFilters(query).map(f => `,${f}`).join(''); p.append('or', `(full_name.ilike.${like},phone.ilike.${like},email.ilike.${like},notes.ilike.${like}${idFilter}${phone})`); }
  const want = await ask('GET', `/customers?${p}`), got = await rpc('customer_picker', { p_query: query, p_limit: 50 });
  // people with the same name have no order among themselves today: compare the names in order, and the people wherever the fiftieth is not such a tie
  const names = d => Array.isArray(d) ? d.map(r => r.full_name) : d; check(JSON.stringify(query).slice(0, 60), 'names in order', { data: names(want.data), error: want.error }, { data: names(got.data), error: got.error });
  const last = want.data?.length === 50 ? want.data[49].full_name : null, sure = d => Array.isArray(d) ? byId(d.filter(r => r.full_name !== last)) : d; check(JSON.stringify(query).slice(0, 60), 'people', want, got, sure);
}

// ---- the logins there are, one of each kind, and rows to ask about ----
tok = token(null, 'service_role');
const rows = async (table, select, q) => { const r = await get(table, select, q); if (r.error) throw new Error(`${table}: ${r.error.message}`); return r.data; };
const some = (list, n) => [...list].sort((a, b) => (md5(JSON.stringify(a)) < md5(JSON.stringify(b)) ? -1 : 1)).slice(0, n);
const staff = await rows('profiles', 'id,role,is_active,invitation_status,deleted_at', { order: 'created_at.asc' }), shops = await rows('user_store_assignments', 'user_id,store_id');
const on = staff.filter(p => p.is_active && !p.deleted_at && p.invitation_status !== 'pending'), people = [];
for (const role of [...new Set(staff.map(p => p.role))]) { const seenShops = new Set(); for (const p of on.filter(x => x.role === role)) { const s = shops.filter(x => x.user_id === p.id).map(x => x.store_id).sort().join(); if (!seenShops.has(s) && seenShops.size < 3) { seenShops.add(s); people.push([seenShops.size > 1 ? `${role} ${seenShops.size}` : role, p.id]); } } }
const left = staff.find(p => !p.is_active), invited = staff.find(p => p.is_active && p.invitation_status === 'pending'), affiliate = (await rows('affiliate_accounts', 'auth_user_id', { status: 'eq.claimed', auth_user_id: 'not.is.null', limit: 1 }))[0];
if (left) people.push(['who left', left.id]); if (invited) people.push(['not joined yet', invited.id]); if (affiliate) people.push(['affiliate', affiliate.auth_user_id]); people.push(['nobody', nothing]);
const invoices = await all('invoices', 'id,status,is_exchange,store_id'), events = await rows('events', 'id', { limit: 4 }), stores = [...new Set(invoices.data.map(x => x.store_id))].slice(0, 2);
const pick = []; { const n = {}; for (const r of some(invoices.data, 1e9)) { const k = r.status + r.is_exchange; if ((n[k] = (n[k] ?? 0) + 1) <= 4) pick.push(r.id); } }
for (const t of ['special_sales', 'rentals', 'invoice_refunds', 'invoice_handovers']) pick.push(...some([...new Set((await rows(t, 'invoice_id')).map(x => x.invoice_id).filter(Boolean))], 8));
pick.push(...some([...new Set((await rows('document_sends', 'doc_id', { doc_kind: 'eq.invoice', doc_id: 'not.is.null' })).map(x => x.doc_id))], 6));
pick.push(...some([...new Set((await rows('invoice_items', 'invoice_id', { line_voucher_id: 'not.is.null' })).map(x => x.invoice_id))], 4), ...some(invoices.data.filter(x => x.status === 'cancelled').map(x => x.id), 12), nothing);
const known = some((await rows('customers', 'id,full_name,phone,email,notes', { deleted_at: 'is.null', limit: 1000 })), 6), words = known.flatMap(c => [c.full_name, c.full_name?.split(' ')[0].toLowerCase(), c.phone, c.phone?.replace(/^\+65(\d{4})(\d{4})$/, '$1 $2'), c.email, c.notes?.slice(0, 12)]).filter(Boolean);
const jobs = {
  async open() { for (const id of new Set(pick)) await invoiceOpen(id); },
  async list() { for (const a of [{}, { p_limit: 200 }, { p_offset: 25 }, { p_offset: 5000 }, { p_search: words[1] ?? 'a' }, { p_search: 'a' }, { p_search: '%' }, { p_search: '\\' }, { p_status: 'partially_paid' }, { p_status: 'unpaid' }, { p_status: 'cancelled' }, { p_status: 'x' }, { p_date_mode: 'pending' }, { p_date_from: '2026-12-10', p_date_to: '2026-12-01' }, { p_date_from: '2026-12-01' }, ...stores.map(s => ({ p_store_id: s })), { p_sort_field: 'customer', p_sort_dir: 'asc' }, { p_sort_field: 'nope' },
    { p_search: null, p_status: null, p_date_mode: 'all', p_date_from: null, p_date_to: null, p_store_id: null, p_sort_field: 'created_at', p_sort_dir: 'desc', p_limit: 25, p_offset: 0 }]) await listView(a); },
  lists: appLists,
  async sales() { for (const p of ['day', 'week', 'month', 'year', 'custom', 'nonsense']) for (const s of [null, ...stores]) await salesView({ p_period: p, p_from: p === 'custom' ? '2026-11-01' : null, p_to: p === 'custom' ? '2026-12-15' : null, p_store_id: s }); await salesView({ p_period: 'custom', p_from: '2026-12-15', p_to: '2026-11-01', p_store_id: null }); await salesView({ p_period: 'custom', p_from: null, p_to: null, p_store_id: null }); },
  async cards() { await cards('2026-11-26', '2026-12-25'); await cards(null, null); }, special, async event() { for (const id of [...events.map(e => e.id), nothing]) await eventView(id); }, exchanges, report,
  async box() { for (const q of ['', '   ', 'a', 'E', '7', '%', '_', '\\', '*', 'a*n', '%%', '"', "'", ',', '(', ')', ',,', 'a,b', '+6581090000', '+65 8109 0000', '8109 0000', '6581090000', '(65) 8109-0000', '810', '8109', '0065 8109 0000', '+65', 'example.com', '@', 'မြန်မာ', '李', 'é', 'İ', 'ß', known[0]?.id, known[0]?.id.toUpperCase(), known[0]?.id.slice(0, 20), 'zzzzqq', 'x'.repeat(200), '\\%', '\\_', '\\\\', 'a\\', '{a,b}', '[a]', 'a.b', 'a:b', 'and(x', 'not.eq', 'null', '&', 'a&b=c', '#', '+', ' 5 ', '\ta\t', '\u00a0a\u00a0', '\ufeffa\u3000', '8109\u00a00000', '8１0９', '....', '++++', '12345678901234567890', 'or(a', 'ilike', ...words, ...words.map(w => ` ${w.toUpperCase()}  `), ...words.map(w => w.slice(1, 5))].filter(q => q !== undefined)) await picker(q); } };
const what = (process.argv[2] ?? Object.keys(jobs).join()).split(','); const t0 = Date.now();
for (const w of what) for (const [k, id] of people) { if (process.env.WHO && !process.env.WHO.split(',').includes(k)) continue; who = k; tok = token(id); await jobs[w](); }
for (const [name, t] of [['not signed in', null], ['the server', token(null, 'service_role')]]) for (const [f, a] of [['invoice_open', { p_invoice_id: nothing }], ['invoice_list_view', {}], ['app_lists', { p_parts: null }], ['dashboard_sales_view', {}], ['dashboard_cards', {}], ['special_page', {}], ['event_view', { p_event_id: nothing }], ['exchanges_page', {}], ['report_core', {}], ['customer_picker', { p_query: 'a' }]]) {
  who = name; tok = t; compared++; const r = await rpc(f, a); if (r.error?.code !== '42501') { bad++; console.log('NOT REFUSED', name, f, JSON.stringify(r).slice(0, 200)); } }
console.log(what.join(), `${people.length} logins (${people.map(p => p[0]).join(', ')}); compared ${compared}, refused ${refused}, empty ${empty}, DIFFERENT ${bad}, ${((Date.now() - t0) / 1000).toFixed(0)} s`);
if (process.env.PARTS) console.log(Object.entries(seen).map(([k, s]) => `${k} ${s.data}/${s.empty}/${s.refused}`).join('  '));
process.exit(bad ? 1 : 0);
