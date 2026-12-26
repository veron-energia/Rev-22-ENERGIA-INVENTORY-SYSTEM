import { supabase, fetchCustomersByIds } from '../supabase';
import { appLists, type AppList } from '../appLists';
import { allParts, once, readParts, settle, type OwnRead, type PartAnswer } from '../partReads';
import { docInvoiceIds } from './specialDocs';

/**
 * What Special & Rentals and the Consignment page ask for (571). Special opened
 * with 27 requests in three rounds, one of them for every item that waits; now
 * it sends four, side by side. Consignment, the catalogue alone, sends two.
 * None of these ever rejects: every answer says by itself what could not be
 * read.
 */
type Answers<P extends string> = Record<P, PartAnswer>;
export interface SpecialReads {
  tables: Promise<Partial<Answers<'products' | 'products_all' | 'sales' | 'rentals' | 'customers' | 'invoices'
    | 'waiting' | 'waiting_marks' | 'products_available'>>>;
  lists: Promise<Partial<Answers<AppList>>>;
  /** The people a receipt may be signed for. */
  staff: Promise<PartAnswer> | null;
  /** Where the waiting items can come from, and what the Add form offers: they take longer, and the tables do not wait for them. */
  places: Promise<Answers<'waiting_availability' | 'products_available'>> | null;
}

export const rowsOf = (answer: PartAnswer | null | undefined): any[] => answer?.data ?? [];

const products: OwnRead = () => supabase.from('special_products').select('*').is('deleted_at', null).order('name');
const products_available: OwnRead = () => supabase.rpc('products_available_as_special');

export function readSpecial(): SpecialReads {
  const sales = once(() => supabase.from('special_sales').select('*').order('created_at', { ascending: false }));
  const rentals = once(() => supabase.from('rentals').select('*').order('created_at', { ascending: false }));
  const documents = async () => [...rowsOf(await sales()), ...rowsOf(await rentals())];
  const waiting = once(() => supabase.rpc('special_docs_awaiting_fulfilment'));
  return {
    tables: allParts(readParts('special_page', {}, {
      products,
      // Every special product, deleted ones too.
      products_all: () => supabase.from('special_products').select('id,name,product_id'),
      sales,
      rentals,
      // Exactly the customers these sales and rentals name, with the columns the
      // row actions need (their email too). Correct at any table size, and it
      // reaches customers who have since been deleted, whose historical sale
      // still names them.
      customers: async () => ({ data: await fetchCustomersByIds((await documents()).map(x => x.customer_id)) }),
      invoices: async () => {
        const ids = docInvoiceIds(await documents());
        return ids.length > 0 ? supabase.from('invoices').select('id,invoice_no,status').in('id', ids) : { data: [] };
      },
      waiting,
      // 547: those the customer already has.
      waiting_marks: async () => {
        const ids = rowsOf(await waiting()).map(r => r.doc_id);
        return ids.length > 0 ? supabase.rpc('special_waiting_collected', { p_doc_ids: ids }) : { data: [] };
      },
    })),
    lists: allParts(appLists('warehouses', 'payment_methods', 'stores', 'stores_all', 'suppliers', 'product_suppliers', 'product_costs',
      'warehouse_inventory', 'store_inventory')),
    staff: settle(() => supabase.from('profiles').select('id,full_name').is('deleted_at', null)),
    places: allParts(readParts('special_page', {}, {
      // `{ <special product>: { data, error } }`, one for each that waits: one
      // that cannot be read leaves the others alone.
      waiting_availability: async () => {
        const ids = [...new Set<string>(rowsOf(await waiting()).map(r => r.special_product_id))];
        return { data: Object.fromEntries(await Promise.all(ids.map(async id =>
          [id, await settle(() => supabase.rpc('special_product_availability', { p_special_product_id: id }))]))) };
      },
      products_available,
    }, { again: false })),
  };
}

export const readConsignment = (): SpecialReads => ({
  tables: allParts(readParts('special_page', {}, { products, products_available })),
  lists: allParts(appLists('warehouses', 'stores', 'suppliers', 'product_suppliers', 'warehouse_inventory', 'store_inventory')),
  staff: null,
  places: null,
});
