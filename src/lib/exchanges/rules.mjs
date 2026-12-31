// What the Exchanges page asks before it sends an exchange (408, 9 Oct 2026).
//
// The database decides (create_product_exchange, create_bundle_component_exchange,
// create_bundle_exchange, exchange_assert_payments, exchange_bundle_quote); these
// helpers only keep the page from offering what it would refuse, and say why.
//
//   * No Wallet method pays an exchange: the exchange copies its payments into
//     the replacement invoice and takes no credit, so a wallet "payment" marked
//     the invoice paid with nothing taken (SALES-EXTRAS-M1).
//   * Nothing is taken when nothing is due; never more than is due; a whole
//     bundle takes exactly its top-up (SALES-EXTRAS-2).
//   * A whole-bundle exchange is for one bundle whose items were not exchanged
//     on their own (SALES-EXTRAS-2, SALES-EXTRAS-4).
//   * Every payment row with an amount has a method: a row left on
//     "— Method —" was counted as received but never sent, so the server
//     recorded that money as still owed.
//   * 568 (the Owner, 24 Dec 2026, "compare today's shelf prices"): a returned
//     item counts for its price today, also when it was discounted or free, and
//     a whole bundle for its own price. The same price: nothing to pay; dearer:
//     only the difference; cheaper: nothing back. The server works it out
//     (exchange_credit_preview, exchange_bundle_preview). (424, until then: the
//     lower of today's price and what was paid.)
//   * 568: what is left to pay can be given a manual discount, with an internal
//     reason: never more than it, and none when nothing is due
//     (exchange_manual_discount checks the same).
//   * The additional charge is taken in full now; an instalment is a label on
//     that money, and the replacement invoice records it (SALES-EXTRAS-14).
//   * 424 (the Owner, 9 Oct 2026, SALES-EXTRAS-M3): an exchange typed in late
//     counts on its exchange date, never before the 1st of this month and
//     never before the original sale.
//   * 455 (the Owner, 22 Oct 2026, "Both kinds, any mix"): one list of items
//     to return, plain product lines (whole) and items of bundles (up to what
//     the bundle holds, not exchanged before) ticked together, one exchange;
//     their credit is pooled; one product type, own or third-party
//     (create_items_exchange checks the same).

const num = v => {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
};
const money = n => `S$${num(n).toFixed(2)}`;
const numOrNull = v => (v === null || v === undefined || v === '' || !Number.isFinite(Number(v)) ? null : Number(v));
const cents = n => Math.round(num(n) * 100) / 100;

/** The methods an exchange's additional payment may use: active, not deleted, never wallet credit. */
export function exchangePaymentMethods(methods) {
  return (Array.isArray(methods) ? methods : [])
    .filter(m => m && !m.is_wallet_credit && m.is_active !== false && !m.deleted_at);
}

/** The ids of the products of a bundle line already exchanged on their own. */
export function componentsExchanged(line) {
  const done = line && Array.isArray(line.component_exchanged) ? line.component_exchanged : [];
  return done.map(d => String(d?.product_id ?? '')).filter(Boolean);
}

/**
 * Why a bundle line cannot be picked in this mode, or null.
 * mode: 'bundle' (the whole bundle) or 'items' (its items, under Items).
 */
export function bundleLineBlock(line, mode) {
  if (!line) return 'Choose a bundle';
  if (line.exchanged_at) return 'already exchanged';
  if (mode !== 'bundle') return null;
  if (componentsExchanged(line).length > 0) return 'an item was already exchanged on its own: return its other items under Items';
  const qty = num(line.quantity);
  if (qty !== 1) return `${qty} bundles on this line: return its items under Items`;
  return null;
}

/**
 * What is wrong with one of the payment rows entered, or null.
 *   rows         [{ payment_method_id, amount }] as the page holds them
 *   allowedIds   the ids exchangePaymentMethods allows
 *   instalmentId the page's Instalment choice (its own fields say which real
 *                method the money comes through)
 * A row with an amount and no method would be counted as received but never
 * sent; a method outside allowedIds is wallet credit (or no longer active);
 * an amount is never negative.
 */
