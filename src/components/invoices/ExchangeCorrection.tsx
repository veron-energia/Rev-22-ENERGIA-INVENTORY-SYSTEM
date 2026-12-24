import React from 'react';
import { exchangeDateFloor } from '../../lib/exchanges/rules.mjs';
import './invoice-controls.css';

/**
 * 570 (the Owner, 24 Dec 2026): Correct Invoice on the invoice of an exchange. Its items, prices, discount and store
 * are what the exchange made of them; the rest is corrected as on any other invoice. The database decides
 * (correct_invoice); the form only shows it before anyone tries.
 */
export const ExchangeCorrectionNote: React.FC = () => (
  <div className="alert alert-info" style={{ marginBottom: 0 }} data-testid="exchange-correction-note">
    <span>ℹ️</span>
    <div>This invoice comes from an exchange, so its items, prices, discount and store stay as they are. You can
      correct everything else. The exchange itself then shows the new customer, date and “Raised by” too.</div>
  </div>
);

/** The items, their prices and the discount: to read, not to change. */
export const ExchangeLines: React.FC<{ locked: boolean; children: React.ReactNode }> = ({ locked, children }) => locked
  ? <fieldset className="form-grid invoice-exchange-lines" disabled data-testid="invoice-exchange-lines">{children}</fieldset>
  : <>{children}</>;

/** Whose name can stand under "Raised by" on an exchange: the roles the Exchanges page offers, and the server asks for. */
export const mayRaiseExchange = (role?: string | null) => ['owner', 'admin', 'manager', 'staff'].includes(role ?? '');

/**
 * The days an exchange's invoice can be dated from (424, the Owner, 9 Oct 2026): the 1st of this month, because an
 * earlier month may already be in Xero. One from an earlier month keeps its date. The server also refuses a day
 * before the original sale. `countsOn` is the day the invoice counts on now (invoiceDate); `paid`, whether money was
 * taken on it: a payment keeps the day it was received, which is the day the sales reports count it on.
 */
export function exchangeInvoiceDates(countsOn: string, today: string, paid = false): { min: string; fixed: boolean; hint: string } {
  const min = exchangeDateFloor(today, '');
  const fixed = countsOn < min;
  return { min, fixed, hint: fixed
    ? 'This exchange is from an earlier month, which may already be in Xero, so its date stays as it is.'
    : `An exchange can be dated from the 1st of this month, and not before the original sale.${paid
      ? ' A payment keeps its own date, which the sales reports go by; if that is wrong too, change it under Payment.' : ''}` };
}
