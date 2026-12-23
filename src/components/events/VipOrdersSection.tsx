import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Ban, Crown, RefreshCw, RotateCcw, XCircle } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../context/AuthContext';
import { isOwnerOrManager } from '../../types';
import { Modal, ReasonModal } from '../ui';
import { ExcelColumn, ExcelExportButton } from '../ExcelExport';
import {
  EventRow, VIP_ORDER_STATUS_BADGE, VIP_ORDER_STATUS_LABELS, VIP_PROVIDER_LABELS, VipDouble, VipOrder, VipOrderList, WEB_ORDER_MODE_BADGE,
  WEB_ORDER_MODE_LABELS, alreadyVipConfirmText, alreadyVipText, fmtDate, fmtDateTime, money, normalizeVipDoubles,
  normalizeVipOrderList, sgStamp, slug, vipCheckoutText, vipOrderAlreadyVip, vipOrderCanClose,
  vipOrderCanDismiss, vipOrderCanInvoice, vipOrderCanRestore, vipOrderCheckoutClosed, vipOrderClosedRefunded, vipOrderRefundOpen,
  vipCheckoutGroupText, vipOrderHoldText, vipOrderUnpaidCheckout, vipOrderGetsVip, vipOrderHasEntry, vipOrderTicketCounts, vipPersonTicketText,
} from './model';

/*
 * Website orders → VIP orders (436): the VIP payments the event's own website
 * sent. HitPay payments are invoiced at once while the website is Live (one
 * invoice per person, each paid with the payment's reference); PayNow and
 * bank transfers always wait here for an Owner, Admin or Manager to confirm
 * the money arrived (Create invoices; when the buyer typed another amount
 * than the order costs, an Owner or Manager enters what really arrived, which
 * the server audits). An order that needs a look says why. A
 * transfer or a test is dismissed (and restored) with a reason; an order
 * whose money was refunded outside the app is closed as refunded by an Owner
 * or Manager (415's rule). HitPay's refund notices are shown until the VIP
 * invoices are cancelled or refunded here, with the app's own refund flow, or
 * that much is recorded as refunded on them (a part refund an Owner or
 * Manager records when a VIP voucher was already used, 436 round 3).
 *
 * 444 (the owner, 21 Oct 2026: "Staff can close it"): a HitPay checkout opened
 * and left without paying is shown by default while it is open ("Online
 * payment started, not paid (until HH:MM)"), and an Owner or Manager closes
 * it with a reason ("Close unpaid checkout"; it is not restored: the person
 * starts a new one). The owner, 22 Oct 2026: not an Admin, so an Admin is not
 * shown the button (the server refuses them too). If HitPay reports a payment for a closed checkout
 * later, it waits here (needs review) to be refunded or invoiced by hand.
 *
 * The decision of 11 Nov 2026: a customer paid once by PayNow, reported it on the website, and was sold the VIP at
 * the counter for the same money. An order waiting for invoices whose person already holds a VIP paid on an invoice
 * (the Guests tab's list of customers holding two) says "Already VIP on INV-…: if it is the same money, Dismiss this
 * order", and Create invoices asks for a tick ("the money arrived twice") before recording a second payment. When that
 * list cannot be read, Create invoices says it could not check.
 *
 * 564: an order can also buy the entry fee (a Standard ticket) or a VIP upgrade, for each person. Then the section is
 * called Website payments, each person shows their ticket and amount, and the sentences name the real tickets.
 * An event whose website takes no entry fee, with only VIP orders, is as before.
 *
 * 566: a transfer nobody has confirmed holds its VIP places on the website for a time only, and its row says until when,
 * or that this is over. Create invoices confirms its money: if VIP is full then, it waits here, and its money counts.
 */

type Filter = 'current' | 'waiting' | 'all';
const FILTERS: { value: Filter; label: string }[] = [
  { value: 'current', label: 'All but dismissed and expired checkouts' },
  { value: 'waiting', label: 'Waiting for invoices' },
  { value: 'all', label: 'All, dismissed and expired too' },
];
// 444: an open checkout is shown by default, so it can be closed.
const shown = (o: VipOrder, f: Filter) =>
  f === 'all' || (f === 'waiting' ? vipOrderCanInvoice(o) : o.status !== 'dismissed' && !(o.status === 'pending' && o.expired));
