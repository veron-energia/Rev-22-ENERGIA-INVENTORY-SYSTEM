// How an invoice's status is told apart on screen, in the Excel export, on the customer's copies and on the
// customer page's timeline (576, the owner, 31 Dec 2026). One place for the rules; every screen uses it.
//
// credit_paid = the money value of the invoice's Redeem Products (wallet credit) payments, money_paid = its other
// payments, both net of correction reversals (the database sends them as two numbers on each invoice).
//
//   unpaid                               Unpaid                          red
//   partially_paid                       Partially Paid (+ Redeem Products when credit_paid > 0)   orange (+ blue)
//   paid, credit_paid > 0, money_paid 0  Redeem Products                 blue
//   paid, credit_paid > 0, money_paid > 0   Paid + Redeem Products       green + blue
//   paid, no credit                      Paid                            green
//   completed_foc                        FOC                             purple
//   cancelled, refunded                  as before                       grey
//   draft                                Draft                           grey
//
// With the two numbers missing (a database that does not send them yet), only the status label shows, as before.
// Kept free of React so it is tested with the Node runner.

import { signedPaymentAmount } from './creditBalanceLine.mjs';

const cents = v => { const n = Number(v); return Number.isFinite(n) ? Math.round(n * 100) : 0; };
const has = v => v !== null && v !== undefined && v !== '' && Number.isFinite(Number(v));

export const REDEEM_PRODUCTS = 'Redeem Products';

/** The words and colour class of each status on its own. */
export const STATUS_WORDS = Object.freeze({
  draft: ['Draft', 'badge-muted'],
  unpaid: ['Unpaid', 'badge-danger'],
  partially_paid: ['Partially Paid', 'badge-accent'],
  paid: ['Paid', 'badge-success'],
  cancellation_requested: ['Cancellation Requested', 'badge-danger'],
  cancelled: ['Cancelled', 'badge-muted'],
  refund_requested: ['Refund Requested', 'badge-danger'],
  refunded: ['Refunded', 'badge-muted'],
  completed_foc: ['FOC', 'badge-purple'],
});

const label = (key, text, cls) => ({ key, text, cls });
const REDEEM = () => label('redeem_products', REDEEM_PRODUCTS, 'badge-blue');

/**
 * The label(s) an invoice carries: [{ key, text, cls }], one or two.
 * `invoice` is { status, credit_paid, money_paid }; the two numbers may be missing.
 */
export function invoiceStatusLabels(invoice) {
  const status = String(invoice?.status ?? '');
  const [text, cls] = STATUS_WORDS[status] ?? [status, 'badge-muted'];
  const own = label(status, text, cls);
  if (status !== 'paid' && status !== 'partially_paid') return [own];
  if (!has(invoice?.credit_paid) || !has(invoice?.money_paid)) return [own];
  if (cents(invoice.credit_paid) <= 0) return [own];
  if (status === 'partially_paid') return [own, REDEEM()];
  return cents(invoice.money_paid) > 0 ? [own, REDEEM()] : [REDEEM()];
}

/** The labels as one line of words: 'Paid + Redeem Products'. */
export function invoiceStatusText(invoice) {
  return invoiceStatusLabels(invoice).map(l => l.text).join(' + ');
}

/** The same in capitals, for the customer's copies: 'PAID + REDEEM PRODUCTS'. */
export function invoiceStatusCopyText(invoice) {
  return invoiceStatusText(invoice).toUpperCase();
}

/** The filter buttons above the invoice list, in order: [value asked of the database, words]. */
export const STATUS_FILTERS = Object.freeze([
  ['all', 'All'],
  ['unpaid', 'Unpaid'],
  ['partially_paid', 'Partially Paid'],
  ['paid_money', 'Paid'],
  ['redeem_products', REDEEM_PRODUCTS],
  ['completed_foc', 'FOC'],
  ['cancelled', 'Cancelled'],
  ['refunded', 'Refunded'],
]);

/**
 * credit_paid and money_paid of an opened invoice, from its own payment rows: those of a credit method
 * (isCredit(payment)) against the others, each net of correction reversals. Null when the rows are not read.
 */
export function creditAndMoneyOf(payments, isCredit) {
  if (!Array.isArray(payments)) return null;
  let credit = 0, money = 0;
  for (const p of payments) {
    if (isCredit(p)) credit += cents(signedPaymentAmount(p));
    else money += cents(signedPaymentAmount(p));
  }
  return { credit_paid: credit / 100, money_paid: money / 100 };
}
