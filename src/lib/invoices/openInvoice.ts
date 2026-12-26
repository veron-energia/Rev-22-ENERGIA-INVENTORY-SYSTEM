import { supabase } from '../supabase';
import { anyUnread, once, readParts, type OwnReads, type PartAnswer, type PartReads } from '../partReads';
import type { Invoice, InvoiceItem } from '../../types';

/** What the invoice window and the customer copies show, the invoice's own full
 *  row first. All of it is in before a copy can be made or the invoice corrected. */
type ViewPart = 'invoice' | 'names' | 'goods' | 'bill_to' | 'payment_sources' | 'items' | 'payments' | 'service_staff'
  | 'financial' | 'event_guests' | 'refunds' | 'promotion_items' | 'promotion_selections' | 'vouchers' | 'exchange'
  | 'revisions' | 'customer';
/** What stands beside it, each shown once it is in: no copy waits for these. */
type RestPart = 'effective_affiliate' | 'revision_history' | 'request' | 'credit_balances' | 'wallet_availability'
  | 'credit_receivers' | 'cancel_plan' | 'refund_options' | 'waiting_sales' | 'waiting_rentals';
/** Read only for whom, and when, it is shown. */
type AskedPart = 'staff_may_correct' | 'rentals_awaiting_return' | 'benefit_review' | 'document_links' | 'warehouses';

export type InvoiceReads = {
  id: string;
  view: PartReads<ViewPart>;
  rest: PartReads<RestPart> & Partial<PartReads<AskedPart>>;
};

const nothing: PartAnswer = { data: null, error: null };
const none: PartAnswer = { data: [], error: null };
const WAITING = 'id,status,warehouse_id,source_store_id,invoice_item_id,special_products(name)';

/**
 * Everything an opened invoice shows (571), in two requests side by side: what
 * the window and the copies are made of, and the rest. It was thirty requests
 * in five rounds. A database without invoice_open still gets those reads, the
 * dependent ones after the row or the lines they ask about.
 *
 * `first`: the invoice is not on screen yet, so its Owner and Manager panels
 * that read once per invoice (historical benefits, links sent) read now.
 */
