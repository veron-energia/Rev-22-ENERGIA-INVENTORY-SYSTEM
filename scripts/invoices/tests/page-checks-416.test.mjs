// The Invoices page wired to 416 and 417 (B16). The server makes every check
// below too; the page says it first, in the same words, and sends what the
// server now expects. Invented values only.
//
//  - CREATE-9 (416 rule 4): an amount with more than 2 decimal places is
//    refused, never rounded: Record Payment, an instalment portion and the
//    payment parts of Correct Invoice.
//  - CREATE-11 (416 rule 3): no invoice dated after today in Singapore; a date
//    once set cannot be cleared; an old undated invoice may stay undated.
//  - CREATE-15 (416 rule 5): one request id per New Invoice form.
//  - CREATE-M1 (416 rule 11): the correction summary is sent the corrected
//    lines and shows what the total and status become, and says that payment
//    changes are not checked until the save.
//  - CREATE-5: the summary is of the form as it was; a form changed after it
//    is reviewed again, not saved.
//  - The user, 17 Nov 2026: a correction's audited notice and its reason are
//    not at the top of the form; Save the correction opens them in a window
//    of their own, whose Save correction saves. Staff keep one small note at
//    the top saying what stays with an Owner or Manager.
//  - CREATE-17, AFTER-16, SALES-EXTRAS-9: Singapore days, whatever the device.
//  - CREATE-14 (417, Q4 = A), CREATE-19, CREATE-4, CREATE-18: the page parts.
//  - 457 (the Owner, 22 Oct 2026, item 9): every invoice has its correct
//    path: Correct Invoice on a completed FOC invoice and on a once-settled
//    (locked) unpaid one, for Owners and Managers, never Edit Invoice there;
//    no Make FOC / Remove FOC on a locked invoice; no instalment fields when
//    correcting a completed FOC invoice; late fees still never corrected.
//  - W4-B04-IM-ADD-CUSTOMER: no Add customer button for Inventory Managers,
//    on the form and on each split-panel row.
//  - 502 (the user, 10 Nov 2026): the invoice shows no same-day reward (its
//    box, its working block, its hints and its switched-off print block are
//    gone, and their server reads with them); what only shares the word
//    "legacy" stays.
//
// Run: node --test scripts/invoices/tests/page-checks-416.test.mjs
// A device outside Singapore: every day below must still be Singapore's.
process.env.TZ = 'America/Los_Angeles';
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { build } from 'esbuild';
import { STATUS_FILTERS } from '../../../src/lib/invoices/statusLabels.mjs';

const built = await build({
  stdin: { contents: `
    export * from './src/lib/invoices/business';
    export * from './src/lib/invoices/correctionReview';
    export { displayDay, displayDateTime, calendarDate } from './src/lib/calendarDates';
    export { portionProblem } from './src/components/invoices/InstalmentPortionFields';`,
    resolveDir: process.cwd(), loader: 'ts' },
  bundle: true, write: false, format: 'esm', platform: 'node', jsx: 'automatic',
  loader: { '.css': 'empty' }, define: { 'process.env.NODE_ENV': '"production"' },
});
const lib = await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));
const page = readFileSync('src/pages/InvoicesPage.tsx', 'utf8');
const between = (a, b) => { const i = page.indexOf(a); assert.ok(i >= 0, `not found: ${a}`); const j = page.indexOf(b, i); return page.slice(i, j < 0 ? undefined : j); };