/** 444: "Online payment started, not paid (until 14:35)", or that it expired. */
const unpaidText = (o: VipOrder) => (o.expired ? 'Not paid: the checkout expired'
  : vipCheckoutText({ order_id: o.order_id, opened_at: o.checkout_opened_at, expires_at: o.expires_at, people: o.quantity }));

const paidText = (o: VipOrder) => (o.provider === 'hitpay'
  ? (o.paid_at ? fmtDateTime(o.paid_at) : null)
  : (o.paid_on ? fmtDate(o.paid_on) : null));

export const VIP_ORDER_COLUMNS: ExcelColumn<VipOrder>[] = [
  { header: 'Started (SGT)', value: o => sgStamp(o.created_at) },
  { header: 'Order ID', value: o => o.order_id },
  { header: 'Paid through', value: o => VIP_PROVIDER_LABELS[o.provider] },
  { header: 'Status', value: o => VIP_ORDER_STATUS_LABELS[o.status] },
  { header: 'Payer', value: o => o.payer_name ?? '' },
  { header: 'Payer email', value: o => o.payer_email ?? '' },
  { header: 'Payer phone', value: o => o.payer_phone ?? '' },
  { header: 'People', value: o => o.people.map(p => p.name).join(', ') },
  { header: 'Tickets', value: o => o.people.map(p => vipPersonTicketText(p)).join(', ') },
  { header: 'Total S$', value: o => o.amount_total },
  { header: 'Paid S$', value: o => o.amount_paid },
  { header: 'Paid at / on', value: o => (o.provider === 'hitpay' ? sgStamp(o.paid_at) : o.paid_on ?? '') },
  { header: 'Reference', value: o => (o.provider === 'hitpay' ? o.hitpay_payment_id ?? o.hitpay_payment_request_id ?? '' : o.reference ?? '') },
  { header: 'Invoice nos', value: o => o.people.map(p => p.invoice_no).filter(Boolean).join(', ') },
  { header: 'Reason', value: o => o.review_reason ?? '' },
  { header: 'Refunded in HitPay S$', value: o => (o.refunded_total ? o.refunded_total : null) },
  { header: 'Test', value: o => (o.is_test ? 'Y' : 'N') },
];