export function readInvoice(id: string, ask: {
  staff: boolean; manages: boolean; first: boolean; warehouses: boolean;
  /** The list's row, for when the full one cannot be read. */
  known?: Invoice;
}): InvoiceReads {
  const of = { p_invoice_id: id };
  const row = once(() => supabase.from('invoices').select('*').eq('id', id).maybeSingle());
  const lines = once(() => supabase.from('invoice_items').select('*').eq('invoice_id', id));
  const financial = once(() => supabase.rpc('invoice_financial_position', of));
  const invoice = async (): Promise<Partial<Invoice>> => (await row()).data ?? ask.known ?? {};
  const items = async (): Promise<InvoiceItem[]> => (await lines()).data ?? [];

  const view: OwnReads<ViewPart> = {
    invoice: row,
    names: () => supabase.rpc('invoice_display_names', of),
    goods: () => supabase.rpc('invoice_goods_status', of),
    bill_to: () => supabase.rpc('invoice_bill_to_source', of),
    payment_sources: () => supabase.rpc('invoice_payment_credit_sources', of),
    items: lines,
    payments: () => supabase.from('invoice_payments').select('*').eq('invoice_id', id),
    service_staff: () => supabase.from('invoice_service_staff').select('staff_id').eq('invoice_id', id),
    financial,
    // Which event this is a sale of, and the people on its tickets (370).
    event_guests: () => supabase.rpc('invoice_event_guests', of),
    // Its refunds: which went back into the wallet, under the wallet
    // credit's line on the copies and the screen (13 Nov 2026).
    refunds: () => supabase.from('invoice_refunds').select('id,payment_id,amount,credit_returned,created_at,reason').eq('invoice_id', id),
    // Promotion contents: fixed items of the promotions on this invoice + this invoice's chosen selections.
    promotion_items: async () => {
      const ids = (await items()).filter(i => i.line_kind === 'promotion' && (i as any).promotion_id).map(i => (i as any).promotion_id);
      return ids.length ? supabase.from('promotion_items').select('*').in('promotion_id', ids) : none;
    },
    promotion_selections: async () => {
      const ids = (await items()).map(i => i.id);
      return ids.length ? supabase.from('invoice_promotion_selections').select('*').in('invoice_item_id', ids) : none;
    },
    // The vouchers this invoice was given (on its lines or the whole invoice),
    // whatever their state now.
    vouchers: async () => {
      const [its, inv] = await Promise.all([items(), invoice()]);
      const ids = Array.from(new Set([...its.map(i => i.line_voucher_id), (inv as any).discount_voucher_id].filter(Boolean) as string[]));
      return ids.length ? supabase.from('vouchers').select('*').in('id', ids) : none;
    },
    exchange: async () => ((await invoice() as any).is_exchange ? supabase.rpc('exchange_invoice_details', of) : nothing),
    revisions: () => supabase.from('invoice_revisions').select('id, invoice_id, revision_no, edited_by, edit_reason, edited_at')
      .eq('invoice_id', id).order('revision_no', { ascending: false }),
    customer: async () => {
      const { customer_id } = await invoice();
      return customer_id ? supabase.from('customers').select('id, full_name, phone, email, referred_by, date_of_birth').in('id', [customer_id]) : none;
    },
  };
  const rest: OwnReads<RestPart> & Partial<OwnReads<AskedPart>> = {
    effective_affiliate: () => supabase.rpc('invoice_effective_affiliate', of),
    revision_history: () => supabase.rpc('invoice_revision_history', of),
    request: () => supabase.rpc('invoice_request_status', of),
    credit_balances: async () => {
      const { customer_id } = await invoice();
      return customer_id ? supabase.rpc('customer_credit_balances', { p_customer_id: customer_id }) : nothing;
    },
    wallet_availability: async () => ((await invoice()).customer_id ? supabase.rpc('invoice_wallet_availability', of) : nothing),
    // Read only while Record Payment can show.
    credit_receivers: async () => {
      const inv = await invoice();
      return inv.customer_id && !['paid', 'cancelled', 'refunded', 'completed_foc'].includes(String(inv.status))
        ? supabase.rpc('invoice_credit_receivers', of) : nothing;
    },
    cancel_plan: async () => (owesRefundOnCancelled((await financial()).data) ? readCancelPlan(id) : nothing),
    refund_options: () => supabase.rpc('invoice_refund_options', of),
    waiting_sales: () => supabase.from('special_sales').select(`${WAITING},sale_no`).eq('invoice_id', id),
    waiting_rentals: () => supabase.from('rentals').select(`${WAITING},rental_no`).eq('invoice_id', id),
  };
  if (ask.staff) {
    rest.staff_may_correct = async () => {
      const inv = await invoice() as any;
      return ['paid', 'partially_paid'].includes(String(inv.status)) && !inv.is_topup && !inv.is_exchange
        ? supabase.rpc('staff_may_correct_invoice', of) : { data: false };
    };
  }
  if (ask.manages) rest.rentals_awaiting_return = () => supabase.rpc('invoice_rentals_awaiting_return', of);
  if (ask.manages && ask.first) {
    rest.benefit_review = () => supabase.rpc('invoice_benefit_review_options', of);
    rest.document_links = () => supabase.rpc('document_links', { p_doc_kind: 'invoice', p_doc_id: id });
  }
  if (ask.warehouses) rest.warehouses = () => supabase.from('warehouses').select('id,name').is('deleted_at', null).order('name');

  return { id, view: readParts('invoice_open', of, view), rest: readParts('invoice_open', of, rest as OwnReads<RestPart>) };
}

/** What the copies and a correction are made of: the invoice's own row, its
 *  lines and its payments; and why, when one of the three could not be read. */
export async function readOwnRows({ view }: InvoiceReads): Promise<PartAnswer> {
  const own = await Promise.all([view.invoice, view.items, view.payments]);
  return { data: own[0].data, error: own.find(part => anyUnread({ part }))?.error ?? null };
}

/** 409: a cancelled invoice still holding money. Only then is it asked what its
 *  customer already had from it: the cancellation's own plan says. */
export const owesRefundOnCancelled = (financial: any) =>
  financial?.status === 'cancelled' && Number(financial?.refund_due ?? 0) > 0.005;
export const readCancelPlan = (id: string) =>
  supabase.rpc('invoice_action_plan', { p_invoice_id: id, p_action: 'cancel', p_lines: [] });