test('CREATE-9: at most 2 decimal places, refused rather than rounded', () => {
  const { hasAtMostTwoDecimals: ok, TWO_DECIMALS_MESSAGE } = lib;
  for (const v of [99.99, 0.07, 100, '0.1', '12.30', 1e-2]) assert.equal(ok(v), true, String(v));
  for (const v of [99.995, '1.005', 0.001, NaN, 'abc']) assert.equal(ok(v), false, String(v));
  assert.equal(TWO_DECIMALS_MESSAGE, 'Payment amounts can have at most 2 decimal places.');
  assert.equal(lib.portionProblem({ method_id: 'cash', months: 6 }, 99.995), TWO_DECIMALS_MESSAGE, 'an instalment portion');
  assert.equal(lib.portionProblem({ method_id: 'cash', months: 6 }, 99.99), null);
  assert.match(between('const paymentBlocker = ', 'const payBlockedReason'), /hasAtMostTwoDecimals\(p\.amount\)\)\) return TWO_DECIMALS_MESSAGE/, 'Record Payment');
  assert.match(between('const handleCreate = async', 'const header = {'), /kept\.some\(x => !hasAtMostTwoDecimals\(x\.amount\)\)/, 'the payment parts of a correction');
  assert.match(between('const handleCreate = async', 'const header = {'), /kept\.some\(x => x\.date > singaporeToday\(\)\)/, 'and their dates');
});

test('CREATE-11: the business date', () => {
  const p = (v, o) => lib.businessDateProblem(v, { today: '2026-10-18', ...o });
  assert.equal(p('', { editing: false }), 'Choose the invoice business date.');
  assert.equal(p('2026-10-19', { editing: false }), 'The invoice date cannot be after today.');
  assert.equal(p('2026-10-18', { editing: false }), null);
  assert.equal(p('', { editing: true, savedDate: '2026-09-01' }), 'Keep the invoice date; it cannot be cleared.');
  assert.equal(p('', { editing: true, savedDate: '' }), null, 'an invoice saved with no date may stay undated');
  assert.equal(p('2026-10-19', { editing: true, savedDate: '' }), 'The invoice date cannot be after today.');
  assert.equal(p('2026-08-01', { editing: true, savedDate: '2026-09-01' }), null, 'a past date is fine');
  assert.match(page, /<input type="date" value=\{cBusinessDate\} max=\{singaporeToday\(\)\}/, 'the input cannot pick tomorrow');
});

test('CREATE-15: a request id per New Invoice form, renewed when the form opens', () => {
  assert.match(between('const resetCreate = () => {', 'const paymentChanges'), /setCreateRequestId\(crypto\.randomUUID\(\)\);/);
  assert.match(page, /rpc\('create_invoice_with_details', \{[^}]*p_header: \{ \.\.\.header, request_id: createRequestId \} \}\)/);
  // A correction is not a creation: the header it sends carries no request id.
  assert.doesNotMatch(between('const header = {', '// Show what the correction'), /request_id/);
});

test('CREATE-M1 and CREATE-5: the summary is sent the lines and is of the form as it was', () => {
  const f = lib.correctionFingerprint;
  const items = [{ kind: 'product', product_id: 'p1', quantity: 1 }];
  const header = { customer_id: 'c1', notes: 'one', expected_edit_count: 2 };
  assert.equal(f(items, header), f(items, { notes: 'one', customer_id: 'c1', expected_edit_count: 5 }),
    'the same form, keys in any order and a moved edit count, is the same review');
  assert.notEqual(f(items, header), f(items, { ...header, notes: 'two' }), 'a note changed after the review');
  assert.notEqual(f(items, header), f([{ ...items[0], quantity: 2 }], header), 'a line changed');
  // The reason is typed after the review, in the window Save the correction
  // opens (the user, 17 Nov 2026): it is not part of what was reviewed.
  assert.equal(f.length, 2, 'the fingerprint takes the lines and the header only');
  assert.doesNotMatch(page, /correctionFingerprint\([^)]*editReason/, 'typing the reason does not ask for the review again');
  const create = between('const header = {', 'setCSaving(false);\n    if (error)');
  assert.match(create, /p_header: \{ \.\.\.header, items: allItems \}/, 'the corrected lines go to preview_invoice_correction');
  assert.match(create, /correctionReviewedRef\.current !== fingerprint/, 'Save the correction checks the form still matches');
  assert.match(create, /setCorrectionNotice\(changedAfterReview \? REVIEW_AGAIN_MESSAGE : null\)/);
  assert.equal(lib.REVIEW_AGAIN_MESSAGE, 'You changed the invoice after reviewing it. Review the changes again.');
  assert.match(page, /<fieldset className="form-grid invoice-editor invoice-editor-lock" disabled=\{!!correctionPreview\}/, 'the form is locked while the summary is open');
});

