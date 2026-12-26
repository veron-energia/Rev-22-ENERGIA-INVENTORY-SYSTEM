import { supabase } from './supabase';
import { fetchAllFrom } from './supabasePaging';
import { readParts, type OwnRead, type OwnReads, type PartReads } from './partReads';

/**
 * The lists that forms and names need (571): stores, products, prices and so
 * on. A page names the ones it needs and gets them in one request; beside each
 * stands the read the pages made before, for a database without app_lists.
 */
const OWN = {
  stores: () => supabase.from('stores').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  // Closed and deleted ones too.
  stores_all: () => supabase.from('stores').select('*').order('name'),
  products: () => supabase.from('products').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  product_costs: () => supabase.from('products').select('id,default_cost_price'),
  payment_methods: () => supabase.from('payment_methods').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  // Every wallet method, switched off or deleted included.
  wallet_method_ids: () => supabase.from('payment_methods').select('id').eq('is_wallet_credit', true),
  store_product_prices: async () => ({ data: await fetchAllFrom<any>('store_product_prices', '*', q => q.is('deleted_at', null)), error: null }),
  store_prices_active: () => supabase.from('store_product_prices').select('store_id,product_id,selling_price,is_active').eq('is_active', true),
  vouchers: () => supabase.from('vouchers').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  promotions: () => supabase.from('promotions').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  promotion_choice_groups: () => supabase.from('promotion_choice_groups').select('*'),
  promotion_items: () => supabase.from('promotion_items').select('*'),
  promotion_choice_options: () => supabase.from('promotion_choice_options').select('*'),
  store_inventory: () => supabase.from('store_inventory').select('store_id,product_id,current_qty'),
  warehouses: () => supabase.from('warehouses').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  warehouse_inventory: () => supabase.from('warehouse_inventory').select('warehouse_id,product_id,current_qty'),
  profiles_active: () => supabase.from('profiles').select('id,full_name,role,work_phone,is_active').is('deleted_at', null).eq('is_active', true),
  my_assigned_store_id: () => supabase.rpc('my_assigned_store_id'),
  my_assigned_stores: () => supabase.rpc('my_assigned_stores'),
  special_products: () => supabase.from('special_products').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
  therapy_packages: () => supabase.from('unlimited_therapy_packages').select('*').is('deleted_at', null).eq('is_active', true).order('duration_months'),
  therapy_store_prices: () => supabase.from('unlimited_therapy_store_prices').select('*').is('deleted_at', null),
  voucher_store_prices: () => supabase.from('voucher_store_prices').select('*').is('deleted_at', null),
  promotion_store_prices: () => supabase.from('promotion_store_prices').select('*').is('deleted_at', null),
  active_foc_reasons: () => supabase.rpc('active_foc_reasons'),
  therapy_services: () => supabase.from('therapy_services').select('*').eq('is_active', true).order('name'),
  therapy_service_stores: () => supabase.from('therapy_service_stores').select('*'),
  suppliers: () => supabase.from('suppliers').select('id,name,phone,is_active,deleted_at').order('name'),
  product_suppliers: () => supabase.from('product_suppliers').select('product_id,supplier_id'),
  class_vouchers: () => supabase.from('class_vouchers').select('voucher_id'),
} satisfies Record<string, OwnRead>;

export type AppList = keyof typeof OWN;

/** These lists, in one request. A list that could not be read says so by itself. */
export function appLists<P extends AppList>(...names: P[]): PartReads<P> {
  const own = {} as OwnReads<P>;
  for (const name of names) own[name] = OWN[name];
  return readParts('app_lists', {}, own);
}