export function exchangePaymentRowProblem(rows, allowedIds, instalmentId) {
  const allowed = new Set((Array.isArray(allowedIds) ? allowedIds : []).map(String));
  for (const r of Array.isArray(rows) ? rows : []) {
    const amount = num(r?.amount);
    const id = r?.payment_method_id ? String(r.payment_method_id) : '';
    if (amount < 0) return 'A payment amount cannot be negative.';
    if (amount > 0 && !id) return `Choose a payment method for the ${money(amount)} entered, or remove that payment.`;
    if (id && id !== instalmentId && !allowed.has(id)) {
      return 'Choose a payment method for each payment. Redeem Products cannot pay an exchange.';
    }
  }
  return null;
}

/**
 * What is wrong with the payments entered, or null.
 *   due      what the exchange charges now (the top-up after any manual discount; 0 when nothing is due)
 *   received the sum of the amounts entered
 *   exact    a whole bundle: exactly the top-up (no instalment)
 */
export function exchangePaymentProblem({ due, received, exact }) {
  const d = Math.max(0, Math.round(num(due) * 100) / 100);
  const r = Math.round(num(received) * 100) / 100;
  if (d === 0 && r > 0) return `Nothing is due on this exchange, so no payment can be taken (${money(r)} entered). Remove the payment.`;
  if (r - d > 0.001) return `Payments (${money(r)}) are more than the ${money(d)} due.`;
  if (exact && d - r > 0.001) return `This exchange needs exactly ${money(d)} paid now (${money(r)} entered).`;
  if (!exact && d - r > 0.001) return `${money(d - r)} of the ${money(d)} due is not entered yet. All of it is taken now; an instalment only records how it is paid.`;
  return null;
}

/** 568: the most a manual discount's reason may hold (the server refuses more), as on the invoice form. */
export const EXCHANGE_DISCOUNT_REASON_MAX = 300;

/** 568: what is left to pay of the additional charge after the manual discount typed in. */
export function dueAfterDiscount(charge, discount) {
  return Math.max(0, cents(Math.max(0, num(charge)) - Math.max(0, num(discount))));
}

/**
 * 568: what is wrong with the manual discount typed in, or null.
 *   charge    the additional charge before it (0: nothing is due, so the page
 *             shows no discount and sends none)
 *   discount  the amount typed in; 0 or empty is no discount, and its reason is ignored
 */
export function exchangeDiscountProblem({ charge, discount, reason }) {
  const c = Math.max(0, cents(charge));
  if (discount === '' || discount === null || discount === undefined || Number(discount) === 0 || c === 0) return null;
  const d = Number(discount);
  if (!Number.isFinite(d) || Math.abs(d * 100 - Math.round(d * 100)) > 1e-6) return 'Enter the manual discount in dollars and cents.';
  if (d < 0) return 'The manual discount cannot be negative.';
  if (d - c > 0.001) return `The manual discount (${money(d)}) is more than the additional charge (${money(c)}).`;
  const why = String(reason ?? '').trim();
  if (!why) return 'Give the internal reason for this manual discount.';
  if (why.length > EXCHANGE_DISCOUNT_REASON_MAX) return `The reason for the manual discount can be at most ${EXCHANGE_DISCOUNT_REASON_MAX} characters.`;
  return null;
}

/**
 * A server message in the page's words (455). 408's exchange_bundle_quote (and
 * create_bundle_exchange, which raises its answer) still sends staff to
 * "Bundle component", the mode the page now calls Items.
 */
export function exchangeServerWords(text) {
  if (text == null) return text;
  return String(text)
    .replace(/with Bundle component instead/g, 'under Items instead')
    .replace(/use Bundle component/g, 'exchange item by item under Items instead')
    .replace(/Bundle component/g, 'Items');
}