test('The user, 17 Nov 2026: the audited notice and the reason come with Save the correction, not at the top', () => {
  // Not at the top of the form any more.
  assert.doesNotMatch(page, /<strong>Audited invoice correction\.<\/strong>/, 'no audited notice in the form');
  const form = between('<fieldset className="form-grid invoice-editor invoice-editor-lock"', '</fieldset>');
  assert.doesNotMatch(form, /e\.g\. Wrong quantity keyed at the till/, 'no reason field in the form');
  // Staff still see their limits before they start, as one small note.
  assert.match(form, /\{staffCorrection && \(\s*<p data-testid="staff-correction-note"/, 'the staff note stays at the top, on its own');
  // Review Changes needs no reason; the save does, from its window.
  const create = between('const handleCreate = async', "const { data, error } = editingInvoiceId");
  assert.doesNotMatch(between('const handleCreate = async', '// Show what the correction'), /editingPaid && !editReason/,
    'Review Changes does not ask for the reason');
  const gate = between('// A correction is saved from its reason window', "const { data, error } = editingInvoiceId");
  assert.match(gate, /if \(editingInvoiceId && editingPaid\)/, 'only a correction asks (an unpaid edit saves as before)');
  assert.match(gate, /if \(!opts\?\.reasonGiven\) \{\s*setCSaving\(false\); setReasonErr\(null\); setReasonOpen\(true\);\s*return;/,
    'Save the correction opens the window instead of saving');
  assert.match(gate, /Give a reason for the invoice correction — it is kept in the revision history\./, 'an empty reason is refused in the window');
  assert.ok(create.indexOf('correctionReviewedRef.current !== fingerprint') < create.indexOf('// A correction is saved from its reason window'),
    'a form changed after its review is reviewed again before the window is offered');
  // The window: its notice, the reason, Back and Save correction; Escape closes only it.
  const win = between('{createOpen && reasonOpen && editingInvoiceId && correctionPreview && (', '{/* Invoice detail + payment modal */}');
  assert.match(win, /<Modal title="Audited invoice correction"[^>]*onClose=\{\(\) => setReasonOpen\(false\)\}/);
  assert.match(win, /Unchanged lines keep their saved prices and FOC reasons\./);
  assert.match(win, /placeholder="e\.g\. Wrong quantity keyed at the till"/);
  assert.match(win, /onClick=\{\(\) => void handleCreate\(\{ reasonGiven: true \}\)\}/);
  assert.match(win, /'Save correction'/);
  assert.match(win, />Back<\/button>/);
  // A refusal is shown on the form, so the window steps aside; closing the form closes it.
  assert.match(between("if (error) {", 'setCorrectionPreview(null); setCorrectionNotice(null);'), /setReasonOpen\(false\)/);
  assert.match(between('const closeEditor = () => {', '};'), /setReasonOpen\(false\)/);
});

test('CREATE-M1: what the corrected lines make of the invoice, and what was not checked (rule 11)', () => {
  const o = lib.outcomeLines({ checked: true, total_before: 100, total_after: 200, status_before: 'paid', status_after: 'partially_paid',
    outstanding_after: 100, refund_due_after: 0,
    lines: [{ change: 'changed', label: 'Socks', quantity_before: 1, quantity_after: 2, charged_before: 100, charged_after: 200 }] });
  assert.equal(o.total, 'Total S$100.00 → S$200.00');
  assert.equal(o.status, 'Status Paid → Part paid');
  assert.deepEqual(o.money, ['S$100.00 owing']);
  assert.deepEqual(o.lines, ['Socks: quantity 1 → 2, S$100.00 → S$200.00']);
  assert.match(o.note, /Payment changes are checked only when you save, so the save can still be refused\./);
  const due = lib.outcomeLines({ checked: true, total_before: 100, total_after: 80, status_before: 'paid', status_after: 'paid',
    outstanding_after: 0, refund_due_after: 20, lines: [] });
  assert.equal(due.status, 'Status stays Paid');
  assert.deepEqual(due.money, ['S$20.00 becomes refund due']);
  assert.equal(lib.outcomeLines({ checked: false, refusal: 'A line you removed gave vouchers…' }), null, 'a refusal is said in needs_review');
  assert.equal(lib.outcomeLines(null), null, 'no lines sent: as before');
  const preview = readFileSync('src/components/invoices/CorrectionPreview.tsx', 'utf8');
  assert.match(preview, /total: 'Total and status', correction: 'The corrected lines'/);
  assert.match(preview, /vouchers: 'Vouchers given free'/, '416\'s vouchers entry keeps its label');
});

test('CREATE-17, AFTER-16: Singapore days, on a device that is not in Singapore', () => {
  // 00:30 on 1 Sep in Singapore is 31 Aug in Los Angeles and in UTC.
  assert.equal(lib.displayDay('2026-08-31T16:30:00Z'), '1/9/2026');
  assert.equal(lib.displayDay('2026-09-01'), '1/9/2026', 'a date-only value is that day');
  assert.equal(lib.displayDay(null), '');
  assert.match(lib.displayDateTime('2026-08-31T16:30:00Z'), /^1\/9\/2026, 12:30/);
  assert.doesNotMatch(page, /toLocaleDateString\('en-SG'\)|toLocaleDateString\(\)|toLocaleDateString\('en-GB'\)|toLocaleString\(/,
    'no date on the invoice follows the device\'s time zone');
  assert.doesNotMatch(page, /new Date\(\)\.toISOString\(\)\.slice\(0, 10\)/, 'no UTC "today"');
  assert.match(page, /rental_start_date: singaporeToday\(\)/, 'a new rental starts today in Singapore');
  // 502 (the user, 10 Nov 2026): the same-day reward hint, which asked about
  // the Singapore day the invoice was paid, went with the reward. A payment's
  // own day, which Correct Invoice fills in and compares, is still Singapore's.
  assert.match(page, /const sgDateOf = \(p: InvoicePayment\) => calendarDate\(\(p as any\)\.effective_at \|\| p\.created_at, 'Asia\/Singapore'\);/,
    'a payment\'s day is its Singapore day');
  assert.match(page, /<input type="date" aria-label="Date received" value=\{part\.date\} max=\{singaporeToday\(\)\}/, 'a corrected payment cannot be dated in the future');
});

test('SALES-EXTRAS-9: the promotion picker offers what is on sale on the invoice\'s day', () => {
  const live = lib.liveOnDay;
  assert.equal(live({ is_active: true, start_date: null, end_date: '2026-10-01' }, '2026-10-02'), false, 'ended');
  assert.equal(live({ is_active: true, start_date: '2026-10-03', end_date: null }, '2026-10-02'), false, 'not started');
  assert.equal(live({ is_active: true, start_date: '2026-10-01', end_date: '2026-10-01' }, '2026-10-01'), true, 'its one day');
  assert.equal(live({ is_active: false }, '2026-10-01'), false, 'switched off');
  assert.equal(live({ valid_from: '2026-01-01', valid_until: '2026-12-31' }, '2026-10-01'), true, 'a voucher');
  assert.match(page, /promotions\.filter\(p => liveOnDay\(p, promotionDay\) \|\| p\.id === l\.promotion_id\)/);
  assert.match(page, /const promotionDay = cBusinessDate/, 'a back-dated invoice is offered what ran on its date (the Owner, 9 Oct 2026)');
});

test('CREATE-4: a promotion line sends only its own promotion\'s picks', () => {
  assert.match(page, /withCatalogueItem\(l, \{ promotion_id: v \}, \{ selections: \{\} \}\)/, 'another promotion starts with no picks');
  assert.match(between("value={isServiceLine(line) ? 'service' : isConsignmentLine(line) ? 'consignment' : isClassLine(line) ? 'class' : line.kind} onChange", 'style={{ width: 150 }}'), /selections: \{\},/, 'another kind of line keeps none');
  assert.match(page, /Object\.keys\(l\.selections\)\.filter\(groupId => groupsFor\(l\.promotion_id\)\.some\(g => g\.id === groupId\)\)/);
});

test('CREATE-14 (417, Q4 = A): the bin only where a delete can succeed, and a reason with it', () => {
  const del = lib.canDeleteInvoice;
  assert.equal(del({ status: 'unpaid', paid_amount: 0 }), true);
  assert.equal(del({ status: 'draft', paid_amount: '0' }), true);
  for (const status of ['completed_foc', 'paid', 'partially_paid', 'cancelled', 'refunded', 'refund_requested', 'cancellation_requested']) {
    assert.equal(del({ status, paid_amount: 0 }), false, status);
  }
  assert.equal(del({ status: 'unpaid', paid_amount: 5 }), false, 'money held');
  assert.equal(del({ status: 'unpaid', paid_amount: 0, is_exchange: true }), false, 'an exchange');
  assert.equal(del({ status: 'unpaid', paid_amount: 0, is_topup: true }), false, 'a top-up');
  assert.match(page, /rpc\('delete_invoice', \{ p_invoice_id: inv\.id, p_reason: reason \}\)/);
  assert.match(between('const handleDelete = async', 'Refund and cancellation requests'), /if \(!reason\) \{ setDeleteErr\(/, 'no reason, no call');
  assert.doesNotMatch(page, /Paid invoices cannot be deleted/, 'the server says why, not a page special case');
  // 457 (the Owner, 22 Oct 2026): and Owners and Managers correct it, as a paid invoice.
  assert.match(between("detail.status === 'completed_foc'", ': <>{copyButtons}\n'),
    /\? <>\{copyButtons\}\s*\{canCorrectInvoice && \(\s*<button className="btn btn-secondary" onClick=\{openEdit\} disabled=\{!docReady\}\s*title=\{docWaitTitle \?\? 'Correct this invoice with a reason and revision history'\}>\s*<FileText size=\{14\} \/> Correct Invoice<\/button>\s*\)\}\s*\{handOverButton\}\s*\{refundCancelButton\}<\/>/,
    'a completed FOC is corrected (Owners and Managers) or undone with the guided Cancel; 547: its special items recorded as collected');
});

test('CREATE-19: FOC is not offered to Inventory Managers; Confirm FOC asks; Remove FOC takes a reason', () => {
  assert.equal(lib.canGiveFoc('inventory_manager'), false);
  for (const r of ['owner', 'manager', 'staff', 'admin']) assert.equal(lib.canGiveFoc(r), true, r);
  assert.equal((page.match(/canGiveFoc\(profile\?\.role\)/g) ?? []).length, 3, 'Make FOC, Remove FOC and Confirm FOC');
  assert.match(page, /This closes \{detail\.invoice_no\} as free of charge and takes the stock\./);
  assert.match(page, /rpc\('remove_line_foc', \{ p_invoice_item_id: itemId, p_reason: reason\.trim\(\) \|\| null \}\)/);
  assert.match(page, /STATUS_FILTERS\.map\(\(\[value\]\) => value\)/, 'the list can be filtered to FOC invoices (576: the buttons are STATUS_FILTERS)');
  assert.deepEqual(STATUS_FILTERS.map(f => f[0]), ['all', 'unpaid', 'partially_paid', 'paid_money', 'redeem_products', 'completed_foc', 'cancelled', 'refunded']);
  assert.deepEqual(STATUS_FILTERS.find(f => f[0] === 'completed_foc'), ['completed_foc', 'FOC']);
  assert.match(page, /Press Review Changes again to apply the correction\./);
  assert.match(page, /&& detail\.status !== 'completed_foc' && !\(detail\.is_full_foc && Number\(detail\.total_amount\) <= 0\)/,
    'no payment entry on a completed FOC or a fully FOC S$0 invoice');
  const confirm = between('const handleConfirmFoc = async', 'const handleApplyLineFoc');
  assert.ok(confirm.indexOf('await refreshDetail(invoiceId)') < confirm.indexOf('setFocErr(\'Prices changed'), 'repriced: the invoice is reloaded before the message');
});

test('W4-B04-IM-ADD-CUSTOMER: New Invoice\'s own Add customer button is not shown to Inventory Managers', () => {
  assert.equal(lib.canAddCustomer('inventory_manager'), false);
  for (const r of ['owner', 'admin', 'manager', 'staff']) assert.equal(lib.canAddCustomer(r), true, r);
  for (const r of [null, undefined, '', 'viewer']) assert.equal(lib.canAddCustomer(r), false, String(r));
  const field = between('<label>Customer *</label>', '{issuedHeaderBefore &&');
  assert.match(field, /<CustomerSearchSelect value=\{cCustomer\}/, 'everyone still searches for and picks a customer');
  assert.match(field, /\{canAddCustomer\(profile\?\.role\) && \(\s*<button type="button" className="btn btn-secondary btn-sm"\s*onClick=\{\(\) => setQuickCustomerFor\(\{ target: 'invoice' \}\)\}>/,
    'the button is drawn only for a role that may add customers');
  assert.equal((page.match(/setQuickCustomerFor\(\{ target: 'invoice' \}\)/g) ?? []).length, 1, 'no other way into the page\'s own Add a customer window');
});

test('W4-B04-IM-ADD-CUSTOMER: nor is the split panels\' row + (Credit Package and Premium Bundle across customers)', () => {
  for (const f of ['src/components/CreditPackageSplitPanel.tsx', 'src/components/PremiumBundleSplitPanel.tsx']) {
    const src = readFileSync(f, 'utf8');
    assert.match(src, /import \{ canAddCustomer \} from '\.\.\/lib\/invoices\/business';/, `${f}: the page's own rule`);
    assert.match(src, /const \{ profile \} = useAuth\(\);\s*const mayAddCustomer = canAddCustomer\(profile\?\.role\);/, `${f}: for the signed-in role`);
    assert.equal(src.split('title="Add a customer for this row"').length - 1, 1, `${f}: one row + button`);
    assert.match(src, /\{mayAddCustomer && \(\s*<button type="button" className="btn btn-secondary btn-sm" title="Add a customer for this row"\s*onClick=\{\(\) => setAddCustomerRow\(i\)\}>\+<\/button>\s*\)\}/,
      `${f}: the row + is drawn only for a role that may add customers`);
    assert.equal((src.match(/setAddCustomerRow\(i\)/g) ?? []).length, 1, `${f}: no other way into its Add a customer window`);
    assert.equal((src.match(/<QuickCustomerModal/g) ?? []).length, 1, `${f}: one Add a customer window`);
    assert.match(src, /\{mayAddCustomer && addCustomerRow !== null && \(\s*<QuickCustomerModal/, `${f}: and the window itself is guarded`);
    assert.match(src, /onClick=\{addRow\}>\+ Add another person<\/button>/, `${f}: the button that only adds a row`);
    assert.doesNotMatch(src, />\+ Add Customer</, `${f}: no 'Add Customer' label left`);
  }
  assert.equal((page.match(/<QuickCustomerModal/g) ?? []).length, 1, 'the page mounts no other Add a customer window');
});

test('CREATE-18: what could never run is gone; status types stay for history', () => {
  for (const gone of ['PaymentPriceReview', 'priceReview', "from('therapy_package_rules')", 'is_voucher_claim &&', 'canEditOrdinary',
                      'const prodName', 'const creditLineName', 'const wholeVoucherBase', 'const staffName', 'calendarDateInRange']) {
    assert.ok(!page.includes(gone), `${gone} is still in the page`);
  }
  const types = readFileSync('src/types/index.ts', 'utf8');
  assert.match(types, /refund_requested: 'Refund Requested'/, 'the retired statuses keep their labels');
  assert.match(readFileSync('src/lib/invoices/business.ts', 'utf8'), /export function invoiceDateSearch/, 'invoiceDateSearch is kept');
});

test('457: every invoice has its correct path, and none offers a save that always fails', () => {
  // Correct Invoice is Owners' and Managers' on a completed FOC (staffMayCorrect is asked only for paid and part-paid).
  assert.match(page, /const canCorrectInvoice = \(canManageInvoice \|\| staffMayCorrect\) && !isLateFeeInvoice;/, 'never on a late fee');
  assert.match(between('const [staffMayCorrect, setStaffMayCorrect]', 'const isLateFeeInvoice'),
    /if \(!isStaff \|\| !id \|\| !\['paid', 'partially_paid'\]\.includes\(String\(detail\?\.status\)\)/, 'staff are never asked about a completed FOC');
  // A once-settled invoice (locked_at) is an audited correction, unpaid or not.
  assert.match(between('const needsAuditedCorrection = ', ';\n'), /\|\| Boolean\(detail\?\.locked_at\)\)$/);
  const editBranch = between("(detail.status === 'unpaid' || detail.status === 'draft') && Number(detail.paid_amount) === 0", 'Edit Invoice</button>');
  assert.match(editBranch, /&& detailPayments\.length === 0\s*\/\/[^\n]*\n\s*&& !detail\.locked_at\s*\? <>\{copyButtons\}/, 'Edit Invoice only on an invoice never settled');
  assert.match(between("              : <>{copyButtons}\n                  {canCorrectInvoice && needsAuditedCorrection", '{settleButton}</>'),
    /Correct Invoice<\/button>\}/, 'the once-settled unpaid invoice falls to Correct Invoice');
  // The form asks for the reason where the server does.
  assert.match(page, /setEditingPaid\(!\['draft', 'unpaid'\]\.includes\(String\(detail\.status\)\) \|\| detailPayments\.length > 0\s*\|\| Boolean\(detail\.locked_at\) \|\| Boolean\(\(detail as any\)\.is_topup\) \|\| Boolean\(\(detail as any\)\.is_exchange\)\);/);
  assert.match(page, /<Modal title=\{editingPaid \? "Correct Invoice" : editingInvoiceId \? "Edit Invoice" : "New Invoice"\}/);
  // Make FOC / Remove FOC: not on a locked invoice (the server says "Invoice is locked").
  assert.equal((page.match(/Number\(detail\.paid_amount\) === 0 && !detail\.locked_at && canGiveFoc\(profile\?\.role\)/g) ?? []).length, 1, 'Make FOC');
  assert.equal((page.match(/Number\(detail\.paid_amount\) === 0\s*&& !detail\.locked_at && canGiveFoc\(profile\?\.role\)/g) ?? []).length, 2, 'and Remove FOC');
  // Correcting a completed FOC invoice: no instalment fields, none sent, none checked.
  assert.match(page, /const correctingFoc = editingPaid && !!editingInvoiceId && editBaseRef\.current\?\.status === 'completed_foc';/);
  assert.match(page, /\{editingPaid && !correctingFoc && <InstalmentFields value=\{cInstalment\}/);
  assert.match(page, /\.\.\.\(correctingFoc \? \{\} : \{\s*instalment_category: cInstalment\.instalment_category \|\| null,\s*instalment_method_id: cInstalment\.instalment_method_id \|\| null,\s*instalment_months: cInstalment\.instalment_months \|\| null,\s*\}\),/);
  assert.match(page, /const instalmentError = correctingFoc \? null : validateInstalment\(cInstalment\);/);
  // Cancelled and refunded: Owners and Managers, never a late fee (as before).
  assert.match(page, /: detail\.status === 'cancelled' \|\| detail\.status === 'refunded'\n\s*\? <>\{copyButtons\}\{isOwnerOrManager\(profile\?\.role\) && !isLateFeeInvoice && <button className="btn btn-secondary" onClick=\{openEdit\}/);
});

test('502: the invoice shows no same-day reward; what only shares the word stays', () => {
  // The user, 10 Nov 2026: Legacy Therapy and its same-day qualification go
  // from every page, and every record stays in the database. The invoice loses
  // its "Legacy therapy earned" box, the "Unlimited Therapy" working block with
  // its two hints, and the print block that was switched off, and no longer
  // asks the server for any of them.
  for (const gone of ['invoice_legacy_entitlements', 'legacy_qualification_diagnose', 'invoice_therapy_summary',
                      'PRINT_THERAPY_BLOCK', 'therapyBlock', 'loadInvoiceLegacy', 'detailTherapy', 'legacyDiag', 'invLegacy',
                      'Unlimited Therapy', 'same-day']) {
    assert.ok(!page.includes(gone), `${gone} is still in the page`);
  }
  assert.doesNotMatch(page, /Legacy/, 'no "Legacy" on the page (what only shares the word, below, is lower case)');
  assert.doesNotMatch(page, /[Qq]ualif/, 'nor the same-day qualification');
  // The open invoice still reads the rest, each into its own name; since 13
  // Nov 2026 its refunds too, for the credit that went back to the wallet.
  // (571: named in openInvoice.ts, and shown by the page from those names.)
  const reads = readFileSync('src/lib/invoices/openInvoice.ts', 'utf8');
  for (const [part, asked, shown] of [
    ['items', "from('invoice_items')", 'setDetailItems(view.items.data'], ['payments', "from('invoice_payments')", 'setDetailPayments(view.payments.data'],
    ['service_staff', "from('invoice_service_staff')", 'setDetailServiceStaff(((view.service_staff.data'], ['financial', "rpc('invoice_financial_position'", 'setDetailFinancial(financial)'],
    ['event_guests', "rpc('invoice_event_guests'", 'setDetailEvent(view.event_guests.data'], ['refunds', "from('invoice_refunds')", 'setDetailRefunds(view.refunds.error'],
  ]) {
    assert.ok(reads.includes(asked), `${part}: ${asked}`);
    assert.ok(page.includes(shown), `${part}: ${shown}`);
  }
  // The printed copy goes from the credit balance to who authorised it, as before.
  assert.match(page, /\$\{creditBlock\}\n\s*\$\{authorisedBlock\}/);
  assert.doesNotMatch(readFileSync('src/lib/printDoc.ts', 'utf8'), /\.(ther|entb|bentbl)\b/, 'and the print block\'s styles are gone with it');
  // What only shares the word stays: the Premium Bundle's free vouchers chosen
  // at the till, the old FOC + voucher line discount, the wallet's Legacy credit
  // category and an old invoice's business date.
  assert.match(page, /rpc\('legacy_reward_voucher_options', \{ p_store_id: activeStore \}\)/, 'the Premium Bundle voucher picker');
  assert.match(page, /choice === 'legacy'/, 'the old FOC + voucher line discount');
  assert.match(page, /\['paid','bonus','legacy','promotional','exchange'\]/, 'the wallet\'s credit categories');
  assert.match(page, /This legacy invoice’s business date is pending review\./, 'an old invoice\'s business date');
});
