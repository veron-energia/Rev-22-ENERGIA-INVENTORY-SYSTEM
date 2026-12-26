import { supabase } from '../supabase';
import { fetchAllFrom } from '../supabasePaging';
import { readParts, type OwnRead, type PartReads } from '../partReads';
import { singaporeToday } from '../invoices/business';
import { focWindowStart } from './focSnapshot.mjs';

/**
 * What the Dashboard asks for (571). It opened with 23 requests; now with one
 * for the Sales card, one for the tiles and small cards, and one each for the
 * figures that take the database longer, so that nothing waits for those. All
 * go out together, and each part fails by itself.
 */
export type SalesQuestion = { p_period: string; p_from: string | null; p_to: string | null; p_store_id: string | null };
export type SalesReads = PartReads<'sales' | 'by_store' | 'credit' | 'credit_by_store'>;

/** The Sales card: the figures, each store's, and what was settled from credit. */
export function readSales(args: SalesQuestion): SalesReads {
  const days = { p_period: args.p_period, p_from: args.p_from, p_to: args.p_to };
  return readParts('dashboard_sales_view', args, {
    sales: () => supabase.rpc('dashboard_sales', args),
    by_store: () => supabase.rpc('dashboard_sales_by_store', days),
    credit: () => supabase.rpc('dashboard_credit_spend', args),
    credit_by_store: () => supabase.rpc('dashboard_credit_by_store', days),
  }, { named: false, again: false });
}

const countOf = (table: string, which: (q: any) => any): OwnRead => async () => {
  const { count, error } = await which(supabase.from(table).select('id', { count: 'exact', head: true }));
  return { data: count, error };
};
const notDeleted = (q: any) => q.is('deleted_at', null);

/** A shelf at or under its own limit. */
export type LowStockRow = { kind: 'warehouse' | 'store'; name: string; sku: string; place: string | null; current_qty: number; low_stock_threshold: number };

/** Inventory and products are joined in the browser here, so a truncated read
 *  would silently drop products out of the list instead of erroring: paged. */
async function lowStock(): Promise<{ data: LowStockRow[] }> {
  const [wh, st, prods, whs, sts] = await Promise.all([
    fetchAllFrom<any>('warehouse_inventory'),
    fetchAllFrom<any>('store_inventory'),
    fetchAllFrom<any>('products', 'id,name,sku'),
    fetchAllFrom<any>('warehouses', 'id,name'),
    fetchAllFrom<any>('stores', 'id,name'),
  ]);
  const product = new Map(prods.map(p => [p.id, p]));
  const low = (kind: LowStockRow['kind'], shelves: any[], places: any[], at: string): LowStockRow[] => {
    const place = new Map(places.map(p => [p.id, p.name]));
    return shelves.filter(i => i.low_stock_threshold > 0 && i.current_qty <= i.low_stock_threshold && product.has(i.product_id))
      .map(i => ({ kind, name: product.get(i.product_id).name, sku: product.get(i.product_id).sku, place: place.get(i[at]) ?? null,
        current_qty: i.current_qty, low_stock_threshold: i.low_stock_threshold }));
  };
  return { data: [...low('warehouse', wh, whs, 'warehouse_id'), ...low('store', st, sts, 'store_id')] };
}

/** The tiles' figures and the small cards: quick for the database. */
const TILES = {
  products_count: countOf('products', notDeleted),
  warehouses_count: countOf('warehouses', notDeleted),
  stores_count: countOf('stores', notDeleted),
  transfers_pending: countOf('transfer_requests', q => q.eq('status', 'pending')),
  approvals_pending: countOf('approval_requests', q => q.in('request_type', ['invoice_refund', 'invoice_cancel', 'adjustment']).eq('status', 'pending')),
  transfer_alerts: () => supabase.rpc('transfer_receipt_alerts'),
  negative_stock: () => supabase.rpc('tiktok_negative_stock_alerts'),
  low_stock: lowStock,
} satisfies Record<string, OwnRead>;
const rentals: OwnRead = async () =>
  ({ data: await fetchAllFrom<any>('rentals', 'id,status,expected_return_date', q => q.in('status', ['paid', 'active'])) });

export interface DashboardReads {
  /** `rentals` for Managers and above. */
  tiles: PartReads<keyof typeof TILES> & Partial<PartReads<'rentals'>>;
  /** The summary cards, for the roles that see them (406 answers Owners, Admins and Managers only). */
  summary: PartReads<'summary'> | null;
  cards: PartReads<'alerts' | 'foc_lines' | 'store_names' | 'customer_sources'>;
}

export function readDashboard(manager: boolean): DashboardReads {
  const focToday = singaporeToday();
  return {
    tiles: manager ? readParts('dashboard_cards', {}, { ...TILES, rentals }) : readParts('dashboard_cards', {}, TILES),
    summary: manager ? readParts('dashboard_cards', {}, { summary: () => supabase.rpc('dashboard_summary') }) : null,
    cards: readParts('dashboard_cards', { p_foc_from: focWindowStart(focToday), p_foc_to: focToday }, {
      alerts: () => supabase.rpc('dashboard_alerts_summary'),
      // The last 30 days of the FOC report: the stores this login may see,
      // settled invoices, by invoice date. It names a store by its id.
      foc_lines: () => supabase.rpc('report_foc_lines', { p_from: focWindowStart(focToday), p_to: focToday, p_store_id: null }),
      store_names: () => supabase.from('stores').select('id,name'),
      customer_sources: () => supabase.rpc('report_customer_sources', { p_from: null, p_to: null }),
    }),
  };
}