/** exchange_bundle_preview's answer, with every number a number. Null for none. */
export function bundleQuoteFromRpc(data) {
  if (!data || typeof data !== 'object') return null;
  const items = list => (Array.isArray(list) ? list : []).map(i => ({
    product_id: String(i?.product_id ?? ''), name: String(i?.name ?? 'Unknown product'), quantity: num(i?.quantity),
  }));
  return {
    problem: data.problem ? exchangeServerWords(String(data.problem)) : null,
    credit: num(data.credit), replacement: num(data.replacement),
    topup: num(data.topup), nonrefundable: num(data.nonrefundable),
    // the returned bundle's price today (568: what it counts for), and what was paid
    todays_value: numOrNull(data.todays_value), paid: numOrNull(data.paid),
    returned: items(data.returned), replacement_items: items(data.replacement_items),
  };
}

/**
 * The line under the affiliate picker: what an exchange left empty is credited
 * to (exchange_original_context: affiliate, affiliate_inherited_id).
 */
export function affiliateHint(ctx) {
  const name = ctx && ctx.affiliate ? String(ctx.affiliate) : null;
  if (!name) return "No affiliate was chosen on the original sale. Left empty, this exchange is credited like the sale: to the customer's referrer, if there is one, or to nobody if the sale says None.";
  if (ctx.affiliate_inherited_id) return `Left empty, this exchange keeps the original sale's affiliate (${name}).`;
  return `Original sale: ${name} (no longer eligible), so left empty this exchange has no affiliate.`;
}

// ── 424, 568: what a returned item counts for ─────────────────────────────

const figures = x => ({ todays: numOrNull(x?.todays), paid: numOrNull(x?.paid), credit: numOrNull(x?.credit) });

/**
 * exchange_credit_preview's answer, every number a number and a missing price
 * null. Null when there is no answer (a server before 424, or an error).
 */
export function creditPreviewFromRpc(data) {
  if (!data || typeof data !== 'object' || !Array.isArray(data.lines)) return null;
  return {
    lines: data.lines.map(l => ({
      invoice_item_id: String(l?.invoice_item_id ?? ''),
      line_kind: String(l?.line_kind ?? ''),
      quantity: num(l?.quantity),
      ...figures(l),
      components: (Array.isArray(l?.components) ? l.components : []).map(c => ({
        product_id: String(c?.product_id ?? ''),
        quantity: num(c?.quantity),
        options: (Array.isArray(c?.options) ? c.options : []).map(o => ({ quantity: num(o?.quantity), ...figures(o) })),
      })),
    })),
  };
}

/** One line of the preview, or null. */
export function previewLine(preview, lineId) {
  return (preview?.lines ?? []).find(l => l.invoice_item_id === String(lineId ?? '')) ?? null;
}

/**
 * What the chosen product lines count for together: { todays, paid, credit,
 * missing }. `missing` is true when a chosen line is not in the preview or has
 * no price at this store; the credit is then null.
 */
export function productLinesCredit(preview, lineIds) {
  const ids = Array.isArray(lineIds) ? lineIds : [];
  let todays = 0, paid = 0, credit = 0, missing = false;
  for (const id of ids) {
    const l = previewLine(preview, id);
    if (!l || l.credit === null || l.todays === null) { missing = true; continue; }
    todays += l.todays; paid += l.paid ?? 0; credit += l.credit;
  }
  return { todays: cents(todays), paid: cents(paid), credit: missing ? null : cents(credit), missing };
}

/** What `qty` of one product of a bundle line counts for ({ todays, paid, credit }), or null. */
export function componentCredit(preview, lineId, productId, qty) {
  const comp = (previewLine(preview, lineId)?.components ?? []).find(c => c.product_id === String(productId ?? ''));
  const opt = (comp?.options ?? []).find(o => o.quantity === num(qty));
  return opt ? { todays: opt.todays, paid: opt.paid, credit: opt.credit } : null;
}

// ── 455: several items, plain lines and items of bundles, in one exchange ──

/**
 * What everything ticked counts for together: the plain lines (lineIds) whole
 * and each item of a bundle (picks: [{ invoice_item_id, product_id, quantity }])
 * for its quantity, pooled.
 * { todays, paid, credit, missing } as productLinesCredit: `missing` when an
 * item is not in the preview or has no price at this store (credit null).
 */
