import React from 'react';
import { invoiceStatusLabels, type InvoiceStatusLike } from '../../lib/invoices/statusLabels.mjs';

/** An invoice's status as one or two coloured labels (576): Paid, Redeem Products, FOC, Partially Paid + Redeem
 *  Products and so on. The rules are in src/lib/invoices/statusLabels.mjs. */
export const InvoiceStatusBadges: React.FC<{ invoice: InvoiceStatusLike; fontSize?: number }> = ({ invoice, fontSize }) => (
  <span className="invoice-status-labels" data-testid="invoice-status-labels">
    {invoiceStatusLabels(invoice).map(l => (
      <span key={l.key} className={`badge ${l.cls}`} data-label={l.key} style={fontSize ? { fontSize } : undefined}>{l.text}</span>
    ))}
  </span>
);
