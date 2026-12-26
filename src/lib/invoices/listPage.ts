import { supabase } from '../supabase';
import { once, readParts, type OwnRead, type PartAnswer, type PartReads } from '../partReads';
import type { Invoice } from '../../types';
import type { InvoiceSortField, SortDirection } from './business';

export type InvoiceListQuery = {
  search: string;
  status: string;          // 'all' or an invoice_status
  dateMode: 'all' | 'confirmed' | 'pending';
  dateFrom: string;
  dateTo: string;
  storeId: string;
  sortField: InvoiceSortField;
  sortDir: SortDirection;
  pageSize: number;
  page: number;            // 1-based
};

export type InvoiceListResult = {
  rows: Invoice[];
  total: number;
  pages: number;
  /** The page size the database actually used, after its own clamp. */
  limit: number;
  summary: {
    matching: number; total_amount: number; outstanding: number; paid: number;
    /** 409: how much of total_amount is cancelled or refunded, and on how many
     *  invoices. Absent from a database without 409. */
    closed_total?: number; closed_count?: number;
  };
};

/** What one window of the list is asked for with. */
const windowArguments = (q: Omit<InvoiceListQuery, 'page' | 'pageSize'>, limit: number, offset: number) => ({
  p_search: q.search.trim() || null,
  p_status: q.status === 'all' ? null : q.status,
  p_date_mode: q.dateMode,
  p_date_from: q.dateFrom || null,
  p_date_to: q.dateTo || null,
  p_store_id: q.storeId || null,
  p_sort_field: q.sortField,
  p_sort_dir: q.sortDir,
  p_limit: limit,
  p_offset: Math.max(0, offset),
});

/** A window of the list as the page uses it. A read that failed throws the
 *  database's own words. */
export function invoiceWindow({ data, error }: PartAnswer, limit: number): InvoiceListResult {
  if (error) throw new Error(error.message);
  const d = data as any;
  return {
    rows: (d?.rows ?? []) as Invoice[],
    total: Number(d?.total ?? 0),
    pages: Number(d?.pages ?? 0),
    limit: Number(d?.limit ?? limit),
    summary: {
      matching: Number(d?.summary?.matching ?? 0),
      total_amount: Number(d?.summary?.total_amount ?? 0),
      outstanding: Number(d?.summary?.outstanding ?? 0),
      paid: Number(d?.summary?.paid ?? 0),
      ...(d?.summary?.closed_total != null ? {
        closed_total: Number(d.summary.closed_total), closed_count: Number(d.summary.closed_count ?? 0) } : {}),
    },
  };
}

/**
 * One window of the list, addressed the way the database addresses it.
 *
 * invoice_list_page clamps the page size to its own maximum and reports back
 * the limit it used, so a caller that asks for more rows than the cap must
 * advance by what it received, not by what it asked for.
 */
async function fetchInvoiceWindow(
  q: Omit<InvoiceListQuery, 'page' | 'pageSize'>,
  limit: number,
  offset: number,
): Promise<InvoiceListResult> {
  return invoiceWindow(await supabase.rpc('invoice_list_page', windowArguments(q, limit, offset)), limit);
}

/** The invoices the list shows "Goods out" on: an unpaid or part-paid one. */
export const mayHaveGoodsOut = (r: { status?: unknown }) => ['draft', 'unpaid', 'partially_paid'].includes(String(r.status));

export type InvoiceListReads = PartReads<'page' | 'phones' | 'payment_methods' | 'events' | 'goods_out'>;

/**
 * One page of the invoice list, with what stands beside its rows: the
 * customers' phones, the payment methods, the events and the goods out.
 *
 * The filter, the search, the sort, the count and the summary all happen in the
 * database, over every invoice the user may see — not over whatever happened to
 * be downloaded. The browser used to fetch the whole table plus every payment
 * row and every customer to do the same job, which is what made opening the
 * list slow and got slower as the table grew.
 *
 * All of it comes in one request (571), so the rows arrive complete. A database
 * without invoice_list_view answers the page first and then the other four side
 * by side, as before.
 */