export const VipOrdersSection: React.FC<{
  event: EventRow;
  /** Invoices were made, or an order was set aside or taken up again: the guest list and the VIP places change. */
  onInvoiced: () => void;
  /** Whether the event has website settings, once known (the channel part can hide then). */
  onLoaded?: (hasSettings: boolean) => void;
  /** 564: the event's website takes the entry fee at sign-up. */
  takesEntry?: boolean;
}> = ({ event, onInvoiced, onLoaded, takesEntry = false }) => {
  const { profile } = useAuth();
  const canCloseRole = isOwnerOrManager(profile?.role);
  const [list, setList] = useState<VipOrderList | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>('current');
  const [confirming, setConfirming] = useState<VipOrder | null>(null);
  // What arrived, as an Owner or Manager enters it for a transfer whose typed
  // amount is not the order's total (S$, as typed).
  const [arrived, setArrived] = useState('');
  const [confirmErr, setConfirmErr] = useState<string | null>(null);
  const [dismissing, setDismissing] = useState<VipOrder | null>(null);
  const [closing, setClosing] = useState<VipOrder | null>(null);
  const [closingCheckout, setClosingCheckout] = useState<VipOrder | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  // 11 Nov 2026: the customers holding two VIP payments for this event (the Guests tab's list), read with the orders;
  // false when it could not be read, so Create invoices says it could not check.
  const [doubles, setDoubles] = useState<VipDouble[]>([]);
  const [doublesRead, setDoublesRead] = useState(true);
  // Create invoices on an order whose person is already VIP goes on only once this is ticked.
  const [paidTwice, setPaidTwice] = useState(false);
  // The latest callback, so a parent's inline function does not reload the list.
  const loaded = useRef(onLoaded);
  loaded.current = onLoaded;

  const load = useCallback(async () => {
    setLoading(true);
    const [orders, extras] = await Promise.all([
      supabase.rpc('event_vip_orders_list', { p_event_id: event.id }),
      supabase.rpc('event_web_guest_extras', { p_event_id: event.id }),
    ]);
    setLoading(false);
    setDoubles(extras.error ? [] : normalizeVipDoubles((extras.data as { vip_doubles?: unknown } | null)?.vip_doubles));
    setDoublesRead(!extras.error);
    // A database without 436, or no access: nothing to show here.
    if (orders.error) { setList(null); loaded.current?.(false); return; }
    const l = normalizeVipOrderList(orders.data);
    setList(l);
    loaded.current?.(!!l.settings);
  }, [event.id]);
  useEffect(() => { void load(); }, [load]);

  const orders = useMemo(() => list?.orders ?? [], [list]);
  const rows = useMemo(() => orders.filter(o => shown(o, filter)), [orders, filter]);
  if (!list?.settings) return null;
  const s = list.settings;
  const canClose = canCloseRole && list.can_close;
  const methodName = (o: VipOrder) => (o.provider === 'hitpay' ? s.hitpay_method_name : o.provider === 'paynow' ? s.paynow_method_name : s.bank_method_name);

  // A transfer whose typed amount is not the order's total: what arrived may be entered.
  const amountDiffers = (o: VipOrder) => o.provider !== 'hitpay' && o.amount_paid !== o.amount_total;
  const openConfirm = (o: VipOrder) => {
    setConfirmErr(null);
    setArrived(o.amount_paid != null ? o.amount_paid.toFixed(2) : '');
    setPaidTwice(false);
    setConfirming(o);
  };
  const confirmAlready = confirming ? vipOrderAlreadyVip(confirming, doubles) : [];
  const createInvoices = async () => {
    const o = confirming;
    if (!o) return;
    if (confirmAlready.length && !paidTwice) return;
    // Sent only when an Owner or Manager changed it; the server checks the role and audits it.
    let amountCents: number | null = null;
    if (amountDiffers(o) && canCloseRole) {
      const v = Number(arrived.trim());
      if (!arrived.trim() || !Number.isFinite(v) || v < 0) { setConfirmErr('Enter the amount that arrived, in S$.'); return; }
      const cents = Math.round(v * 100);
      if (cents !== (o.amount_paid == null ? null : Math.round(o.amount_paid * 100))) amountCents = cents;
    }
    setConfirming(null); setBusyId(o.id); setErr(null); setNotice(null);
    const { data, error } = await supabase.rpc('event_vip_order_invoice', amountCents == null
      ? { p_order_id: o.id }
      : { p_order_id: o.id, p_amount_cents: amountCents });
    setBusyId(null);
    if (error) { setErr(error.message); return; }
    const r = (data ?? {}) as { status?: string; review_reason?: string | null; invoice_nos?: string[] };
    if (r.status === 'invoiced') {
      setNotice(`${o.order_id} is invoiced: ${(r.invoice_nos ?? []).join(', ')}.`);
      onInvoiced();
    } else {
      setErr(`${o.order_id} still waits: ${r.review_reason ?? r.status ?? ''}`);
    }
    await load();
  };
  const setDismissed = async (o: VipOrder, dismiss: boolean, reason: string | null): Promise<string | null> => {
    setBusyId(o.id); setErr(null);
    const { error } = await supabase.rpc('event_vip_order_dismiss', { p_order_id: o.id, p_reason: reason, p_dismiss: dismiss });
    setBusyId(null);
    if (error) return error.message;
    // The guest list and To match say "Online payment started, not paid" until they are read again; and (560) the order
    // gave up or took back its VIP places.
    onInvoiced();
    await load();
    return null;
  };
  const setClosed = async (o: VipOrder, close: boolean, reason: string | null): Promise<string | null> => {
    setBusyId(o.id); setErr(null);
    const { error } = await supabase.rpc('event_vip_order_close_refunded', { p_order_id: o.id, p_reason: reason, p_close: close });
    setBusyId(null);
    if (error) return error.message;
    onInvoiced(); // 560: the order gave up or took back its VIP places
    await load();
    return null;
  };
  const restore = async (o: VipOrder) => { const f = await setDismissed(o, false, null); if (f) setErr(f); };
  // 444: closing an unpaid checkout is event_vip_order_dismiss on it (the server checks nothing was paid).
  const closeCheckout = async (o: VipOrder, reason: string): Promise<string | null> => {
    const f = await setDismissed(o, true, reason);
    if (!f) setNotice(`${o.order_id}'s unpaid checkout is closed. If HitPay reports a payment for it later, it waits here to be refunded.`);
    return f;
  };
  const reopen = async (o: VipOrder) => { const f = await setClosed(o, false, null); if (f) setErr(f); };

  // 564: any ticket but a plain VIP, or a website that takes the entry fee: these are payments, not only VIP orders.
  const payments = takesEntry || orders.some(vipOrderHasEntry);
  const title = payments ? 'Website payments' : 'VIP orders';
  const waiting = orders.filter(vipOrderCanInvoice).length;
  const refunds = orders.filter(vipOrderRefundOpen).length;

  return (
    <div className="events-vip-orders" data-vip-orders>
      <div className="card events-web-head">
        <div className="events-head-top">
          <div className="events-web-mode">
            <Crown size={16} /><strong>{title}</strong>
            <span className={WEB_ORDER_MODE_BADGE[s.mode]}>Website: {WEB_ORDER_MODE_LABELS[s.mode]}</span>
          </div>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <select value={filter} onChange={e => setFilter(e.target.value as Filter)} aria-label={payments ? 'Website payment status' : 'VIP order status'}>
              {FILTERS.map(f => <option key={f.value} value={f.value}>{f.label}</option>)}
            </select>
            <button className="btn btn-secondary btn-sm" onClick={() => void load()}>
              <RefreshCw size={13} className={loading ? 'spin' : ''} /> Refresh
            </button>
            <ExcelExportButton rows={orders} columns={VIP_ORDER_COLUMNS} filename={`${payments ? 'website-payments' : 'vip-orders'}-${slug(event.name)}`} sheetName={title} />
          </div>
        </div>
        <div className="events-sub">
          {orders.length} order{orders.length === 1 ? '' : 's'}{waiting ? ` · ${waiting} waiting for invoices` : ''}
          {refunds ? ` · ${refunds} refunded in HitPay` : ''} · invoices at {s.store_name ?? '—'} · event code {s.code}
        </div>
      </div>
      {err && <div className="alert alert-danger" role="alert"><span>⚠</span><div>{err}</div></div>}
      {notice && <div className="alert alert-info" role="status"><span>✓</span><div>{notice}</div></div>}

      <div className="card">
        <div className="table-wrap">
          {rows.length === 0 ? (
            <div className="empty-state"><p style={{ fontWeight: 600 }}>{orders.length ? (payments ? 'No website payment matches' : 'No VIP order matches') : (payments ? 'No website payments yet' : 'No VIP orders yet')}</p></div>
          ) : (
            <table className="events-table events-vip-table">
              <thead>
                <tr><th>Payer</th><th>People</th><th className="events-num">Total S$</th><th>Paid</th><th>Status</th><th></th></tr>
              </thead>
              <tbody>
                {rows.map(o => (
                  <tr key={o.id} data-vip-order={o.order_id} className={o.status === 'dismissed' ? 'events-row-cancelled' : undefined}>
                    <td className="events-web-wide">
                      <strong>{o.payer_name ?? '—'}</strong>{' '}
                      <span className="badge badge-muted">{VIP_PROVIDER_LABELS[o.provider]}</span>
                      {o.is_test && <> <span className="badge badge-accent" title="Sent with the website's test key: nothing was made">Test</span></>}
                      <div className="events-sub">{[o.payer_phone, o.payer_email].filter(Boolean).join(' · ')}</div>
                      <div className="events-sub">{o.order_id}</div>
                    </td>
                    <td className="events-web-wide">
                      {o.people.map(p => (
                        <div key={p.person_id}>
                          {p.name}{' '}
                          {p.match === 'held'
                            ? <span className="badge badge-danger" title="Link them to a customer on the Guests tab first">To match</span>
                            : p.customer_name ? <span className="events-sub">({p.customer_name})</span> : null}
                          {vipOrderHasEntry(o) && <span className="events-sub" data-person-ticket> · {vipPersonTicketText(p)}</span>}
                          {p.invoice_no && <span className="events-sub"> · {p.invoice_no}{p.invoice_status && ['cancelled', 'refunded'].includes(p.invoice_status) ? ` (${p.invoice_status})` : ''}</span>}
                        </div>
                      ))}
                    </td>
                    <td className="events-num">
                      {money(o.amount_total)}
                      {o.quantity > 1 && !vipOrderHasEntry(o) && <div className="events-sub">{o.quantity} × {money(o.unit_amount)}</div>}
                      {o.amount_paid != null && o.amount_paid !== o.amount_total && <div className="events-sub">paid {money(o.amount_paid)}</div>}
                    </td>
                    <td>
                      {paidText(o) ?? <span className="events-muted" data-unpaid>{o.status === 'pending' ? unpaidText(o) : '—'}</span>}
                      {o.provider !== 'hitpay' && o.reference && <div className="events-sub">ref {o.reference}</div>}
                    </td>
                    <td className="events-web-status">
                      <span className={`${VIP_ORDER_STATUS_BADGE[o.status]} events-status-badge`}>
                        {vipOrderCheckoutClosed(o) ? 'Checkout closed'
                          : o.status === 'pending' && o.expired ? 'Checkout expired' : VIP_ORDER_STATUS_LABELS[o.status]}
                      </span>
                      {o.review_reason && o.status !== 'invoiced' && <div className="events-sub">{o.review_reason}</div>}
                      {vipOrderHoldText(o) && <div className="events-sub" data-vip-hold>{vipOrderHoldText(o)}</div>}
                      {(() => {
                        const already = alreadyVipText(o, vipOrderAlreadyVip(o, doubles));
                        return already && <div className="events-sub events-vip-refund" data-already-vip={o.order_id}>{already}</div>;
                      })()}
                      {o.test_note && <div className="events-sub">{o.test_note}</div>}
                      {vipOrderRefundOpen(o) && (
                        <div className="events-sub events-vip-refund">
                          HitPay refunded {money(o.refunded_total)}{o.refund_noted_at ? ` on ${fmtDateTime(o.refund_noted_at)}` : ''}:
                          cancel or refund the VIP invoice(s) here with the usual refund (once a VIP voucher was
                          used, an Owner or Manager records a part refund instead).
                        </div>
                      )}
                    </td>
                    <td className="events-web-actions-cell">
                      <div className="events-actions events-web-actions">
                        {vipOrderCanInvoice(o) && (
                          <button className="btn btn-primary btn-sm" disabled={busyId === o.id} onClick={() => openConfirm(o)}>Create invoices</button>
                        )}
                        {canClose && vipOrderUnpaidCheckout(o) && (
                          <button className="btn btn-secondary btn-sm" disabled={busyId === o.id} data-close-checkout={o.order_id}
                            onClick={() => setClosingCheckout(o)}>
                            <XCircle size={13} /> Close unpaid checkout
                          </button>
                        )}
                        {vipOrderCanDismiss(o) && (
                          <button className="btn btn-secondary btn-sm" disabled={busyId === o.id} onClick={() => setDismissing(o)}>
                            <XCircle size={13} /> Dismiss
                          </button>
                        )}
                        {vipOrderCanRestore(o) && (
                          <button className="btn btn-secondary btn-sm" disabled={busyId === o.id} onClick={() => void restore(o)}>
                            <RotateCcw size={13} /> Restore
                          </button>
                        )}
                        {canClose && vipOrderCanClose(o) && !o.is_test && (
                          <button className="btn btn-secondary btn-sm" disabled={busyId === o.id} onClick={() => setClosing(o)}>
                            <Ban size={13} /> Close as refunded
                          </button>
                        )}
                        {canClose && vipOrderClosedRefunded(o) && (
                          <button className="btn btn-secondary btn-sm" disabled={busyId === o.id} onClick={() => void reopen(o)}>
                            <RotateCcw size={13} /> Reopen
                          </button>
                        )}
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      </div>

      {confirming && (
        <Modal title={`Create invoices for ${confirming.order_id}?`} maxWidth={480} onClose={() => setConfirming(null)}
          footer={<>
            <button className="btn btn-secondary" onClick={() => setConfirming(null)}>Cancel</button>
            <button className="btn btn-primary" data-confirm disabled={confirmAlready.length > 0 && !paidTwice}
              onClick={() => void createInvoices()}>Create invoices</button>
          </>}>
          <div className="form-grid">
            {confirmAlready.length > 0 && (
              <div className="alert alert-danger" role="alert" data-already-vip-confirm>
                <span>⚠</span>
                <div>
                  <div data-already-vip-text>{alreadyVipConfirmText(confirming, confirmAlready)}</div>
                  <label style={{ display: 'flex', gap: 8, alignItems: 'flex-start', marginTop: 8, fontWeight: 600 }}>
                    <input type="checkbox" data-paid-twice checked={paidTwice} onChange={e => setPaidTwice(e.target.checked)} />
                    <span>The money arrived twice: create the invoices anyway</span>
                  </label>
                </div>
              </div>
            )}
            {!doublesRead && (
              <div className="events-sub" data-already-vip-unknown>
                Could not check whether they are already VIP: look them up on the Guests tab before creating invoices.
              </div>
            )}
            {confirming.provider === 'hitpay' ? (
              <div>HitPay took {money(confirming.amount_paid ?? confirming.amount_total)}{confirming.paid_at ? ` on ${fmtDateTime(confirming.paid_at)}` : ''}.
                Check the payment in HitPay first if the order says why it waits.</div>
            ) : amountDiffers(confirming) ? (
              <>
                <div data-amount-differs>
                  Expected {money(confirming.amount_total)} ({vipOrderHasEntry(confirming) ? vipOrderTicketCounts(confirming) : `${confirming.quantity} × ${money(confirming.unit_amount)}`}) · the buyer typed{' '}
                  {confirming.amount_paid == null ? 'no amount' : money(confirming.amount_paid)}, by {VIP_PROVIDER_LABELS[confirming.provider]}
                  {confirming.reference ? `, reference ${confirming.reference}` : ''}{confirming.paid_on ? `, on ${fmtDate(confirming.paid_on)}` : ''}.
                  Check the bank statement for what really arrived.
                </div>
                {canCloseRole ? (
                  <div className="form-group">
                    <label htmlFor="vip-arrived">Amount that arrived (S$)</label>
                    <input id="vip-arrived" type="number" inputMode="decimal" min={0} step="0.01" value={arrived} data-arrived
                      onChange={e => { setArrived(e.target.value); setConfirmErr(null); }} />
                  </div>
                ) : (
                  <div className="events-sub">Only an Owner or Manager can enter the amount that arrived.</div>
                )}
                <div className="events-sub">
                  {vipOrderHasEntry(confirming)
                    ? <>If what arrived is not {money(confirming.amount_total)}, nothing is invoiced: dismiss this order and
                      send the person&apos;s own link again for the people actually paid for.</>
                    : <>If what arrived is not {confirming.quantity} × {money(confirming.unit_amount)}, nothing is invoiced: dismiss this order and
                      send the VIP link again for the people actually paid for.</>}
                </div>
                {confirmErr && <div className="alert alert-danger" role="alert"><span>⚠</span><div>{confirmErr}</div></div>}
              </>
            ) : (
              <div>{money(confirming.amount_paid ?? confirming.amount_total)} arrived by {VIP_PROVIDER_LABELS[confirming.provider]}
                {confirming.reference ? `, reference ${confirming.reference}` : ''}{confirming.paid_on ? `, on ${fmtDate(confirming.paid_on)}` : ''}?
                Check the bank statement first.</div>
            )}
            <div className="events-sub" data-invoice-plan>
              {vipOrderHasEntry(confirming)
                ? <>One invoice per person ({confirming.quantity}), paid by {methodName(confirming) ?? 'the website\'s method'}:{' '}
                  {confirming.people.map(p => `${p.name} ${vipPersonTicketText(p)}`).join(', ')}
                  {vipOrderGetsVip(confirming) ? '. The VIP vouchers go on each VIP person\'s own account.' : '.'}</>
                : <>One invoice per person ({confirming.quantity}), each {money(confirming.unit_amount)} paid by {methodName(confirming) ?? 'the website\'s method'},
                  with the VIP vouchers on each person's own account.</>}
            </div>
          </div>
        </Modal>
      )}
      {dismissing && (
        <ReasonModal title={`Dismiss ${dismissing.order_id}`} label="Why is it set aside?" confirmLabel="Dismiss" minLength={3}
          placeholder="e.g. Sent twice, never paid" onClose={() => setDismissing(null)}
          onSubmitAsync={reason => setDismissed(dismissing, true, reason)} />
      )}
      {closingCheckout && (
        <ReasonModal title={`Close ${closingCheckout.order_id}'s unpaid checkout`}
          label={`Why is it closed?${vipCheckoutGroupText(closingCheckout.quantity)} If HitPay reports a payment for it later, it waits here to be refunded.`}
          confirmLabel="Close checkout" minLength={3} placeholder="e.g. Pressed back, not paying online"
          onClose={() => setClosingCheckout(null)} onSubmitAsync={reason => closeCheckout(closingCheckout, reason)} />
      )}
      {closing && (
        <ReasonModal title={`Close ${closing.order_id} as refunded`} label="How was it refunded?" confirmLabel="Close as refunded"
          minLength={3} placeholder="e.g. Refunded in HitPay on 25 Nov" onClose={() => setClosing(null)}
          onSubmitAsync={reason => setClosed(closing, true, reason)} />
      )}
    </div>
  );
};

export default VipOrdersSection;
