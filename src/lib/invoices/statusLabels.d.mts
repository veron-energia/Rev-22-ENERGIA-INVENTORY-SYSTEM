export const REDEEM_PRODUCTS: 'Redeem Products';
export const STATUS_WORDS: Readonly<Record<string, readonly [string, string]>>;
export interface InvoiceStatusLabel { key: string; text: string; cls: string }
export interface InvoiceStatusLike {
  status?: string | null;
  credit_paid?: number | string | null;
  money_paid?: number | string | null;
}
export function invoiceStatusLabels(invoice: InvoiceStatusLike | null | undefined): InvoiceStatusLabel[];
export function invoiceStatusText(invoice: InvoiceStatusLike | null | undefined): string;
export function invoiceStatusCopyText(invoice: InvoiceStatusLike | null | undefined): string;
export const STATUS_FILTERS: readonly (readonly [string, string])[];
export function creditAndMoneyOf<P>(payments: P[] | null | undefined, isCredit: (payment: P) => boolean): { credit_paid: number; money_paid: number } | null;