export function readInvoicePage(q: InvoiceListQuery): InvoiceListReads {
  const args = windowArguments(q, q.pageSize, (q.page - 1) * q.pageSize);
  const page = once(() => supabase.rpc('invoice_list_page', args));
  /** A read about these rows: sent once they are in, and only if there are any. */
  const about = (ids: (rows: Invoice[]) => (string | null | undefined)[], read: (ids: string[]) => ReturnType<OwnRead>): OwnRead =>
    async () => {
      const { data } = await page();
      const wanted = Array.from(new Set(ids((data as any)?.rows ?? []).filter(Boolean) as string[]));
      return wanted.length ? read(wanted) : { data: [], error: null };
    };
  // The first failure is shown at once, with Try again beside it.
  return readParts('invoice_list_view', args, {
    page,
    phones: about(rows => rows.map(r => r.customer_id), ids => supabase.from('customers').select('id, phone').in('id', ids)),
    payment_methods: about(rows => rows.map(r => r.id), readPaymentMethods),
    events: about(rows => rows.map(r => r.id), ids => supabase.rpc('invoice_events', { p_invoice_ids: ids })),
    goods_out: about(rows => rows.filter(mayHaveGoodsOut).map(r => r.id), ids => supabase.rpc('invoice_list_goods_out', { p_invoice_ids: ids })),
  }, { named: false, again: false });
}

/** Invoices per payment-method read: well under the API's 1,000-row cap at
 *  about 1.1 payments an invoice. */
const METHOD_BATCH = 200;
const readPaymentMethods = (ids: string[]) => supabase
  .from('invoice_payments')
  .select('invoice_id, payment_methods(name)')
  .in('invoice_id', ids);

/** The methods of these invoices from their payment rows, each once. */
export function methodNamesOf(ids: string[], rows: any[] | null | undefined): Record<string, string[]> {
  const names: Record<string, string[]> = Object.fromEntries(ids.map(id => [id, []]));
  for (const row of rows ?? []) {
    const name = row.payment_methods?.name;
    if (!name) continue;
    const list = (names[row.invoice_id] ??= []);
    if (!list.includes(name)) list.push(name);
  }
  return names;
}

/**
 * The payment methods of these invoices, by invoice, each method once ("Cash",
 * not "Cash, Cash"), read in batches (B16, AFTER-6). `failed` lists the
 * invoices whose batch could not be read, and `error` says why: their names
 * are missing, not empty.
 */
export async function fetchPaymentMethodNames(ids: string[]): Promise<{
  names: Record<string, string[]>; failed: string[]; error: string | null;
}> {
  const wanted = Array.from(new Set(ids.filter(Boolean)));
  const names: Record<string, string[]> = {};
  const failed: string[] = [];
  let error: string | null = null;
  for (let i = 0; i < wanted.length; i += METHOD_BATCH) {
    const slice = wanted.slice(i, i + METHOD_BATCH);
    const { data, error: e } = await readPaymentMethods(slice);
    if (e) { failed.push(...slice); error = error ?? e.message; continue; }
    Object.assign(names, methodNamesOf(slice, data as any[]));
  }
  return { names, failed, error };
}

/**
 * Every exported row carries its own payment methods (AFTER-6). The export
 * used to read them from the screen's state, which the export's own read had
 * not reached yet, so most rows came out blank. A batch that could not be read
 * stops the export rather than leave blanks that look like "no payment".
 */
export async function withPaymentLabels<T extends { id: string }>(rows: T[]): Promise<(T & { payment_methods_label: string })[]> {
  const { names, failed, error } = await fetchPaymentMethodNames(rows.map(r => r.id));
  if (failed.length) {
    throw new Error(`The payment methods of ${failed.length} invoice${failed.length === 1 ? '' : 's'} could not be read${error ? ` (${error})` : ''}. Try the export again.`);
  }
  return rows.map(r => ({ ...r, payment_methods_label: (names[r.id] ?? []).join(', ') }));
}

/** Asked for per request; the database clamps this to its own maximum. */
const EXPORT_BATCH = 200;
/** A stop so a miscounting server cannot spin this loop forever. */
const EXPORT_CEILING = 100000;

/**
 * Every matching invoice, for an export, in controlled batches.
 *
 * Deliberately not one big request: the row limit would truncate it silently,
 * which is the failure XERO_ROW_LIMIT_FIX.md records. onProgress reports rows
 * fetched so a large export can show it is still working.
 */
export async function fetchAllMatchingInvoices(
  q: Omit<InvoiceListQuery, 'page' | 'pageSize'>,
  onProgress?: (fetched: number, total: number) => void,
): Promise<Invoice[]> {
  const rows: Invoice[] = [];
  let offset = 0;
  for (;;) {
    // Advance by the window the database actually returned. Asking for 500 and
    // stepping 500 at a time skipped every row between the server's cap and
    // the next offset, so an export of 1,000 invoices silently held 400.
    const res = await fetchInvoiceWindow(q, EXPORT_BATCH, offset);
    rows.push(...res.rows);
    onProgress?.(rows.length, res.total);
    if (res.rows.length === 0 || rows.length >= res.total) return rows;
    offset += res.rows.length;
    if (offset > EXPORT_CEILING) {
      throw new Error(
        `This export is larger than ${EXPORT_CEILING.toLocaleString()} invoices. Narrow the dates or the store and try again.`,
      );
    }
  }
}