export function itemsCredit(preview, lineIds, picks) {
  const lines = productLinesCredit(preview, lineIds);
  let todays = lines.todays, paid = lines.paid, credit = lines.credit ?? 0, missing = lines.missing;
  for (const p of Array.isArray(picks) ? picks : []) {
    const f = componentCredit(preview, p?.invoice_item_id, p?.product_id, p?.quantity);
    if (!f || f.credit === null || f.todays === null) { missing = true; continue; }
    todays += f.todays; paid += f.paid ?? 0; credit += f.credit;
  }
  return { todays: cents(todays), paid: cents(paid), credit: missing ? null : cents(credit), missing };
}

/**
 * What is wrong with the items of bundles ticked, or null.
 *   picks  [{ invoice_item_id, product_id, quantity }]
 *   lines  the invoice's bundle lines ({ id, exchanged_at, component_exchanged })
 *   held   { [lineId]: [{ product_id, quantity }] }: what each bundle line holds
 *   nameOf productId => its name
 * Each item once, of a bundle on this invoice not exchanged whole, not
 * exchanged before, a whole number from 1 to what the line holds.
 */
export function itemPicksProblem(picks, lines, held, nameOf = () => 'That item') {
  const seen = new Set();
  for (const p of Array.isArray(picks) ? picks : []) {
    const lineId = String(p?.invoice_item_id ?? '');
    const productId = String(p?.product_id ?? '');
    const name = nameOf(productId) || 'That item';
    if (seen.has(`${lineId}/${productId}`)) return `${name} is ticked twice.`;
    seen.add(`${lineId}/${productId}`);
    const line = (Array.isArray(lines) ? lines : []).find(l => String(l?.id ?? '') === lineId);
    if (!line) return `${name} is not in a bundle on this invoice.`;
    if (line.exchanged_at) return `${name}: its bundle was already exchanged whole.`;
    if (componentsExchanged(line).includes(productId)) return `${name} of that bundle has already been exchanged.`;
    const have = num(((held && held[lineId]) || []).find(c => String(c?.product_id ?? '') === productId)?.quantity);
    const qty = Number(p?.quantity);
    if (!Number.isInteger(qty) || qty < 1) return `Enter how many ${name} come back: a whole number, at least 1.`;
    if (qty > have) return `The bundle holds ${have} of ${name}.`;
  }
  return null;
}

/**
 * The one product type of everything ticked ('own' or 'third_party'),
 * 'MIXED' when they differ, or null when nothing is ticked.
 */
export function itemsProductType(productIds, typeOf) {
  const types = new Set((Array.isArray(productIds) ? productIds : []).map(id => typeOf(id) ?? null));
  if (types.size === 0) return null;
  return types.size === 1 ? [...types][0] : 'MIXED';
}

/** 568: one plain sentence saying what the credit is; or why there is none. '' for no figures. */
export function creditBasisText(fig, bundle = false) {
  if (!fig) return '';
  if (fig.credit === null || fig.credit === undefined) return 'No price at this store, so it cannot be valued here.';
  return bundle
    ? 'The returned bundle counts for its own price today, also when it was discounted or free.'
    : 'Each returned item counts for its price today, also when it was discounted or free.';
}

// ── 424: the exchange's day, and its instalment label ───────────────────────

const sgDay = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore', year: 'numeric', month: '2-digit', day: '2-digit' });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/**
 * The day an exchange is dated: the exchange date staff chose, else the
 * Singapore date it was saved (the first exchanges have no exchange date).
 * 'YYYY-MM-DD', or '' when there is neither.
 */
export function exchangeDay(e) {
  const chosen = /^\d{4}-\d{2}-\d{2}/.exec(String(e?.exchange_date ?? ''));
  if (chosen) return chosen[0];
  const at = e?.created_at ? new Date(e.created_at) : null;
  return at && Number.isFinite(at.getTime()) ? sgDay.format(at) : '';
}

/** 'YYYY-MM-DD' as '9 Oct 2026' (no time zone involved). */
export function displayDay(day) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(day ?? ''));
  if (!m || Number(m[2]) < 1 || Number(m[2]) > 12) return '';
  return `${Number(m[3])} ${MONTHS[Number(m[2]) - 1]} ${m[1]}`;
}

// ── 424 (the Owner, 9 Oct 2026): the day an exchange's sale counts on ──────
//
// An exchange typed in late counts on the exchange date staff choose, in the
// sales reports and commission, but never before the 1st of the current month
// in Singapore, so a month already sent to Xero is not changed. It is never
// before the original sale, nor in the future. The server checks the same
// (set_exchange_details) and dates the replacement invoice by it.

const DAY = /^\d{4}-\d{2}-\d{2}$/;

/** The original sale's day: its invoice date, else the Singapore day it was made. 'YYYY-MM-DD' or ''. */
export function saleDay(invoice) {
  return exchangeDay({ exchange_date: invoice?.business_date ?? null, created_at: invoice?.created_at ?? null });
}

/** The earliest day an exchange may be dated: the 1st of today's month, or the original sale's day if later. */
export function exchangeDateFloor(today, originalDay) {
  const first = DAY.test(String(today ?? '')) ? `${String(today).slice(0, 7)}-01` : '';
  const orig = DAY.test(String(originalDay ?? '')) ? String(originalDay) : '';
  return orig > first ? orig : first;
}

/** What is wrong with the exchange date chosen, or null. Empty means today. */
export function exchangeDateProblem(day, today, originalDay) {
  const d = String(day ?? '');
  if (d === '') return null;
  if (!DAY.test(d)) return 'Choose a valid exchange date.';
  if (d > String(today)) return 'An exchange cannot be dated in the future.';
  const first = exchangeDateFloor(today, '');
  if (d < first) {
    return `An exchange can be dated from the 1st of this month (${displayDay(first)}) at the earliest. An earlier month may already be in Xero.`;
  }
  if (DAY.test(String(originalDay ?? '')) && d < String(originalDay)) {
    return `An exchange cannot be dated before the original sale (${displayDay(String(originalDay))}).`;
  }
  return null;
}

/** The line under the exchange date: the day the replacement sale counts on. */
export function exchangeDateHint(day, today) {
  const d = DAY.test(String(day ?? '')) ? String(day) : String(today);
  if (d < String(today)) {
    return `This exchange counts on ${displayDay(d)} in the sales reports, commission and Xero, not on the day you save it.`;
  }
  return 'The replacement sale counts on this date in the sales reports, commission and Xero.';
}

/**
 * The instalment label the replacement invoice records: the real method and
 * months of the last Instalment row with money in it (an invoice carries one
 * set of terms, as on the Invoices page), or null.
 */
export function instalmentLabelFrom(rows, instalmentId) {
  let label = null;
  for (const r of Array.isArray(rows) ? rows : []) {
    if (r?.payment_method_id !== instalmentId || !(num(r?.amount) > 0) || !r?.instalment?.method_id) continue;
    label = { method_id: String(r.instalment.method_id), months: num(r.instalment.months) };
  }
  return label;
}

/**
 * 570: the payments that stand on the replacement invoice, where a correction changes them: not a reversal, nor the
 * payment it reversed. By the day they were received (one taken with the exchange has none of its own: the day it was
 * recorded), those of one day as they were recorded.
 */
export function standingPayments(payments) {
  const rows = Array.isArray(payments) ? payments : [];
  const reversed = new Set(rows.filter(p => p?.entry_kind === 'correction_reversal').map(p => p.corrects_payment_id));
  const day = p => exchangeDay({ created_at: p?.effective_at ?? p?.created_at });
  const recorded = p => Date.parse(p?.created_at ?? '') || 0;
  return rows.filter(p => p?.entry_kind !== 'correction_reversal' && !reversed.has(p?.id))
    .sort((a, b) => day(a).localeCompare(day(b)) || recorded(a) - recorded(b));
}
