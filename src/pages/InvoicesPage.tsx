import { useSearchParams } from 'react-router-dom';
import React, { useEffect, useState, useCallback, useMemo, useRef } from 'react';
import { PRINT_CSS } from '../lib/printDoc';
import { sendViaWhatsAppLink, sendViaEmailAttachment, saveDocumentFile, whatsappNumber, emailAddress, DocFormat,
  openSendWindow, type EmailResult } from '../lib/sendDoc';
import { PdfDoc, creditBalanceShown, type TotalsRow } from '../lib/invoicePdf';
import { ExcelExportButton } from '../components/ExcelExport';
import { PaymentSummaryExport } from '../components/PaymentSummaryExport';
import { XeroExportButton } from '../components/XeroExport';
import { supabase } from '../lib/supabase';
import { fetchAllFrom } from '../lib/supabasePaging';
import type { FocReason, InvoiceRevision } from '../types';
import { useAuth } from '../context/AuthContext';
import DocumentLinksPanel from '../components/DocumentLinksPanel';
import {
  Invoice, InvoiceItem, InvoicePayment, Store, Product,
  PaymentMethod, StoreProductPrice, InvoiceStatus, INVOICE_STATUS_LABELS, Voucher, Promotion, PromotionChoiceGroup, PromotionChoiceOption, isOwnerOrManager, isOwner, Profile, SERVICE_STAFF_ROLES, ROLE_LABELS,
  VOUCHER_CATEGORY_LABELS, BIRTHDAY_RULE_LABELS } from '../types';
import { DISCOUNT_CHOICE_LABELS, discountChoicesFor, voucherCategory, isVoucherChoice, lineMoney, invoiceTotals,
  lineDiscountPayload, lineDiscountProblem, restoreLineDiscount, switchDiscount, withQuantity, printedLineDiscount, birthdayProblem, formatPercent,
  toCents, fromCents, type DiscountChoice, type LineMoney } from '../lib/invoices/lineDiscounts';
import { SearchSelect, CustomerSearchSelect } from '../components/SearchSelect';
import { canMakeInvoices } from '../lib/permissions/customers';
import { mayChangeInvoiceAffiliate, INVOICE_AFFILIATE_LOCKED_HINT } from '../lib/customers/emailReferrerRules.mjs';
import { QuickCustomerModal } from '../components/customers/QuickCustomerModal';
import { CreditPackageSplitPanel } from '../components/CreditPackageSplitPanel';
import { PremiumBundleSplitPanel } from '../components/PremiumBundleSplitPanel';
import { Modal } from '../components/ui';
import {
  Plus, RefreshCw, FileText, Trash2, X, CreditCard, Eye, CheckCircle2, Download, Printer, Sparkles, MessageCircle, Mail, AlertTriangle } from 'lucide-react';

import { InvoiceFinancePanel } from '../components/invoices/InvoiceFinancePanel';
import { InvoiceGuidedAction } from '../components/invoices/InvoiceGuidedAction';
import { CorrectionPreview } from '../components/invoices/CorrectionPreview';
import { InvoiceStockEvidenceReview } from '../components/invoices/InvoiceStockEvidenceReview';
import { InstalmentFields } from '../components/invoices/InstalmentFields';
import { ExchangeCorrectionNote, ExchangeLines, exchangeInvoiceDates, mayRaiseExchange } from '../components/invoices/ExchangeCorrection';
import { InstalmentPortionFields, INSTALMENT_METHOD, emptyPortion, portionProblem,
         type InstalmentPortion } from '../components/invoices/InstalmentPortionFields';
import { singaporeToday, invoiceDate, displayInvoiceDate, instalmentText, validateInstalment, type InstalmentDetails, INVOICE_SORT_FIELDS, isInvoiceSortField,
  type InvoiceSortField, type SortDirection, invoiceListOutstanding, usedValueCodes,
  hasAtMostTwoDecimals, TWO_DECIMALS_MESSAGE, businessDateProblem, liveOnDay, canGiveFoc, canGiveFocOn, FOC_OWNER_ONLY_KINDS, canDeleteInvoice, canAddCustomer } from '../lib/invoices/business';
import { APPROVAL_MESSAGES, loweredPaymentsTotal, paymentDropOf, refundWithinRole } from '../lib/permissions/approvals';
import { copyMoneyRows, officeNoteLines, focCopyNote, priceOverrideCopyNote, promotionCopyNotes, exchangeCopyLabels, copyDiscountRows, escapeHtml,
  PRINT_NOTE_MAX, printedNote, exchangeNote, noteHtml } from '../lib/invoices/customerCopy';
import { correctionFingerprint, REVIEW_AGAIN_MESSAGE } from '../lib/invoices/correctionReview';
import { withRentalDueBack, blankDueBackHint, correctionRentalNote, RENTAL_FOLLOWS_HINT, correctionSpecialNote, SPECIAL_FOLLOWS_HINT } from '../lib/special/rentalFollows';
import { InvoiceSearchSelect } from '../components/invoices/InvoiceSearchSelect';
import { TicketVipPlaces } from '../components/events/VipPlaces';
import { EntryTicketNote, PersonDays, UpgradeGuests, entryLineProblem, entryPerson, peopleForTicket } from '../components/events/EntryTicket';
import type { EntryTicketKind, TicketPerson } from '../components/events/EntryTicket';
import { PaymentQrPopup, PaymentQrLineAction } from '../components/invoices/PaymentQrPopup';
import { paymentQrFor } from '../lib/invoices/paymentQr.mjs';
import '../components/invoices/invoice-controls.css';

import { fetchInvoicePage, fetchAllMatchingInvoices, fetchPaymentMethodNames, withPaymentLabels, type InvoiceListResult } from '../lib/invoices/listPage';
import { createRefreshQueue, createStampedWriter, refreshCovers, pageAfterRefresh, announcedMatchesShown } from '../lib/invoices/listRefresh';
import { useInvoiceLiveUpdates, type LiveChange } from '../hooks/useInvoiceLiveUpdates';
import { okToDiscard } from '../hooks/useChangedSinceOpened';
import { calendarDate, displayDay, displayDateTime } from '../lib/calendarDates';
import { readCreditBalanceForInvoice, creditBalanceHtml, paymentsTotal, fitCreditBalance, type CreditBalanceLine } from '../lib/invoices/creditBalanceLine.mjs';
import { planCopyPages, paginatePrintCopies } from '../lib/invoices/printPages.mjs';
import { printWhenReady } from '../lib/printWindow';
import { shownPhone } from '../lib/customers/shownPhone.mjs';
import { walletMethodOptions, creditPackageFirstNote, walletBySource, paymentMethodLabel, type WalletAvailability } from '../lib/invoices/walletSources.mjs';
import { walletCredit, walletLineLabel, type WalletRefundLike } from '../lib/invoices/walletCreditLines.mjs';
import { creditReceiverNotes, type CreditReceivers } from '../lib/invoices/creditReceivers.mjs';
import { goodsFromRpc, needsHandoverAnswer, handoverProblem, handoverPayload, emptyPick, copyTermsText, copyCollectionLines, copyCollection,
  goodsOutBadge, goodsRefusal, canHandOver, copyReadsGoods, type GoodsStatus, type HandoverAnswer, type HandoverPick } from '../lib/invoices/handover.mjs';
import { HandoverQuestion, InvoiceGoodsPanel, HandoverModal, ReturnItemsModal } from '../components/invoices/InvoiceGoods';
import { CommissionBasisCorrection } from '../components/invoices/CommissionBasisCorrection';
import { isService } from '../lib/stock/stockPages';
import { suppliersOf, type ProductSupplierRow, type SupplierRow } from '../lib/special/consignment';

const money = (n: number) => `S$${n.toFixed(2)}`;

type PayPart = { amount: string; date: string; payment_method_id: string };
/** One recorded payment as the operator wants it to read: one part is a plain
 *  correction (or nothing), two or more are a split across methods. */
type PayEdit = { parts: PayPart[]; remove: boolean };
/** Receipts and replacements still standing. A reversed entry, and the
 *  payment it superseded, are history rather than something to correct again. */
const currentPaymentsOf = (pays: InvoicePayment[]) => pays.filter(p =>
  (p as any).entry_kind !== 'correction_reversal'
  && !pays.some(r => (r as any).corrects_payment_id === p.id && (r as any).entry_kind === 'correction_reversal'));
/** The calendar day the money was received, in the business's time zone. */
const sgDateOf = (p: InvoicePayment) => calendarDate((p as any).effective_at || p.created_at, 'Asia/Singapore');
/** 362: what a correction did to the therapy of the lines it changed, as one
 *  sentence, or null when it did nothing. */
const correctionTherapyNote = (t: { closed?: string[]; moved?: string[]; issued?: string[] } | null | undefined): string | null => {
  const parts = [
    t?.closed?.length ? `closed unused therapy ${t.closed.join(', ')}` : null,
    t?.moved?.length ? `moved ${t.moved.join(', ')} to the new line` : null,
    t?.issued?.length ? `issued ${t.issued.join(', ')}` : null,
  ].filter(Boolean);
  return parts.length ? `This correction ${parts.join('; ')}.` : null;
};
/** 416: what taking the FOC off a completed FOC invoice did to the vouchers
 *  it gave, in plain sentences, or null when it did nothing. kept_used holds
 *  the used ones, and any moved to another customer (said in the entry).
 *  Stock is not mentioned: most vouchers have none to return. */
const correctionVoucherNote = (v: { taken_back?: string[]; kept_used?: string[] } | null | undefined): string | null => {
  const back = v?.taken_back ?? [];
  const kept = v?.kept_used ?? [];
  if (!back.length && !kept.length) return null;
  return [
    back.length
      ? `Removing the FOC took back the unused vouchers ${back.join(', ')}. They are given again as the corrected lines give them when the invoice is paid.`
      : 'Removing the FOC took back no voucher.',
    kept.length ? `Used or moved vouchers stay where they are: ${kept.join(', ')}.` : null,
  ].filter(Boolean).join(' ');
};

const StatusBadge: React.FC<{ s: InvoiceStatus }> = ({ s }) => {
  const cls = s === 'completed_foc' ? 'badge-success' : s === 'paid' ? 'badge-success' : s === 'partially_paid' ? 'badge-primary'
    : s === 'unpaid' || s === 'draft' ? 'badge-accent'
    : s === 'cancelled' || s === 'refunded' ? 'badge-muted' : 'badge-danger';
  return <span className={`badge ${cls}`}>{INVOICE_STATUS_LABELS[s]}</span>;
};

interface LineDraft { invoice_item_id?: string; unit_price?: number; saved_topup?: number; kind: 'product' | 'voucher' | 'promotion' | 'therapy' | 'special_product' | 'rental' | 'credit_package' | 'premium_bundle' | 'event_ticket';
  // Chosen under Service in the Items dropdown, before a service is picked. It
  // stays a 'product' line: only the dropdown and the list it offers differ.
  as_service?: boolean;
  // The same for Consignment (the user, 10 Nov 2026): it stays a
  // 'special_product' line.
  as_consignment?: boolean;
  // The same for Class (the Owner, 27 Nov 2026, 548): a class is a voucher line.
  as_class?: boolean;
  // An event ticket (370): the option, the day(s) it covers, and a name for
  // every person — the quantity is the number of people named.
  event_ticket_option_id?: string; event_days?: string[]; attendees?: TicketPerson[];
  special_product_id?: string; rental_rate_type?: 'day' | 'week' | 'month' | 'year';
  rental_periods?: number; rental_start_date?: string; rental_return_date?: string; product_id: string; voucher_id: string; promotion_id: string; therapy_package_id?: string; therapy_service_id?: string; therapy_service_name?: string; therapy_benefit_intent?: '' | 'unlimited' | 'voucher';
  // Credit purchases bought directly on the invoice (Phase 31). The price and
  // every credit/reward snapshot come from the backend; these only carry the
  // chosen package/bundle and, for a bundle, the reward-voucher mix.
  credit_package_id?: string; premium_bundle_id?: string; bundle_voucher_selection?: Record<string, number>;
  quantity: number; line_voucher_id: string; selections: Record<string, Record<string, number>>; foc_quantity?: number; foc_reason_id?: string; foc_reason?: string;
  // One discount per line (384): FOC (the foc_* fields above), a voucher of
  // one category (line_voucher_id), a manual S$ amount or a percentage, each
  // of the last two with an internal reason. See src/lib/invoices/lineDiscounts.ts.
  discount?: DiscountChoice; discount_amount?: string; discount_percent?: string; discount_reason?: string;
  discount_untyped?: boolean;
  // What a saved line holds. While the form leaves the line unchanged the
  // server keeps these, so the preview shows them rather than recomputing.
  saved_money?: { line_total: number; line_discount: number; foc_amount: number }; }

// A ticket option the invoice can carry (event_ticket_options_for_sale), or
// the option a saved line already has (invoice_event_guests).
interface TicketOption {
  option_id: string; option_name: string; days_count: number; price: number; unit_price: number;
  early_bird: boolean; early_bird_until: string | null; event_id: string; event_name: string;
  days: { day: string; capacity: number | null; registered: number }[];
  /** 561: in an event with paid entry, which ticket it is. Null for every other event. */
  kind?: EntryTicketKind | null;
}
const shortDay = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('en-SG', { weekday: 'short', day: 'numeric', month: 'short' });

const InvoicesPage: React.FC = () => {
  const { profile, session } = useAuth();
  const [searchParams, setSearchParams] = useSearchParams();
  const [stores, setStores] = useState<Store[]>([]);
  const [products, setProducts] = useState<Product[]>([]);
  const [vouchers, setVouchers] = useState<Voucher[]>([]);
  // 548 (the Owner, 27 Nov 2026): the vouchers that are classes. They are offered under Class in the
  // Items dropdown and no longer under Voucher; the saved line is a voucher line either way. Empty
  // until 548 is in (the read then finds no table), when every voucher is offered under Voucher as before.
  const [classVoucherIds, setClassVoucherIds] = useState<string[]>([]);
  // Vouchers an open invoice already uses, read by id whatever their state
  // now: a voucher since retired or expired still names, and categorises,
  // the line it was given on. `vouchers` holds only the active ones.
  const [savedVouchers, setSavedVouchers] = useState<Record<string, Voucher>>({});
  const [promotions, setPromotions] = useState<Promotion[]>([]);
  const [choiceGroups, setChoiceGroups] = useState<PromotionChoiceGroup[]>([]);
  const [promoItems, setPromoItems] = useState<any[]>([]);
  // Whole customer records — name, phone, email, referrer, date of birth (the
  // birthday discount is checked against it) — for the few
  // customers a screen actually needs one for: the invoice being viewed, the
  // one chosen in the form, their referrer. Fetched by id, so this is correct
  // and cheap at any table size.
  const [customerById, setCustomerById] = useState<Record<string, any>>({});
  // Each list row arrives with its customer's name attached, from the same
  // query that produced the row, so labelling a page of invoices costs no
  // request at all. Kept apart from customerById, which holds whole records —
  // a name here must never be mistaken for a customer whose phone is missing.
  const [nameById, setNameById] = useState<Record<string, string>>({});
  // The phone under each listed customer's name (the user, 20 Nov 2026). The
  // list query carries no phone, so each page reads its own customers' phones
  // by id: one small request per page, never the customers table end to end.
  const [phoneById, setPhoneById] = useState<Record<string, string | null>>({});
  const rememberNames = useCallback((rows: { customer_id?: string | null; customer_name?: string | null }[]) => {
    setNameById(prev => {
      const next = { ...prev };
      let changed = false;
      for (const r of rows) {
        const id = r.customer_id, name = r.customer_name;
        if (id && name && next[id] !== name) { next[id] = name; changed = true; }
      }
      return changed ? next : prev;
    });
  }, []);
  // Ids already fetched or in flight. Without this an effect that re-runs while
  // a request is still out — which is what following a referral chain does —
  // asks for the same customer twice.
  const customerAskedRef = useRef<Set<string>>(new Set());
  const ensureCustomers = useCallback(async (ids: (string | null | undefined)[]) => {
    const wanted = Array.from(new Set(ids.filter(Boolean) as string[]))
      .filter(id => !customerAskedRef.current.has(id));
    if (wanted.length === 0) return;
    for (const id of wanted) customerAskedRef.current.add(id);
    const found: Record<string, any> = {};
    for (let i = 0; i < wanted.length; i += 200) {
      const slice = wanted.slice(i, i + 200);
      const { data, error } = await supabase.from('customers')
        .select('id, full_name, phone, email, referred_by, date_of_birth')
        .in('id', slice);
      // A failed request must not mark those ids as settled, or the names
      // would stay missing until the page is reloaded.
      if (error) { for (const id of slice) customerAskedRef.current.delete(id); continue; }
      for (const c of (data as any[]) ?? []) found[c.id] = c;
    }
    if (Object.keys(found).length > 0) setCustomerById(cur => ({ ...cur, ...found }));
  }, []);
  const [choiceOptions, setChoiceOptions] = useState<PromotionChoiceOption[]>([]);
  const [storeInv, setStoreInv] = useState<any[]>([]);
  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [assignedStoreId, setAssignedStoreId] = useState<string | null>(null);
  // A staff member may be assigned to several stores; they choose among those.
  const [myStores, setMyStores] = useState<{ store_id: string; store_name: string; is_default: boolean }[]>([]);
  const [therapyPackages, setTherapyPackages] = useState<any[]>([]);
  const [therapyServices, setTherapyServices] = useState<any[]>([]);
  const [therapyServiceStores, setTherapyServiceStores] = useState<any[]>([]);
  const [cServiceStaff, setCServiceStaff] = useState<string[]>([]);
  // 562: who is on Served by of the invoice being corrected, as saved.
  const [cSavedStaff, setCSavedStaff] = useState<{ id: string; name: string }[]>([]);
  const [methods, setMethods] = useState<PaymentMethod[]>([]);
  const [prices, setPrices] = useState<StoreProductPrice[]>([]);
  const [loading, setLoading] = useState(true);
  const [statusFilter, setStatusFilter] = useState<'all' | InvoiceStatus>('all');
  const [dateFilter, setDateFilter] = useState<'all' | 'confirmed' | 'pending'>('all');
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  // A background refresh keeps the rows on screen and reports failure beside
  // them; only the first load, which has nothing to keep, shows an empty state.
  const [refreshing, setRefreshing] = useState(false);
  const [refreshError, setRefreshError] = useState<{ message: string; afterSave?: string } | null>(null);
  // Free-text search includes the confirmed invoice business date.
  const [invSearch, setInvSearch] = useState('');

  // Create modal
  const [createOpen, setCreateOpen] = useState(false);
  // 416 (CREATE-15): one request id per New Invoice form, renewed when the
  // form opens again. A lost reply and a second press of Create get back the
  // invoice the first press made, not a second one.
  const [createRequestId, setCreateRequestId] = useState(() => crypto.randomUUID());
  const [cStore, setCStore] = useState('');
  const [cBusinessDate, setCBusinessDate] = useState(singaporeToday);
  const [cNotes, setCNotes] = useState('');
  // 456 (the Owner, 22 Oct 2026): the note printed on the invoice; cNotes stays internal.
  const [cPrintNote, setCPrintNote] = useState('');
  const [cInstalment, setCInstalment] = useState<InstalmentDetails>({ instalment_category: '', instalment_method_id: '', instalment_months: '' });
  const [expectedEditCount, setExpectedEditCount] = useState(0);
  const [editRequestId, setEditRequestId] = useState(() => crypto.randomUUID());
  const [cCustomer, setCCustomer] = useState('');
  const [issuedRecipientsConfirmed, setIssuedRecipientsConfirmed] = useState(false);
  // Two different corrections, named. A checkbox that said recipients would stay
  // put was what permitted the move, so there was no way to ask for either one
  // deliberately. Blank until chosen — the server refuses without it.
  const [benefitAction, setBenefitAction] = useState<'' | 'transfer' | 'keep'>('');
  // Which selector opened the customer form, so the new customer lands in the
  // row that asked for it and nothing else moves.
  const [quickCustomerFor, setQuickCustomerFor] = useState<null | { target: 'invoice' }>(null);
  const [issuedHeaderBefore, setIssuedHeaderBefore] = useState<{ customer: string; store: string } | null>(null);
  useEffect(() => { setIssuedRecipientsConfirmed(false); }, [cCustomer, cStore]);
  useEffect(() => { if (cCustomer) void ensureCustomers([cCustomer]); }, [cCustomer, ensureCustomers]);
  // The commission note names the referrer, so the chain is followed one
  // link up by id. ensureCustomers ignores ids it already holds, so this
  // settles after a single request.
  useEffect(() => {
    const referrerId = cCustomer ? customerById[cCustomer]?.referred_by : null;
    if (referrerId) void ensureCustomers([referrerId]);
  }, [cCustomer, customerById, ensureCustomers]);
  // Declared HERE, above lineUnit(), which reads it. A `const` is not hoisted:
  // declaring this further down put it in the temporal dead zone, so the first
  // render threw "Cannot access 'specialProducts' before initialization" and
  // the whole page went blank.
  const [specialProducts, setSpecialProducts] = useState<any[]>([]);
  // Who sends each consignment product: shown under it in the Items list.
  const [suppliers, setSuppliers] = useState<SupplierRow[]>([]);
  const [productSuppliers, setProductSuppliers] = useState<ProductSupplierRow[]>([]);
  const [cLines, setCLines] = useState<LineDraft[]>([{ kind: 'product', product_id: '', voucher_id: '', promotion_id: '', quantity: 1, line_voucher_id: '', selections: {} }]);
  const [originalDrafts, setOriginalDrafts] = useState<LineDraft[]>([]);
  // A saved line the form has not changed. Compared field by field with empty
  // values left out, so switching a line's discount away and back again (which
  // sets and clears fields) still counts as unchanged.
  const draftKey = (l?: LineDraft) => l ? JSON.stringify(Object.entries(l)
    .filter(([k, v]) => v !== undefined && v !== null && v !== '' && v !== false && !(k === 'foc_quantity' && v === 0))
    .sort(([a], [b]) => a.localeCompare(b))) : '';
  const unchangedDraft = (l: LineDraft) => !!l.invoice_item_id && draftKey(l) === draftKey(originalDrafts.find(o => o.invoice_item_id === l.invoice_item_id));
  // 377: a saved line's price belongs to the item it was sold as. Choosing
  // another catalogue item (or a rental's other rate or length) drops the
  // saved price, so the new item's catalogue price is shown and sent: the
  // server counts a saved price sent with another item as a price override,
  // which only an Owner or Manager may make (they can still type one).
  // Choosing the saved item again brings the saved price back. `resets` are
  // the other fields a selector clears when the item really changes (a
  // therapy line's quantity and benefit choice, a ticket's days): choosing the
  // item the line already has changes nothing, and choosing the saved item
  // again brings them back as saved too.
  const withCatalogueItem = (l: LineDraft, patch: Partial<LineDraft>, resets: Partial<LineDraft> = {}): LineDraft => {
    const item = (d: LineDraft) => JSON.stringify([d.product_id, d.voucher_id, d.promotion_id, d.credit_package_id,
      d.premium_bundle_id, d.special_product_id, d.kind === 'rental' ? [d.rental_rate_type ?? 'day', d.rental_periods ?? 1] : null,
      d.therapy_package_id ?? '', d.therapy_service_id ?? '', d.event_ticket_option_id ?? '']);
    const next = { ...l, ...patch };
    if (item(next) === item(l)) return next;
    const changed = { ...next, ...resets };
    if (!l.invoice_item_id) return changed;
    const saved = originalDrafts.find(o => o.invoice_item_id === l.invoice_item_id);
    if (saved && item(changed) === item(saved)) {
      const asSaved = Object.fromEntries(Object.keys(resets).map(k => [k, saved[k as keyof LineDraft]])) as Partial<LineDraft>;
      return { ...changed, ...asSaved, unit_price: saved.unit_price, saved_topup: saved.saved_topup };
    }
    return { ...changed, unit_price: undefined, saved_topup: undefined };
  };
  const unchangedBenefitDefinition = (l: LineDraft) => {
    const original = originalDrafts.find(o => o.invoice_item_id === l.invoice_item_id);
    return !!original && JSON.stringify({ ...l, unit_price: undefined }) === JSON.stringify({ ...original, unit_price: undefined });
  };
  const [cDiscountVoucher, setCDiscountVoucher] = useState('');
  const [cDiscount, setCDiscount] = useState(0);
  // Internal reason for a manual discount. Its own field: not the customer
  // notes and not the correction reason. Required on the server whenever a
  // positive discount is set or changed; the form asks first so the refusal
  // arrives with the field focused rather than as a message from the save.
  const [cDiscountReason, setCDiscountReason] = useState('');
  const [discountReasonErr, setDiscountReasonErr] = useState<string | null>(null);
  const [discountBeforeEdit, setDiscountBeforeEdit] = useState(0);
  const discountReasonRef = useRef<HTMLInputElement>(null);
  // Focus is moved by an effect, not a frame callback: it then happens on the
  // commit that shows the error, and cannot be lost to a throttled frame.
  const [reasonFocusTick, setReasonFocusTick] = useState(0);
  useEffect(() => { if (reasonFocusTick) discountReasonRef.current?.focus(); }, [reasonFocusTick]);
  const [cErr, setCErr] = useState<string | null>(null);
  const [cSaving, setCSaving] = useState(false);
  const [splitMode, setSplitMode] = useState(false);
  const [splitSummary, setSplitSummary] = useState<{ package_name: string; invoices: any[] } | null>(null);

  // Detail / payment modal
  const [detailFinancial, setDetailFinancial] = useState<any>(null);
  // 409: on a cancelled invoice still holding money, what its customer already
  // had from it (the guided cancellation's override codes): null until read.
  const [detailUsedValue, setDetailUsedValue] = useState<string[] | null>(null);
  // Newest first by creation time, which is what the list has always shown.
  // Server-side paging. The list asks the database for one page; it no longer
  // downloads the table and slices it here.
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(25);
  const [pageRows, setPageRows] = useState<Invoice[]>([]);
  const [pageTotal, setPageTotal] = useState(0);
  const [pageCount, setPageCount] = useState(0);
  const [pageSummary, setPageSummary] = useState<InvoiceListResult['summary']>({ matching: 0, total_amount: 0, outstanding: 0, paid: 0 });
  const [pageLoading, setPageLoading] = useState(false);
  const [pageError, setPageError] = useState<string | null>(null);
  const [debouncedSearch, setDebouncedSearch] = useState('');
  const [exportProgress, setExportProgress] = useState<{ got: number; all: number } | null>(null);
  // Only the newest request may write to the screen. Without this a slow early
  // keystroke can land after a fast later one and show the wrong results.
  const pageRequestRef = useRef(0);
  // The latest page, query, rows and dialog state, for handlers that run long
  // after the render that created them (a realtime event, a queued refresh).
  const pageRef = useRef(1);
  const rangeInvalidRef = useRef(false);
  const pageRowsRef = useRef<Invoice[]>([]);
  const createOpenRef = useRef(false);
  const editingIdRef = useRef<string | null>(null);
  const dialogsOpenRef = useRef(false);
  const financeActiveRef = useRef(false);
  // Whether the payment entry under the open invoice has been touched since it
  // was opened. An untouched entry can be reset by a background reload; a
  // touched one is never reset without being asked.
  const payTouchedRef = useRef(false);
  const programmaticPayRef = useRef(true);
  // Set on mount as well as cleared on unmount: React's development double
  // mount runs the cleanup once and mounts again with the same refs.
  const mountedRef = useRef(true);
  useEffect(() => { mountedRef.current = true; return () => { mountedRef.current = false; }; }, []);
  // When the page last started reading the list, and the last change it was
  // told about (its own save, another tab's, a realtime event): the same
  // change arriving again by another route needs no second refresh.
  const lastRefreshStartedRef = useRef(0);
  const recentChangeRef = useRef<{ at: number; ids: Set<string>; source: string }>({ at: 0, ids: new Set(), source: '' });
  const labelStamps = useRef(createStampedWriter());
  const announceRef = useRef<(ids: string[]) => void>(() => {});
  const noteLocalChangeRef = useRef<(ids: string[]) => void>(() => {});
  // The open invoice, or the one being edited, was changed elsewhere.
  const [detailStale, setDetailStale] = useState(false);
  const [detailUpdatedNote, setDetailUpdatedNote] = useState<string | null>(null);
  const [detailReloadError, setDetailReloadError] = useState<string | null>(null);
  const [editConflict, setEditConflict] = useState<{ reviewed: boolean; fresh: Invoice | null; loading: boolean } | null>(null);
  const editBaseRef = useRef<Invoice | null>(null);
  // Whether a list read was requested since a change was first seen: a request
  // made at T runs at or after T, so it covers every change seen before T.
  const lastRefreshRequestedRef = useRef(0);
  // Foreground loads (first open, filter/page change) own the "loading…"
  // indicator; a background refresh that lands first must not leave it on.
  const foregroundTicketRef = useRef(0);
  const [sortField, setSortField] = useState<InvoiceSortField>('created_at');
  const [sortDir, setSortDir] = useState<SortDirection>('desc');
  // The guided flow replaces the old two-step chooser: it derives the whole
  // effect set itself, so staff never pick ledger rows.
  const [guidedOpen, setGuidedOpen] = useState(false);
  const [financeRequest, setFinanceRequest] = useState<{ mode: 'refund_due' | 'payment'; paymentId?: string } | null>(null);
  const [detail, setDetail] = useState<Invoice | null>(null);
  const [detailItems, setDetailItems] = useState<InvoiceItem[]>([]);
  const [detailPromoItems, setDetailPromoItems] = useState<any[]>([]);      // fixed contents of promotions on this invoice
  const [detailSelections, setDetailSelections] = useState<any[]>([]);      // chosen items for this invoice
  // The event this invoice is a sale of, and the people on its ticket lines (370).
  const [detailEvent, setDetailEvent] = useState<any | null>(null);
  const [eventOptionsForTag, setEventOptionsForTag] = useState<{ id: string; name: string }[]>([]);
  const [eventTagBusy, setEventTagBusy] = useState(false);
  const [eventTagErr, setEventTagErr] = useState<string | null>(null);
  // Which event each listed invoice is a sale of.
  const [eventByInvoice, setEventByInvoice] = useState<Record<string, string>>({});
  // 399: goods handed over before full payment. The open invoice's goods
  // (collected, to collect, out, history); the answer a part payment needs
  // ("Nothing taken" or the items taken now); which goods window is open; and
  // the listed invoices with goods out.
  const [detailGoods, setDetailGoods] = useState<GoodsStatus | null>(null);
  const [detailGoodsErr, setDetailGoodsErr] = useState<string | null>(null);
  const [goodsUnavailable, setGoodsUnavailable] = useState(false);
  const [handoverAnswer, setHandoverAnswer] = useState<HandoverAnswer>(null);
  const [handoverPick, setHandoverPick] = useState<HandoverPick>(emptyPick());
  const [goodsModal, setGoodsModal] = useState<'handover' | 'return' | null>(null);
  const [goodsNote, setGoodsNote] = useState<string | null>(null);
  const [goodsOutByInvoice, setGoodsOutByInvoice] = useState<Record<string, number>>({});
  const [detailPayments, setDetailPayments] = useState<InvoicePayment[]>([]);
  // The open invoice's refunds, for what went back into the wallet (13 Nov
  // 2026, walletCreditLines.mjs); null until read, or when they could not be.
  const [detailRefunds, setDetailRefunds] = useState<WalletRefundLike[] | null>(null);
  // Payment methods per invoice for the whole list, so the table can show them
  // and the search can match on them. Keyed by invoice for a direct lookup.
  const [payMethodsByInvoice, setPayMethodsByInvoice] = useState<Record<string, string[]>>({});
  // AFTER-6: rows whose payment methods could not be read, so the list says
  // so instead of showing them as having no payment.
  const [payMethodsUnread, setPayMethodsUnread] = useState<Set<string>>(() => new Set());
  const [detailServiceStaff, setDetailServiceStaff] = useState<string[]>([]);
  // Every name on the open invoice, resolved by invoice_display_names():
  // unaffected by RLS on deleted records or by the page's active-only lists.
  const [detailNames, setDetailNames] = useState<any>(null);
  const [payLines, setPayLines] = useState<{ payment_method_id: string; amount: number; instalment?: InstalmentPortion }[]>([]);
  /** Per-line instalment problems, shown beside the line they belong to. */
  const [payLineErrors, setPayLineErrors] = useState<Record<number, string>>({});
  /** The payment line whose store QR is showing, and the method it was opened
   *  for (an instalment's is its real method). */
  const [payQr, setPayQr] = useState<{ invoiceId: string; line: number; methodId: string; instalment: boolean } | null>(null);
  /** Each payment line's row and Show QR buttons, so a closing QR hands focus
   *  back to its own line. */
  const payLineRows = useRef<(HTMLDivElement | null)[]>([]);
  const payQrButtons = useRef(new Map<string, HTMLButtonElement>());
  // The instalment arrangement is chosen where the money is taken now, not at
  // the top of the creation form. It is still invoice-level metadata.
  const [payInstalment, setPayInstalment] = useState<InstalmentDetails>({ instalment_category: '', instalment_method_id: '', instalment_months: '' });
  const [payOutcome, setPayOutcome] = useState<string | null>(null);
  // The day the money actually arrived. Defaults to today in Singapore; a past
  // date is allowed because payment often follows the invoice by days.
  const [payDate, setPayDate] = useState<string>(singaporeToday);
  // A created invoice whose detail view could not be opened. Held so the id is
  // never lost and the operator is never told to create it again.
  const [createdPending, setCreatedPending] = useState<{ id: string; message: string } | null>(null);
  // 362: therapy a saved correction closed, moved or issued. Said once, so the
  // operator can tell the customer; the units' own history keeps the detail.
  const [therapyNote, setTherapyNote] = useState<string | null>(null);
  // Set when a correction is refused because the invoice predates stock
  // snapshots. The review replaces the bare error with the actual evidence.
  const [stockReviewFor, setStockReviewFor] = useState<string | null>(null);
  const [payErr, setPayErr] = useState<string | null>(null);
  const [payBusy, setPayBusy] = useState(false);
  // The id the next payment goes out under. None while the invoice is being read: nothing can be recorded then.
  const [paymentRequestId, setPaymentRequestId] = useState<string | null>(null);
  // The payment that went out and that nothing has said yet was recorded: who sent it, and the payments on screen then.
  const paySentRef = useRef<{ invoiceId: string; requestId: string; by?: string; seen: string[] } | null>(null);
  const [focReasons, setFocReasons] = useState<FocReason[]>([]);
  const [focBusy, setFocBusy] = useState(false);
  // CREATE-19 (f): Confirm FOC asks first; Remove FOC takes an optional reason.
  const [confirmFocOpen, setConfirmFocOpen] = useState(false);
  const [removeFocLine, setRemoveFocLine] = useState<InvoiceItem | null>(null);
  const [removeFocReason, setRemoveFocReason] = useState('');
  // CREATE-14 (417, Q4 = A): the invoice being deleted, and the short reason
  // staff must give, kept in the history.
  const [deleteFor, setDeleteFor] = useState<Invoice | null>(null);
  const [deleteReason, setDeleteReason] = useState('');
  const [deleteErr, setDeleteErr] = useState<string | null>(null);
  const [deleteBusy, setDeleteBusy] = useState(false);
  // The list's rows do not carry is_topup or is_exchange, so they are read
  // when the dialog opens: 'checking', then 'ok' or 'blocked'.
  const [deleteCheck, setDeleteCheck] = useState<'checking' | 'ok' | 'blocked'>('checking');
  const deleteForRef = useRef<string | null>(null);
  // AFTER-14 (417): the refund or cancellation request on the open invoice:
  // one still waiting, else the last one (invoice_request_status).
  const [detailRequest, setDetailRequest] = useState<any | null>(null);
  // AFTER-M3: an email whose share sheet needs a fresh tap, and the mail
  // link to open again.
  const [emailRetry, setEmailRetry] = useState<{ invoiceId: string; shareAgain?: EmailResult['shareAgain']; mailto?: string;
    creditMissing?: 'unreadable' | 'no-room' | null } | null>(null);
  // Phase 13 — edit mode + exchange detail + revision history
  const [editingInvoiceId, setEditingInvoiceId] = useState<string | null>(null);
  // Correcting a SETTLED invoice is a different, audited operation: it unwinds
  // stock and commission, writes a revision, and needs a reason. Owners and
  // Managers correct any; staff a paid or part-paid one of their own store,
  // without its money parts (377, staffMayCorrect below).
  const [editingPaid, setEditingPaid] = useState(false);
  const [editReason, setEditReason] = useState('');
  // The user, 17 Nov 2026: on a correction the audited notice and the reason
  // are not at the top of the form. Save the correction (in the summary) opens
  // them in a window of their own, whose Save correction saves
  // (handleCreate({ reasonGiven: true })). Closing it keeps what was typed.
  const [reasonOpen, setReasonOpen] = useState(false);
  const [reasonErr, setReasonErr] = useState<string | null>(null);
  const reasonInputRef = useRef<HTMLInputElement | null>(null);
  // The window focuses itself first (a child's effect runs before this one),
  // then the reason field takes the focus, so typing goes straight in.
  useEffect(() => { if (reasonOpen) reasonInputRef.current?.focus(); }, [reasonOpen]);
  // Correcting the affiliate and the payment methods on a settled invoice.
  const [cAffiliate, setCAffiliate] = useState('');
  const [affTouched, setAffTouched] = useState(false);
  // A correction states its effects before it is applied. The case this exists
  // for is the quiet one: a field the operator believes they changed which is
  // not in the payload, which the preview reports as "unchanged".
  const [correctionPreview, setCorrectionPreview] = useState<any | null>(null);
  const [previewing, setPreviewing] = useState(false);
  // CREATE-5: what the open summary was of (correctionFingerprint), and why a
  // summary was asked for again. The form is locked while it is open.
  const correctionReviewedRef = useRef<string | null>(null);
  const [correctionNotice, setCorrectionNotice] = useState<string | null>(null);
  // Per recorded payment on a correction: what the operator wants it to say.
  // Amount or date changes run through the per-payment rule (reversal +
  // replacement); a method-only change stays in place; "remove" reverses a
  // receipt recorded by mistake. Wallet-credit payments never get an entry.
  const [payEdits, setPayEdits] = useState<Record<string, PayEdit>>({});
  const [statusBeforeEdit, setStatusBeforeEdit] = useState('');
  // Who the invoice is attributed to. Owner only — it changes what a printed
  // document says about who served the customer.
  const [cCreatedBy, setCCreatedBy] = useState('');
  // Snapshots taken when the correction opens: `detail` is cleared at that
  // point, so without these there is nothing to diff against on save.
  const [createdByBeforeEdit, setCreatedByBeforeEdit] = useState('');
  const [paymentsBeforeEdit, setPaymentsBeforeEdit] = useState<InvoicePayment[]>([]);
  const [detailExchange, setDetailExchange] = useState<any>(null);
  const [detailRevisions, setDetailRevisions] = useState<InvoiceRevision[]>([]);
  // Which invoice the loaded rows above belong to. Print, PDF, Image, WhatsApp
  // and Email stay off until it is the open invoice, so a copy is never made
  // from the items or payments of the invoice opened before.
  const [detailLoadedFor, setDetailLoadedFor] = useState<string | null>(null);
  const detailDataForRef = useRef<string | null>(null);
  // The read of an invoice's row that comes before a reload of it reaches
  // openDetail (a change from another tab, Record Payment on this one). The
  // screen is out of date from the moment that read is sent, so the copies and
  // Correct / Edit Invoice wait for it as they do for the load itself. Each
  // read holds and lets go on its own, so a read that fails leaves the invoice
  // as it was, and one reload finishing never frees another still out.
  const [detailReadsOut, setDetailReadsOut] = useState<{ invoiceId: string }[]>([]);
  const holdCopiesDuring = async <T,>(invoiceId: string, read: PromiseLike<T>): Promise<T> => {
    const hold = { invoiceId };
    setDetailReadsOut(holds => [...holds, hold]);
    try { return await read; }
    finally { setDetailReadsOut(holds => holds.filter(h => h !== hold)); }
  };
  // Said on screen when a copy went out without the credit balance because it
  // could not be read. The copy itself is never held up for it.
  const [creditNote, setCreditNote] = useState<string | null>(null);
  // Every wallet payment method, switched off or deleted included: a payment
  // taken from the wallet still counts as one after its method is retired.
  const [walletMethodIds, setWalletMethodIds] = useState<string[]>([]);
  useEffect(() => {
    let live = true;
    supabase.from('payment_methods').select('id').eq('is_wallet_credit', true)
      .then(({ data }) => { if (live && data) setWalletMethodIds((data as { id: string }[]).map(r => r.id)); });
    return () => { live = false; };
  }, []);
  const [affiliateOptions, setAffiliateOptions] = useState<{ affiliate_id: string; full_name: string; phone: string }[]>([]);
  const [affiliateBusy, setAffiliateBusy] = useState(false);
  const [affiliateErr, setAffiliateErr] = useState<string | null>(null);
  const [effAffiliate, setEffAffiliate] = useState<any>(null);
  // Credit Packages and Premium Bundles are now bought inside New Invoice as
  // ordinary line kinds (Phase 31). These hold what is available at the chosen
  // New Invoice store; the reward-voucher options for a selected bundle are
  // loaded lazily and cached by bundle id.
  const [creditPkgs, setCreditPkgs] = useState<any[]>([]);
  // Event tickets on sale at the chosen store on the invoice's business date
  // (their price is the early-bird or full price for that date), and the
  // options of saved ticket lines that are no longer on sale.
  const [ticketOptions, setTicketOptions] = useState<TicketOption[]>([]);
  const [keptTicketOptions, setKeptTicketOptions] = useState<TicketOption[]>([]);
  const [creditBundles, setCreditBundles] = useState<any[]>([]);
  const [bundleVoucherOpts, setBundleVoucherOpts] = useState<Record<string, any[]>>({});
  const [payWallet, setPayWallet] = useState<any>(null);
  // 443 (the Owner, 21 Oct 2026): what each wallet method can pay of the open
  // invoice (invoice_wallet_availability; null until read, or before 443),
  // and where each of its wallet payments' credit came from
  // (invoice_payment_credit_sources: payment id -> sources), for the row's
  // label, e.g. 'Wallet — Paid Credit (Premium Bundle)'.
  const [payAvail, setPayAvail] = useState<WalletAvailability | null>(null);
  const [paySources, setPaySources] = useState<Record<string, string[]>>({});
  // 476 (the Owner, 27 Oct 2026, answer E): the Credit Package and Premium
  // Bundle lines whose credit a payment gives to someone other than the
  // invoice's customer (invoice_credit_receivers; null until read, or
  // before 476), for Record Payment to say so.
  const [payReceivers, setPayReceivers] = useState<CreditReceivers | null>(null);
  const [warehouses, setWarehouses] = useState<any[]>([]);
  const [fulfilBusy, setFulfilBusy] = useState(false);
  const [fulfilErr, setFulfilErr] = useState<string | null>(null);
  const setFulfilment = async (warehouseId: string | null) => {
    if (!detail) return;
    setFulfilBusy(true); setFulfilErr(null);
    const { error } = await supabase.rpc('set_invoice_fulfilment_warehouse',
      { p_invoice_id: detail.id, p_warehouse_id: warehouseId });
    setFulfilBusy(false);
    if (error) { setFulfilErr(error.message); return; }
    noteLocalChangeRef.current([detail.id]);
    const { data: inv } = await supabase.from('invoices').select('*').eq('id', detail.id).single();
    if (inv) await openDetail(inv as Invoice);
    void refreshList({ afterSave: 'The fulfilment warehouse was saved', changed: [detail.id] });
  };
  const [focLine, setFocLine] = useState<InvoiceItem | null>(null);
  const [focQty, setFocQty] = useState(1);
  const [focReasonId, setFocReasonId] = useState('');
  const [focNote, setFocNote] = useState('');
  const [focErr, setFocErr] = useState<string | null>(null);
  const [voucherStorePrices, setVoucherStorePrices] = useState<any[]>([]);
  const [promoStorePrices, setPromoStorePrices] = useState<any[]>([]);

  /**
   * The reference data the forms and labels need: stores, products, prices,
   * payment methods, promotions, staff, the therapy catalogue. Loaded once,
   * when the page opens.
   *
   * It does NOT load invoices. The list is one page of a server-side query,
   * refreshed by refreshList() below. This used to be called loadAll() and was
   * what every save called afterwards — which reloaded the catalogue and left
   * the list exactly as it was (INVOICE_LIST_REFRESH.md). A save must call
   * refreshList(), never this.
   */
  const loadReferenceData = useCallback(async () => {
    setLoading(true);
    const [st, pr, pm, pp, vc, pm2, cg, pit, co, si, prof, myStore, myStoreList, specialRes, utpk, utsp, vsp, psp, focr, services, serviceStores, sup, psu, cls] = await Promise.all([
      supabase.from('stores').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      supabase.from('products').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      // The customers table is deliberately absent. It was read whole here —
      // one request per thousand rows, every time the page opened — to label
      // list rows the database already labels, and to feed a selector that
      // searches the server itself.
      supabase.from('payment_methods').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      fetchAllFrom<any>('store_product_prices', '*', q => q.is('deleted_at', null)),
      supabase.from('vouchers').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      supabase.from('promotions').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      supabase.from('promotion_choice_groups').select('*'),
      supabase.from('promotion_items').select('*'),
      supabase.from('promotion_choice_options').select('*'),
      supabase.from('store_inventory').select('store_id,product_id,current_qty'),
      supabase.from('profiles').select('id,full_name,role,work_phone,is_active').is('deleted_at', null).eq('is_active', true),
      supabase.rpc('my_assigned_store_id'),
      supabase.rpc('my_assigned_stores'),
      supabase.from('special_products').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      // therapy_package_rules was read here on every open and never used (CREATE-18).
      supabase.from('unlimited_therapy_packages').select('*').is('deleted_at', null).eq('is_active', true).order('duration_months'),
      supabase.from('unlimited_therapy_store_prices').select('*').is('deleted_at', null),
      supabase.from('voucher_store_prices').select('*').is('deleted_at', null),
      supabase.from('promotion_store_prices').select('*').is('deleted_at', null),
      supabase.rpc('active_foc_reasons'),
      supabase.from('therapy_services').select('*').eq('is_active', true).order('name'),
      supabase.from('therapy_service_stores').select('*'),
      supabase.from('suppliers').select('id,name,phone,is_active,deleted_at').order('name'),
      supabase.from('product_suppliers').select('product_id,supplier_id'),
      supabase.from('class_vouchers').select('voucher_id'),
    ]);
    if (!mountedRef.current) return;
    setStores((st.data as Store[]) ?? []);
    setProducts((pr.data as Product[]) ?? []);
    setMethods((pm.data as PaymentMethod[]) ?? []);
    setPrices(pp as StoreProductPrice[]);
    setVouchers((vc.data as Voucher[]) ?? []);
    setClassVoucherIds(((cls?.data as { voucher_id: string }[] | null) ?? []).map(r => r.voucher_id));
    setPromotions((pm2.data as Promotion[]) ?? []);
    setChoiceGroups((cg.data as PromotionChoiceGroup[]) ?? []);
    setPromoItems((pit.data as any[]) ?? []);
    setChoiceOptions((co.data as PromotionChoiceOption[]) ?? []);
    setStoreInv((si.data as any[]) ?? []);
    const allProfiles = (prof.data as Profile[]) ?? [];
    setProfiles(allProfiles);
    setAssignedStoreId((myStore.data as string | null) ?? null);
    setMyStores((myStoreList.data as any[]) ?? []);
    setSpecialProducts((specialRes.data as any[]) ?? []);
    setSuppliers((sup.data as SupplierRow[]) ?? []);
    setProductSuppliers((psu.data as ProductSupplierRow[]) ?? []);
    setTherapyPackages((utpk?.data as any[]) ?? []);
    setTherapyServices((services.data as any[]) ?? []);
    setTherapyServiceStores((serviceStores.data as any[]) ?? []);
    setTherapyPrices((utsp?.data as any[]) ?? []);
    setVoucherStorePrices((vsp.data as any[]) ?? []);
    setPromoStorePrices((psp.data as any[]) ?? []);
    setFocReasons((focr?.data as FocReason[]) ?? []);
    setLoading(false);
  }, []);
  useEffect(() => { void loadReferenceData(); }, [loadReferenceData]);

  const storeName = (id: string) => stores.find(s => s.id === id)?.name ?? '—';
  const customerOf = (id: string | null | undefined) =>
    (id ? customerById[id] : null) ?? null;
  // A whole record if one has been fetched, otherwise the name the list row
  // carried. Either way the row is never left showing a dash for a customer
  // the database just named.
  const custName = (id: string) => customerOf(id)?.full_name ?? nameById[id] ?? '—';
  // The phone shown with the name: the page's own read first (the freshest),
  // else a whole record already fetched; never a "LEGACY-…" placeholder.
  const phoneOf = (id: string | null | undefined): string | null =>
    id ? shownPhone(phoneById[id] ?? customerOf(id)?.phone) : null;
  const isStaff = profile?.role === 'staff';
  // Staff choose among their assigned stores; with only one, it behaves as
  // before. Owners and Managers use the full store list.
  // With more than one assigned store nothing is preselected: the staff member
  // must choose deliberately, because the store decides the prices, the stock
  // the sale comes out of, and where the invoice is reported.
  const staffMustChooseStore = isStaff && myStores.length > 1;
  const storeOptions = isStaff
    ? myStores.map(m => ({ id: m.store_id, name: m.store_name }))
    : stores.map(s2 => ({ id: s2.id, name: s2.name }));
  const activeStore = isStaff
    ? (staffMustChooseStore ? cStore : (cStore || assignedStoreId || myStores[0]?.store_id || ''))
    : cStore;

  // Credit Packages and Premium Bundles available at the chosen New Invoice
  // store. Reloaded whenever the store changes; the backend RPCs are the single
  // source of truth for availability and price. Changing the store also resets
  // the item lines (see the Store selector), so a package from the previous
  // store can never be silently retained.
  useEffect(() => {
    if (!createOpen || !activeStore) { setCreditPkgs([]); setCreditBundles([]); return; }
    let cancelled = false;
    setCreditPkgs([]); setCreditBundles([]);
    (async () => {
      const [{ data: cp }, { data: pb }] = await Promise.all([
        supabase.rpc('credit_packages_for_store', { p_store_id: activeStore, p_day: null }),
        supabase.rpc('premium_bundles_for_store', { p_store_id: activeStore, p_day: null }),
      ]);
      if (cancelled) return;
      setCreditPkgs((cp as any[]) ?? []);
      setCreditBundles((pb as any[]) ?? []);
    })();
    return () => { cancelled = true; };
  }, [createOpen, activeStore]);

  // Event tickets on sale at the chosen store, priced for the business date:
  // on or before an event's early-bird day the early-bird price, after it the
  // full price. The server prices the line the same way when it saves.
  useEffect(() => {
    if (!createOpen || !activeStore || !cBusinessDate) { setTicketOptions([]); return; }
    let cancelled = false;
    (async () => {
      const { data } = await supabase.rpc('event_ticket_options_for_sale',
        { p_store_id: activeStore, p_business_date: cBusinessDate });
      if (cancelled) return;
      setTicketOptions(((data as any[]) ?? []).map(o => ({ ...o, price: Number(o.price), unit_price: Number(o.unit_price) })));
    })();
    return () => { cancelled = true; };
  }, [createOpen, activeStore, cBusinessDate]);
  const ticketOption = (id?: string) => ticketOptions.find(o => o.option_id === id) ?? keptTicketOptions.find(o => o.option_id === id);
  // The first person on a new ticket is the invoice's customer, as a start.
  const firstTicketPerson = (): TicketPerson => {
    const c = cCustomer ? customerById[cCustomer] : null;
    return c ? { name: c.full_name ?? '', phone: c.phone ?? '', customer_id: c.id, linked_as: c.full_name ?? '' } : { name: '' };
  };
  // 561: a Standard ticket or a VIP upgrade has one price, and no discount. FOC lets the people on a Standard ticket in
  // free, all of its line together (the Owner, 22 Dec 2026); an upgrade is never free.
  const ticketKind = (l: LineDraft) => (l.kind === 'event_ticket' ? ticketOption(l.event_ticket_option_id)?.kind : null);
  const onePrice = (l: LineDraft) => ticketKind(l) === 'standard' || ticketKind(l) === 'upgrade';
  const wholeFoc = (l: LineDraft): LineDraft => ticketKind(l) === 'standard' && (l.discount === 'foc' || (l.foc_quantity ?? 0) > 0)
    ? { ...l, foc_quantity: Math.max(1, l.quantity) } : l;

  // Reward-voucher choices for any Premium Bundle line currently selected.
  // Loaded once per bundle and cached; mirrors the old Buy Credit chooser:
  // only vouchers eligible for that bundle AND stocked at this store appear.
  useEffect(() => {
    if (!createOpen || !activeStore) return;
    const need = cLines
      .filter(l => l.kind === 'premium_bundle' && l.premium_bundle_id && !(l.premium_bundle_id in bundleVoucherOpts))
      .map(l => l.premium_bundle_id as string);
    const uniq = Array.from(new Set(need));
    if (uniq.length === 0) return;
    let cancelled = false;
    (async () => {
      const { data: vs } = await supabase.rpc('legacy_reward_voucher_options', { p_store_id: activeStore });
      const opts = (vs as any[]) ?? [];
      const updates: Record<string, any[]> = {};
      for (const bid of uniq) {
        const { data } = await supabase.from('premium_bundle_vouchers').select('voucher_id').eq('bundle_id', bid);
        const ids = ((data as any[]) ?? []).map(x => x.voucher_id);
        updates[bid] = opts.filter(v => ids.includes(v.voucher_id));
      }
      if (!cancelled) setBundleVoucherOpts(prev => ({ ...prev, ...updates }));
    })();
    return () => { cancelled = true; };
  }, [createOpen, activeStore, cLines, bundleVoucherOpts]);

  // A Premium Bundle grants reward vouchers only when it is flagged to and has a
  // non-zero quantity — the same rule validate_bundle_voucher_selection() uses.
  const bundleGrants = (bundleId?: string): number => {
    const b: any = creditBundles.find(x => x.id === bundleId);
    return (b && b.grants_reward) ? (b.free_voucher_qty ?? 0) : 0;
  };
  // Phase 19: one selling price. The former Member Price is the single price.
  const effMember = true;
  // Strict mode-aware pricing (Phase 4): NO fallback to legacy selling_price.
  const priceRowFor = (storeId: string, productId: string) =>
    prices.find(p => p.store_id === storeId && p.product_id === productId);
  const priceFor = (storeId: string, productId: string, _member: boolean = effMember) => {
    const r = priceRowFor(storeId, productId);
    if (!r) return null;
    return r.selling_price ?? r.member_price ?? null;
  };

  // Products available at the chosen store (those with a price).
  const stockQty = (storeId: string, productId: string): number =>
    storeInv.find(s => s.store_id === storeId && s.product_id === productId)?.current_qty ?? 0;

  // D: a product is offered if it has a usable price in SOME mode (auto or via
  // override) and has stock. We classify rather than hide, so an override
  // candidate (e.g. member-only product for a non-member) stays selectable
  // with a clear label. Only truly unpriced/inactive items are dropped.
  const productAvail = (pid: string): { ok: boolean; label: string; needsOverride: boolean } => {
    const r = prices.find(x => x.store_id === activeStore && x.product_id === pid);
    if (!r) return { ok: false, label: 'no price', needsOverride: false };
    const val = r.selling_price ?? r.member_price;
    if (val != null) return { ok: true, label: `${money(val)}`, needsOverride: false };
    return { ok: false, label: 'missing price', needsOverride: false };
  };
  const storeProducts = useMemo(() =>
    activeStore ? products.filter(p => !isService(p) && productAvail(p.id).ok && stockQty(activeStore, p.id) > 0) : [],
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [activeStore, products, prices, storeInv]);
  // 495 (the user, 6 Nov 2026): a service has its own category in the Items
  // dropdown. It holds no stock, so a price at the store is all it needs.
  const storeServices = useMemo(() =>
    activeStore ? products.filter(p => isService(p) && productAvail(p.id).ok) : [],
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [activeStore, products, prices]);
  const isServiceLine = (l: LineDraft) => l.kind === 'product' && (!!l.as_service || isService(products.find(p => p.id === l.product_id)));
  // The user, 10 Nov 2026: a consignment product has its own category in the
  // Items dropdown, "Consignment" (the box is too narrow on a phone for
  // "Consignment Product"), after Special Product, which lists the others.
  // Rental lists both, as a rental always comes from our own stock.
  const isConsignmentLine = (l: LineDraft) => l.kind === 'special_product'
    && (!!l.as_consignment || !!specialProducts.find((sp: any) => sp.id === l.special_product_id)?.is_consignment);
  // 548: a class is a voucher line the form lists under Class (the box's other categories as before).
  const isClassLine = (l: LineDraft) => l.kind === 'voucher'
    && (!!l.as_class || (!!l.voucher_id && classVoucherIds.includes(l.voucher_id)));
  const suppliersText = (sp: any) => {
    const names = suppliersOf(sp.product_id, productSuppliers, suppliers).map(s => s.name);
    return names.length ? `Supplier: ${names.join(', ')}` : 'No supplier linked yet';
  };

  const [therapyPrices, setTherapyPrices] = useState<any[]>([]);
  const therapyPrice = (pkgId: string, _member: boolean = effMember): number | null => {
    const r = therapyPrices.find(x => x.package_id === pkgId && x.store_id === activeStore && x.available_at_store !== false);
    if (!r) return null;
    return r.selling_price ?? r.member_price ?? null;
  };
  const voucherPrice = (id: string, _member: boolean = effMember) => {
    const r = voucherStorePrices.find(x => x.voucher_id === id && x.store_id === activeStore && x.available_at_store !== false);
    if (!r) return null;
    return r.selling_price ?? r.member_price ?? null;
  };

  const promoPrice = (id: string, _member: boolean = effMember) => {
    const r = promoStorePrices.find(x => x.promotion_id === id && x.store_id === activeStore && x.available_at_store !== false);
    if (!r) return null;
    return r.selling_price ?? r.member_price ?? null;
  };

  const sessionPrice = (id: string) => {
    const service = therapyServices.find(s => s.id === id);
    const store = therapyServiceStores.find(s => s.service_id === id && s.store_id === activeStore);
    return service && store?.is_available ? Number(store.price_override ?? service.standard_price) : null;
  };
  const lineMember = (_l: LineDraft): boolean => effMember;
  const lineUnit = (l: LineDraft): number | null =>
    l.unit_price !== undefined ? l.unit_price : l.kind === 'special_product' ? (() => {
      const sp = specialProducts.find((x: any) => x.id === l.special_product_id);
      return sp ? Number(sp.sale_price) : null;
    })()
    : l.kind === 'rental' ? (() => {
      const sp = specialProducts.find((x: any) => x.id === l.special_product_id);
      if (!sp) return null;
      const rate = Number(sp[`rate_${l.rental_rate_type ?? 'day'}`] ?? 0);
      return rate > 0 ? rate * Math.max(1, l.rental_periods ?? 1) : null;
    })()
    : l.kind === 'therapy' ? (l.therapy_service_id ? sessionPrice(l.therapy_service_id) : l.therapy_package_id ? therapyPrice(l.therapy_package_id, lineMember(l)) : null)
    : l.kind === 'credit_package' ? (() => {
      const p: any = creditPkgs.find(x => x.id === l.credit_package_id);
      return p ? Number(p.customer_price) : null;
    })()
    : l.kind === 'premium_bundle' ? (() => {
      const b: any = creditBundles.find(x => x.id === l.premium_bundle_id);
      return b ? Number(b.customer_payment_amount) : null;
    })()
    : l.kind === 'voucher' ? (l.voucher_id ? voucherPrice(l.voucher_id, lineMember(l)) : null)
    : l.kind === 'promotion' ? (l.promotion_id ? promoPrice(l.promotion_id, lineMember(l)) : null)
    : l.kind === 'event_ticket' ? (ticketOptions.find(o => o.option_id === l.event_ticket_option_id)?.unit_price ?? null)
    : (activeStore && l.product_id ? priceFor(activeStore, l.product_id, lineMember(l)) : null);

  // Discount vouchers selectable for redemption (fixed/percentage kinds).
  // Discount slots only show vouchers valid TODAY (not-yet-valid and expired are hidden).
  // They can still be SOLD as line items (the buyer redeems later, once valid).
  // Today in Singapore, whatever the device's clock says (CREATE-17).
  const isDateValid = (v: Voucher) => liveOnDay({ valid_from: v.valid_from, valid_until: v.valid_until }, singaporeToday());
  const discountVouchers = useMemo(() => vouchers.filter(v => v.voucher_kind !== 'normal' && isDateValid(v)), [vouchers]);
  // A voucher by id: an active one, or one an open invoice already uses.
  const voucherById = (id?: string | null): Voucher | undefined =>
    id ? (vouchers.find(v => v.id === id) ?? savedVouchers[id]) : undefined;
  // The categories a line can offer: those with a voucher on offer today.
  const offeredCategories = useMemo(() =>
    new Set(discountVouchers.map(v => voucherCategory(v)).filter(Boolean) as ('voucher' | 'birthday' | 'staff')[]),
    [discountVouchers]);

  const groupsFor = (promoId: string) => choiceGroups.filter(g => g.promotion_id === promoId);
  // SALES-EXTRAS-9: the promotions on sale on the invoice's own day, in
  // Singapore, as the server checks them (416 rule 2; the Owner, 9 Oct 2026:
  // a back-dated invoice may use a promotion that ran on its date). An
  // undated invoice being edited goes by the day it was made. A line keeps
  // the promotion it already has in its list.
  const promotionDay = cBusinessDate
    || (editingInvoiceId && editBaseRef.current ? invoiceDate(editBaseRef.current) : '') || singaporeToday();
  const promotionOptions = (l: LineDraft) => promotions.filter(p => liveOnDay(p, promotionDay) || p.id === l.promotion_id);
  // The promotion's fixed contents. These are always part of the bundle and are
  // not chosen by the cashier, so they were never rendered — which made the
  // invoice look as though half the bundle was missing.
  const includedFor = (promoId: string) => promoItems
    .filter(i => i.promotion_id === promoId)
    .map(i => {
      const label =
        i.item_type === 'product' ? (products.find(p => p.id === i.product_id)?.name ?? 'Product')
        : i.item_type === 'voucher' ? (vouchers.find(v => v.id === i.voucher_id)?.name ?? 'Voucher')
        : i.item_type === 'promotion' ? (promotions.find(p => p.id === i.child_promotion_id)?.name ?? 'Promotion')
        : i.item_type === 'therapy' ? (therapyPackages.find((t: any) => t.id === i.therapy_package_id)?.name ?? 'Therapy')
        : i.item_type === 'credit_package' ? 'Credit package'
        : (i.treatment_name ?? 'Item');
      return { id: i.id, label, qty: i.quantity, kind: i.item_type };
    });
  const optionsFor = (groupId: string) => choiceOptions.filter(o => o.group_id === groupId);
  const selSum = (l: LineDraft, gId: string) => Object.values(l.selections[gId] ?? {}).reduce((s, n) => s + (n || 0), 0);

  // Baseline of a product group, following the group's OWN base_mode.
  //
  // This previously always took the cheapest option, ignoring base_mode — so a
  // group set to "highest" showed one top-up on screen and the database
  // computed another when the invoice was saved. promotion_selections_topup()
  // has always honoured base_mode; only this preview did not.
  //
  // G: baseline follows the applied pricing mode — a top-up computed under the
  // previous mode is never reused (the memo recomputes on mode change).
  // C: baseline resolves in the promotion LINE's applied mode, not the
  // invoice-wide automatic mode.
  const groupBaseline = (gId: string, member: boolean = effMember): number | null => {
    if (!activeStore) return null;
    const opts = optionsFor(gId)
      .map(o => (o.product_id ? priceFor(activeStore, o.product_id, member) : null))
      .filter((p): p is number => p != null);
    if (!opts.length) return null;
    const highest = (choiceGroups.find(g => g.id === gId) as any)?.base_mode === 'highest';
    return highest ? Math.max(...opts) : Math.min(...opts);
  };

  // 3rd-party product lines cannot be discounted by VOUCHERS (line or
  // invoice). Since migration 99 a manual discount does apply to them, and
  // since 384 so do a line's manual and percentage discounts.
  const isThirdParty = (productId: string) => products.find(p => p.id === productId)?.product_type === 'third_party';

  // A promotion line's top-up (mirrors promotion_selections_topup).
  const lineTopup = (l: LineDraft): number => {
    if (!activeStore || l.kind !== 'promotion' || !l.promotion_id) return 0;
    if (unchangedDraft(l)) return l.saved_topup || 0;
    let sum = 0;
    const lm = effMember;
    for (const g of groupsFor(l.promotion_id)) {
      if (g.item_kind !== 'product') continue;
      const baseline = groupBaseline(g.id, lm);
      if (baseline == null) continue;
      // Listed options never pay a top-up — only picks outside the options do.
      const listed = new Set(optionsFor(g.id).map(o => o.product_id).filter(Boolean));
      for (const [pid, q] of Object.entries(l.selections[g.id] ?? {})) {
        if (!q || listed.has(pid)) continue;
        const pr = priceFor(activeStore, pid, lm);
        if (pr != null && pr > baseline) sum += (pr - baseline) * q;
      }
    }
    return sum;
  };

  /* Each line's money as the server will work it out (lineMoney): gross =
   * unit × quantity (+ a promotion's top-up), FOC off that, then the line's
   * one discount on what is charged. A saved line the form has not changed is
   * kept by the server exactly as stored, so its stored figures are shown.
   * The line's own value, its FOC, its discount and the invoice totals all
   * come from here, so the form never shows one figure and saves another. */
  const linePreview: LineMoney[] = useMemo(() => cLines.map(l => lineMoney({
    unit: lineUnit(l), quantity: l.quantity, topup: lineTopup(l),
    choice: l.discount ?? '', foc_quantity: l.foc_quantity,
    voucher: voucherById(l.line_voucher_id), amount: l.discount_amount, percent: l.discount_percent,
    thirdParty: l.kind === 'product' && !!l.product_id && isThirdParty(l.product_id),
    saved: unchangedDraft(l) ? l.saved_money ?? null : null,
  })),
    // B: every input that can change a line's applied price must be here,
    // or totals go stale when the pricing mode flips.
    [cLines, originalDrafts, activeStore, prices, products, vouchers, savedVouchers, promotions, voucherStorePrices, promoStorePrices, therapyPrices, therapyPackages, choiceGroups, choiceOptions, specialProducts, therapyServices, therapyServiceStores, creditPkgs, creditBundles, ticketOptions]);
  const topupPreview = useMemo(() => cLines.reduce((s, l) => s + lineTopup(l), 0),
    [cLines, originalDrafts, activeStore, prices, choiceGroups, choiceOptions]);
  // A discount voucher as the selects list it.
  const discountVoucherLabel = (v: Voucher) =>
    `${v.name} — ${v.voucher_kind === 'fixed_discount' ? money(v.discount_amount ?? 0) + ' off' : `${v.discount_percent}% off${v.max_discount_cap ? ` (cap ${money(v.max_discount_cap)})` : ''}`}`
    + (voucherCategory(v) === 'birthday' && v.birthday_rule ? ` · ${BIRTHDAY_RULE_LABELS[v.birthday_rule].toLowerCase()}` : '');
  // The discounts a line may carry (owner, 3 Oct 2026): see discountChoicesFor.
  const discountChoicesOf = (l: LineDraft): DiscountChoice[] => ticketKind(l) === 'upgrade' ? [] : discountChoicesFor(l.kind,
    { thirdParty: l.kind === 'product' && !!l.product_id && isThirdParty(l.product_id), inventoryManager: profile?.role === 'inventory_manager',
      notOwnerOrManager: !isOwnerOrManager(profile?.role) }).filter(c => c === '' || c === 'foc' || !onePrice(l));
  // What the line's Discount select lists: those, less a voucher category
  // with nothing on offer today, unless the line already has it.
  const discountOptionsOf = (l: LineDraft): DiscountChoice[] => discountChoicesOf(l)
    .filter(c => !isVoucherChoice(c) || offeredCategories.has(c) || l.discount === c);
  // The line as it was saved, when it is a saved line.
  const savedDraftOf = (l: LineDraft) => l.invoice_item_id ? originalDrafts.find(o => o.invoice_item_id === l.invoice_item_id) : undefined;
  // Switching a line's discount (switchDiscount): one discount per line, so
  // everything the previous choice set is cleared. Choosing the saved one
  // again brings back what was saved; an old FOC-and-voucher line keeps what
  // it had of the one chosen. FOC chosen afresh starts with every unit free.
  const chooseDiscount = (l: LineDraft, choice: DiscountChoice): LineDraft =>
    switchDiscount(l, choice, savedDraftOf(l), id => voucherCategory(voucherById(id)) ?? 'voucher');
  // A line whose item changed keeps its discount only where the new item
  // may take it (a voucher never reaches a third-party product).
  const keepAllowedDiscount = (l: LineDraft): LineDraft => {
    const c = l.discount ?? '';
    return c === '' || c === 'legacy' || c === 'exchange' || discountChoicesOf(l).includes(c) ? l : chooseDiscount(l, '');
  };

  // The invoice as create_invoice totals it (invoiceTotals): the lines' own
  // discounts, the manual discount on the whole subtotal, the Discount
  // Voucher on what is left of our own products, all capped at the subtotal.
  // Edits are totalled the same way (384 brought refresh_invoice_discount_total
  // into line with creation).
  const totalsPreview = useMemo(() => invoiceTotals({ lines: linePreview, manual: cDiscount || 0,
    invoiceVoucher: cDiscountVoucher ? voucherById(cDiscountVoucher) ?? null : null }),
    [linePreview, cDiscount, cDiscountVoucher, vouchers, savedVouchers]);
  const createSubtotal = fromCents(totalsPreview.subtotal);
  const focValuePreview = fromCents(totalsPreview.focTotal);
  const lineDiscountPreview = fromCents(totalsPreview.lineDiscounts);
  const voucherDiscountPreview = fromCents(totalsPreview.voucherDiscount);
  const previewTotal = fromCents(totalsPreview.total);

  const hasPromoLine = useMemo(() => cLines.some(l => l.kind === 'promotion' && l.promotion_id), [cLines]);

  // Whole-invoice voucher eligibility: fixed vouchers need the discountable
  // base (excl. 3rd-party lines) to be STRICTLY above their amount.
  const eligibleWholeVouchers = useMemo(() =>
    discountVouchers.filter(v => v.voucher_kind !== 'fixed_discount' || toCents(v.discount_amount) < totalsPreview.voucherBase),
    [discountVouchers, totalsPreview.voucherBase]);
  useEffect(() => {
    if (!editingInvoiceId && cDiscountVoucher && !eligibleWholeVouchers.some(v => v.id === cDiscountVoucher)) setCDiscountVoucher('');
  }, [cDiscountVoucher, eligibleWholeVouchers]);
  useEffect(() => { if (!editingInvoiceId && hasPromoLine && cDiscountVoucher) setCDiscountVoucher(''); }, [hasPromoLine, cDiscountVoucher]);


  // All vouchers can be sold as a line item (a discount voucher sold now is
  // redeemed by the buyer on a future invoice). Only discount vouchers can be
  // used in the Discount Voucher slot (Normal vouchers have no discount value).
  // 548: the classes are listed under Class, not under Voucher.
  const sellableVouchers = useMemo(() => vouchers.filter(v => !classVoucherIds.includes(v.id)), [vouchers, classVoucherIds]);
  const classVouchers = useMemo(() => vouchers.filter(v => classVoucherIds.includes(v.id)), [vouchers, classVoucherIds]);

  const resetCreate = () => {
    // Blank when there is a real choice to make.
    setCStore(isStaff && myStores.length === 1
      ? (myStores[0]?.store_id ?? assignedStoreId ?? '') : '');
    setCCustomer(''); setCBusinessDate(singaporeToday()); setCNotes(''); setCPrintNote('');
    setIssuedRecipientsConfirmed(false); setIssuedHeaderBefore(null);
    setCInstalment({ instalment_category: '', instalment_method_id: '', instalment_months: '' });
    setEditRequestId(crypto.randomUUID());
    // A new form is a new request (416, CREATE-15).
    setCreateRequestId(crypto.randomUUID());
    setOriginalDrafts([]); setAffTouched(false); setCAffiliate(''); setCorrectionPreview(null); setBenefitAction(''); setPayEdits({}); setPaymentsBeforeEdit([]); setStatusBeforeEdit(''); setCCreatedBy(''); setCreatedByBeforeEdit('');
    correctionReviewedRef.current = null; setCorrectionNotice(null);
    setCLines([{ kind: 'product', product_id: '', voucher_id: '', promotion_id: '', quantity: 1, line_voucher_id: '', selections: {} }]); setCDiscount(0);
    setCDiscountVoucher(''); setCServiceStaff([]); setCSavedStaff([]); setCErr(null);
    setCDiscountReason(''); setDiscountReasonErr(null); setDiscountBeforeEdit(0);
    setEditConflict(null); editBaseRef.current = null;
    setKeptTicketOptions([]);
  };

  // What the correction sends about money. Amount or date changes go through
  // the per-payment rule (the original receipt stays; a reversal and a
  // replacement are recorded); a method-only change stays in place as before;
  // a removal is a reversal with no replacement and no refund.
  const paymentChanges = () => {
    const payment_methods: { payment_id: string; payment_method_id: string }[] = [];
    const payment_corrections: ({ payment_id: string; amount: number; date: string; payment_method_id: string }
      | { payment_id: string; parts: { amount: number; date: string; payment_method_id: string }[] })[] = [];
    const payment_removals: string[] = [];
    for (const p of paymentsBeforeEdit) {
      const e = payEdits[p.id];
      if (!e) continue;
      if (e.remove) { payment_removals.push(p.id); continue; }
      if (e.parts.length > 1) {
        // A split: every part is a replacement of this payment.
        payment_corrections.push({ payment_id: p.id, parts: e.parts.map(x => ({ amount: Number(x.amount), date: x.date, payment_method_id: x.payment_method_id })) });
        continue;
      }
      const one = e.parts[0];
      const amountChanged = Math.abs(Number(one.amount) - Number(p.amount)) > 0.004;
      const dateChanged = one.date !== sgDateOf(p);
      if (amountChanged || dateChanged) {
        payment_corrections.push({ payment_id: p.id, amount: Number(one.amount), date: one.date, payment_method_id: one.payment_method_id });
      } else if (one.payment_method_id !== p.payment_method_id) {
        payment_methods.push({ payment_id: p.id, payment_method_id: one.payment_method_id });
      }
    }
    return { payment_methods, payment_corrections, payment_removals };
  };

  const handleCreate = async (opts?: { reasonGiven?: boolean }) => {
    // A second click while the first is in flight would create a second invoice.
    if (cSaving) return;
    // 416 rule 3: never after today in Singapore; a date once set stays set.
    const dateProblem = businessDateProblem(cBusinessDate, { editing: !!editingInvoiceId,
      savedDate: editingInvoiceId ? String(editBaseRef.current?.business_date ?? '') : null, today: singaporeToday() });
    if (dateProblem) { setCErr(dateProblem); return; }
    // 457: a completed FOC invoice's instalment fields are not shown or sent.
    const instalmentError = correctingFoc ? null : validateInstalment(cInstalment);
    if (instalmentError) { setCErr(instalmentError); return; }
    if (isStaff && myStores.length === 0) { setCErr('You are not assigned to a store, so you cannot create invoices. Ask an Owner or Manager to assign you.'); return; }
    const effectiveStore = isStaff
      ? (staffMustChooseStore ? cStore : (cStore || assignedStoreId || myStores[0]?.store_id || ''))
      : cStore;
    if (!effectiveStore) { setCErr('Choose which store this invoice belongs to.'); return; }
    if (!effectiveStore) { setCErr('Select a store.'); return; }
    if (!cCustomer) { setCErr('Select a customer.'); return; }
    const activeLines = cLines.filter(l => l.quantity > 0 && (
      l.kind === 'product' ? l.product_id
      : l.kind === 'voucher' ? l.voucher_id
      : l.kind === 'therapy' ? (l.therapy_service_id || l.therapy_package_id)
      : (l.kind === 'special_product' || l.kind === 'rental') ? l.special_product_id
      : l.kind === 'credit_package' ? l.credit_package_id
      : l.kind === 'premium_bundle' ? l.premium_bundle_id
      : l.kind === 'event_ticket' ? l.event_ticket_option_id
      : l.promotion_id));
    if (activeLines.length === 0) { setCErr('Add at least one product, voucher, promotion, therapy, credit package, premium bundle or event ticket line.'); return; }
    // An event ticket covers its option's number of days and names every
    // person (the server checks the same).
    for (const l of activeLines) {
      if (l.kind !== 'event_ticket') continue;
      const o = ticketOption(l.event_ticket_option_id);
      const label = o ? `"${o.event_name} — ${o.option_name}"` : 'The event ticket';
      if (o && (l.event_days ?? []).length !== o.days_count) {
        setCErr(`${label}: choose ${o.days_count} day${o.days_count === 1 ? '' : 's'}.`); return;
      }
      if ((l.attendees ?? []).length === 0 || (l.attendees ?? []).some(a => !a.name.trim())) {
        if (ticketKind(l) !== 'upgrade') { setCErr(`${label}: give the name of every person.`); return; }
      }
      const entryNeeds = entryLineProblem(ticketKind(l), l.attendees ?? []);
      if (entryNeeds) { setCErr(`${label}: ${entryNeeds}`); return; }
    }
    // Choice-group completeness check (client-side; server re-validates).
    for (const l of activeLines) {
      if (l.kind !== 'promotion' || unchangedDraft(l)) continue;
      for (const g of groupsFor(l.promotion_id)) {
        const need = g.choose_qty * l.quantity;
        const got = selSum(l, g.id);
        if (got !== need) {
          setCErr(`"${promotions.find(p => p.id === l.promotion_id)?.name}" — ${g.label}: choose exactly ${need} (currently ${got}).`);
          return;
        }
      }
    }
    // Reward-voucher completeness for Premium Bundles (server re-validates via
    // validate_bundle_voucher_selection). Only bundles that grant vouchers.
    for (const l of activeLines) {
      if (l.kind !== 'premium_bundle' || unchangedBenefitDefinition(l)) continue;
      const need = bundleGrants(l.premium_bundle_id);
      if (need <= 0) continue;
      const got = Object.values(l.bundle_voucher_selection ?? {}).reduce((a, c) => a + (c || 0), 0);
      if (got !== need) {
        const b: any = creditBundles.find(x => x.id === l.premium_bundle_id);
        setCErr(`"${b?.name ?? 'Premium bundle'}" — choose exactly ${need} reward voucher(s) (currently ${got}).`);
        return;
      }
    }
    // One discount per line (384). Each line is checked here first so the
    // refusal names the line; the server checks the same and has the final
    // say (the birthday rules among them).
    for (const l of activeLines) {
      const i = cLines.indexOf(l);
      // 507: a voucher or therapy line given free is an Owner's or Manager's
      // to give; a saved one left as it is goes back as saved.
      if (l.discount === 'foc' && !unchangedDraft(l) && !canGiveFocOn(profile?.role, l.kind)) {
        setCErr(`Line ${i + 1}: ${FOC_OWNER_ONLY_KINDS.includes(l.kind) ? APPROVAL_MESSAGES.focOwnerOnly : 'only an Owner or Manager can make a voucher or therapy line free of charge.'} Choose another discount, or ask an ${FOC_OWNER_ONLY_KINDS.includes(l.kind) ? 'Owner' : 'Owner or Manager'}.`); return;
      }
      const problem = lineDiscountProblem(l, { valueCents: linePreview[i]?.charged ?? 0, changed: !unchangedDraft(l),
        allowed: discountChoicesOf(l), quantity: l.quantity, saved: savedDraftOf(l) });
      if (problem) { setCErr(`Line ${i + 1}: ${problem}`); return; }
    }
    const ovr = (l: LineDraft) => ({ invoice_item_id: l.invoice_item_id || null, ...(l.unit_price !== undefined ? { unit_price: l.unit_price } : {}) });
    // The line's one discount travels with it (lineDiscountPayload): FOC as
    // foc_quantity and its reason, with `quantity` still the full quantity
    // (the server derives the charged value from quantity - foc_quantity); a
    // voucher as its type and line_voucher_id; a manual or percentage
    // discount as its amount or percent and its internal reason.
    const disc = (l: LineDraft) => lineDiscountPayload(l);
    const validLines = activeLines.map(l => l.kind === 'voucher'
      ? { kind: 'voucher', voucher_id: l.voucher_id, quantity: l.quantity, ...ovr(l), ...disc(l) }
      : l.kind === 'promotion'
      ? {
          kind: 'promotion', promotion_id: l.promotion_id, quantity: l.quantity,
          // Only this promotion's own groups (416 rule 1, CREATE-4): picks
          // left from another bundle the line held are never sent.
          selections: Object.keys(l.selections).filter(groupId => groupsFor(l.promotion_id).some(g => g.id === groupId)).map(groupId => {
            const g = groupsFor(l.promotion_id).find(g => g.id === groupId);
            const saved = detailSelections.find(s => s.invoice_item_id === l.invoice_item_id && s.group_id === groupId);
            return ({
            group_id: groupId,
            options: Object.entries(l.selections[groupId] ?? {})
              .filter(([, q]) => (q || 0) > 0)
              .map(([itemId, q]) => {
                // Which column the picked id belongs in is decided by the
                // group's kind. It used to be product-or-voucher only, so a
                // therapy, credit-package or promotion pick was sent as a
                // voucher and refused by the server.
                const kind = g?.item_kind ?? (saved?.product_id ? 'product' : 'voucher');
                const blank = {
                  product_id: null as string | null, voucher_id: null as string | null,
                  therapy_package_id: null as string | null, credit_package_id: null as string | null,
                  child_promotion_id: null as string | null,
                };
                switch (kind) {
                  case 'voucher':        return { ...blank, voucher_id: itemId, quantity: q };
                  case 'therapy':        return { ...blank, therapy_package_id: itemId, quantity: q };
                  case 'credit_package': return { ...blank, credit_package_id: itemId, quantity: q };
                  case 'promotion':      return { ...blank, child_promotion_id: itemId, quantity: q };
                  default:               return { ...blank, product_id: itemId, quantity: q };
                }
              }),
          }); }),
          ...ovr(l), ...disc(l),
        }
      : l.kind === 'therapy'
      ? { kind: 'therapy', therapy_package_id: l.therapy_service_id ? null : l.therapy_package_id, therapy_service_id: l.therapy_service_id || null, quantity: l.therapy_service_id ? l.quantity : 1,
          // Absent means "choose later" — the server treats a missing intent
          // as no choice rather than as a default.
          therapy_benefit_intent: l.therapy_benefit_intent || null, ...ovr(l), ...disc(l) }
      : l.kind === 'credit_package'
      ? { kind: 'credit_package', credit_package_id: l.credit_package_id, quantity: 1, ...ovr(l), ...disc(l) }
      : l.kind === 'premium_bundle'
      ? { kind: 'premium_bundle', premium_bundle_id: l.premium_bundle_id, quantity: 1, ...ovr(l), ...disc(l),
          // Saved selections remain evidence even if the current bundle's
          // voucher quantity changed or the catalogue entry was retired.
          voucher_selection: Object.entries(l.bundle_voucher_selection ?? {})
                .filter(([, q]) => (q || 0) > 0)
                .map(([voucher_id, quantity]) => ({ voucher_id, quantity }))
        }
      : l.kind === 'event_ticket'
      ? { kind: 'event_ticket', event_ticket_option_id: l.event_ticket_option_id,
          quantity: (l.attendees ?? []).length, event_days: [...(l.event_days ?? [])].sort(),
          attendees: (l.attendees ?? []).map(a => ({ ...(a.guest_id ? { guest_id: a.guest_id } : {}),
            name: a.name.trim(), phone: a.phone?.trim() || null, customer_id: a.customer_id || null,
            ...entryPerson(a, ticketKind(l), a.guest_id ? savedDraftOf(l)?.attendees?.find(x => x.guest_id === a.guest_id) : undefined) })),
          ...ovr(l), ...disc(l) }
      : l.kind === 'special_product'
      ? { kind: 'special_product', special_product_id: l.special_product_id, quantity: l.quantity, ...ovr(l), ...disc(l) }
      : l.kind === 'rental'
      ? { kind: 'rental', special_product_id: l.special_product_id, quantity: l.quantity,
          rental_rate_type: l.rental_rate_type ?? 'day',
          rental_periods: Math.max(1, l.rental_periods ?? 1),
          rental_start_date: l.rental_start_date || null,
          rental_return_date: l.rental_return_date || null,
          ...ovr(l), ...disc(l) }
      : { kind: 'product', product_id: l.product_id, quantity: l.quantity, ...ovr(l), ...disc(l) });
    const allItems: any[] = validLines.filter(Boolean);
    // create_invoice requires at least one product/voucher/promotion line
    // to open the invoice. Therapy is added right after. For a therapy-ONLY sale,
    // create the invoice, then it gets the therapy line — but we need a seed, so
    // require another line, OR fall back to creating an empty
    // invoice shell is not supported. Guide the user in that rare case.

    setCSaving(true); setCErr(null);
    // Phase 13: the same payload edits an existing unpaid invoice in place —
    // update_invoice revalidates every rule exactly as create_invoice does.
    // A correction's reason is asked for only when it is saved (the window
    // Save the correction opens over the summary), so Review Changes needs none.
    // The same rule the server enforces: a positive discount that is new, or
    // changed, needs a reason. An unchanged historical one does not.
    const needsDiscountReason = (cDiscount || 0) > 0
      && (!editingInvoiceId || Number(cDiscount) !== Number(discountBeforeEdit));
    if (needsDiscountReason && !cDiscountReason.trim()) {
      setDiscountReasonErr('Give the internal reason for this manual discount.');
      setCErr('A manual discount needs a reason before the invoice can be saved.');
      setCSaving(false);
      setReasonFocusTick(t => t + 1);
      return;
    }

    // Each payment kept needs a positive amount and the date it was received;
    // the server refuses anything else, so say it here first.
    if (editingInvoiceId && paymentsBeforeEdit.some(p => {
      const e = payEdits[p.id];
      return e && !e.remove && (e.parts.length === 0 || e.parts.some(x => !(Number(x.amount) > 0) || !x.date));
    })) {
      setCErr('Each payment kept — and each part of a split — needs a positive amount and the date it was received. To take a payment out, mark it as recorded by mistake.');
      setCSaving(false); return;
    }
    // 416 rule 4: no part dated after today, none with more than 2 decimals.
    if (editingInvoiceId) {
      const kept = paymentsBeforeEdit.flatMap(p => (payEdits[p.id] && !payEdits[p.id].remove) ? payEdits[p.id].parts : []);
      if (kept.some(x => !hasAtMostTwoDecimals(x.amount))) { setCErr(TWO_DECIMALS_MESSAGE); setCSaving(false); return; }
      if (kept.some(x => x.date > singaporeToday())) { setCErr('A payment cannot be dated in the future.'); setCSaving(false); return; }
    }
    // Another user or tab changed this invoice while it was being edited. The
    // server refuses a stale save anyway; asking for the review here first
    // keeps the entries and makes the refusal not the first anyone hears of it.
    if (editingInvoiceId && editConflict && !editConflict.reviewed) {
      setCErr('This invoice was changed by another user or tab. Review the current invoice (above) before saving.');
      setCSaving(false); return;
    }

    const header = {
      customer_id: cCustomer, store_id: effectiveStore, notes: cNotes || null,
      // 456: always sent, so clearing the box clears the note (blank is none).
      print_note: cPrintNote.trim() || null,
      preserve_issued_recipients: issuedRecipientsConfirmed,
      ...(benefitAction ? { benefit_action: benefitAction } : {}),
      manual_discount: cDiscount || 0, discount_voucher_id: cDiscountVoucher || null,
      service_staff: cServiceStaff, business_date: cBusinessDate || null,
      // 457: not sent when correcting a completed FOC invoice (not shown there).
      ...(correctingFoc ? {} : {
        instalment_category: cInstalment.instalment_category || null,
        instalment_method_id: cInstalment.instalment_method_id || null,
        instalment_months: cInstalment.instalment_months || null,
      }),
      // Internal. Sent only with a positive discount; the server refuses a
      // positive discount without one and clears it when the discount goes.
      manual_discount_reason: (cDiscount || 0) > 0 ? cDiscountReason.trim() : null,
      ...(editingInvoiceId ? { expected_edit_count: expectedEditCount } : {}),
      // 528 (the user, 19 Nov 2026): the affiliate is an Owner's or Manager's to
      // change in a correction too; it is never sent for anyone else.
      ...(affTouched && mayChangeInvoiceAffiliate(profile?.role) ? { affiliate_id: cAffiliate || null } : {}),
      ...(cCreatedBy && cCreatedBy !== createdByBeforeEdit ? { created_by: cCreatedBy } : {}),
      ...paymentChanges(),
    };
    // 533 (M9, 20 Nov 2026): a Manager's edit that removes or splits payments counts toward the
    // S$1,000 a Manager takes back on one invoice, with its refunds and payments lowered before.
    if (editingInvoiceId && profile?.role === 'manager') {
      const drop = paymentDropOf(paymentsBeforeEdit, payEdits);
      if (drop > 0) {
        const { data: ro } = await supabase.rpc('invoice_refund_options', { p_invoice_id: editingInvoiceId });
        if (ro && !refundWithinRole('manager', Number((ro as any).financial?.refunded ?? 0) + loweredPaymentsTotal(paymentsBeforeEdit), drop)) {
          setCSaving(false); setCErr(APPROVAL_MESSAGES.refundCap); return;
        }
      }
    }
    // Show what the correction will do before doing it. Confirming from the
    // summary calls back in with the preview already shown.
    // CREATE-5: the summary describes the form as it was when it was asked
    // for. If the form no longer matches it, the summary is asked for again
    // and nothing is saved.
    const fingerprint = editingInvoiceId ? correctionFingerprint(allItems, header) : null;
    const changedAfterReview = !!editingInvoiceId && !!correctionPreview && correctionReviewedRef.current !== fingerprint;
    if (changedAfterReview) setCorrectionPreview(null);
    if (editingInvoiceId && (!correctionPreview || changedAfterReview)) {
      setPreviewing(true);
      setCorrectionNotice(changedAfterReview ? REVIEW_AGAIN_MESSAGE : null);
      // 416 rule 11 (CREATE-M1): the corrected lines go with it, so the summary
      // says what the total and status become and any refund due.
      const { data: pv, error: pErr } = await supabase.rpc('preview_invoice_correction',
        { p_invoice_id: editingInvoiceId, p_header: { ...header, items: allItems } });
      setPreviewing(false); setCSaving(false);
      if (pErr) { setCErr(pErr.message); return; }
      correctionReviewedRef.current = fingerprint;
      setCorrectionPreview(pv);
      return;
    }
    // A correction is saved from its reason window (the user, 17 Nov 2026):
    // Save the correction opens it, once the form still matches its summary,
    // and the window's Save correction comes back here with the reason given.
    if (editingInvoiceId && editingPaid) {
      if (!opts?.reasonGiven) {
        setCSaving(false); setReasonErr(null); setReasonOpen(true);
        return;
      }
      if (!editReason.trim()) {
        setCSaving(false);
        setReasonErr('Give a reason for the invoice correction — it is kept in the revision history.');
        reasonInputRef.current?.focus();
        return;
      }
    }
    const { data, error } = editingInvoiceId
      ? await supabase.rpc('correct_invoice', { p_invoice_id: editingInvoiceId, p_items: allItems,
          p_header: header, p_reason: editReason.trim() || null, p_request_id: editRequestId })
      : await supabase.rpc('create_invoice_with_details', { p_store_id: effectiveStore, p_customer_id: cCustomer,
          // 416 (CREATE-15): the form's request id; the same request again
          // returns the invoice it made.
          p_items: allItems, p_header: { ...header, request_id: createRequestId } });
    setCSaving(false);
    if (error) {
      // 399: a correction that takes off goods the customer already took says
      // so plainly (the machine prefix off): record them as returned first.
      setCErr(goodsRefusal(error.message) ?? error.message);
      // The refusal is shown on the form, so the reason window steps aside.
      setReasonOpen(false);
      setCorrectionPreview(null); setCorrectionNotice(null);
      // Someone else saved this invoice first (expected_edit_count). Say so
      // where the entries are, with the review, rather than as a bare refusal.
      if (editingInvoiceId && /changed by another user/i.test(error.message)) markEditConflict();
      // The server's refusal names the field; put the cursor in it.
      if (/MANUAL_DISCOUNT_REASON_REQUIRED/.test(error.message)) {
        setDiscountReasonErr('Give the internal reason for this manual discount.');
        setReasonFocusTick(t => t + 1);
      }
      // This particular refusal has a way forward, so offer it rather than
      // leaving a message the operator can do nothing with. The review is an
      // Owner's or Manager's; a staff member's refusal already says to ask one.
      if (editingInvoiceId && isOwnerOrManager(profile?.role)
          && /Historical component snapshots need review/i.test(error.message)) {
        setStockReviewFor(editingInvoiceId);
      }
      return;
    }
    const newInvoiceId = editingInvoiceId ? null : (typeof data === 'string' ? data : (data as any)?.id ?? null);
    if (editingInvoiceId) {
      const notes = [correctionTherapyNote((data as any)?.therapy), correctionVoucherNote((data as any)?.foc_vouchers)]
        .filter(Boolean);
      setTherapyNote(notes.length ? notes.join(' ') : null);
      // 458: and what the correction did to the invoice's rentals.
      const rentalNote = correctionRentalNote((data as any)?.rentals);
      if (rentalNote) setTherapyNote(n => [n, rentalNote].filter(Boolean).join(' '));
      // 497: and to its special sales.
      const specialNote = correctionSpecialNote((data as any)?.special);
      if (specialNote) setTherapyNote(n => [n, specialNote].filter(Boolean).join(' '));
    }
    noteLocalChangeRef.current([newInvoiceId ?? editingInvoiceId].filter(Boolean) as string[]);
    setCorrectionPreview(null);
    setCreateOpen(false); resetCreate(); setEditingInvoiceId(null);
    setEditingPaid(false); setEditReason(''); setReasonOpen(false); setReasonErr(null);
    if (newInvoiceId) {
      // Creation succeeded. Continue into the invoice that was just made rather
      // than dropping back to the list, and let its own detail view say what it
      // needs — a payment, or an FOC confirmation, or nothing.
      const { data: invRow, error: openError } = await supabase.from('invoices').select('*').eq('id', newInvoiceId).single();
      if (openError || !invRow) {
        // The invoice EXISTS. Saying creation failed here, or inviting another
        // attempt, is how a duplicate gets made.
        setCreatedPending({ id: newInvoiceId, message: 'The invoice was created but could not be opened just now. It is saved — open it to continue.' });
      } else {
        await openDetail(invRow as Invoice);
      }
    }
    void refreshList({ afterSave: editingInvoiceId ? 'The correction was saved' : 'The invoice was created',
      changed: [newInvoiceId ?? editingInvoiceId].filter(Boolean) as string[] });
  };

  // Phase 13 — prefill the builder modal from an unpaid invoice and switch it
  // into edit mode. Store is shown but locked; number/date never change.
  /* Which actions this invoice actually supports.
   *
   * Derived from the recorded financial and lifecycle state, not from
   * paid_amount: a refunded invoice has its paid amount back at zero and must
   * not fall into the ordinary unpaid-edit path because of it. The server
   * enforces the same rules; this only decides what to offer. */
  const financialState = detailFinancial as any;
  const netReceived = Number(financialState?.net_received ?? 0);
  const refundedAmount = Number(financialState?.refunded ?? 0);
  const settledHistory = detailPayments.length > 0 || netReceived > 0 || refundedAmount > 0;
  // 'cancellation_requested' and 'refund_requested' are retired (409): no
  // invoice holds them. They stay in the type and its labels so old audit rows
  // still read (CREATE-18).
  const auditedStatuses = ['paid', 'partially_paid', 'cancelled', 'refunded', 'completed_foc'];
  // 457 (the Owner, 22 Oct 2026): an invoice once settled (locked_at: paid or
  // completed FOC at some point, never cleared) is corrected as a settled one
  // even when it is unpaid again, as after a correction took its FOC off.
  // The server refuses it an ordinary edit (can_edit_invoice), so the page
  // offers Correct Invoice (Owners and Managers, a reason) there, not Edit.
  const needsAuditedCorrection = Boolean(detail) && (
    auditedStatuses.includes(String(detail?.status)) || settledHistory
    || Boolean((detail as any)?.is_topup) || Boolean((detail as any)?.is_exchange)
    || Boolean(detail?.locked_at));
  const canManageInvoice = isOwnerOrManager(profile?.role);
  // 377: staff correct a paid or part-paid invoice of a store they work at.
  // Prices, payment amounts and dates, removing or splitting a payment, the
  // store and who raised it stay with an Owner or Manager. The server decides
  // (staff_may_correct_invoice, which also says no while a refund or
  // cancellation request is waiting); the page asks it about the open invoice
  // so the button is offered exactly where a save would be accepted.
  const [staffMayCorrect, setStaffMayCorrect] = useState(false);
  useEffect(() => {
    const id = detail?.id;
    setStaffMayCorrect(false);
    if (!isStaff || !id || !['paid', 'partially_paid'].includes(String(detail?.status))
        || (detail as any)?.is_topup || (detail as any)?.is_exchange) return;
    let live = true;
    void supabase.rpc('staff_may_correct_invoice', { p_invoice_id: id })
      .then(({ data }) => { if (live) setStaffMayCorrect(data === true); });
    return () => { live = false; };
  }, [isStaff, detail?.id, detail?.status]);
  // 396: a rental's late fee is set once, at its Return on the Special page,
  // and its line is never corrected here (the database refuses). Its customer,
  // store and date are the rental's and the return's, so Correct Invoice is
  // not offered; a wrong payment method, amount or date is corrected on the
  // payment itself ("Correct amount / date"), and money goes back by a refund
  // or a cancellation.
  const isLateFeeInvoice = detailItems.some(it => it.line_kind === 'late_fee');
  const canCorrectInvoice = (canManageInvoice || staffMayCorrect) && !isLateFeeInvoice;
  // In the correction form: a staff member's correction, with the money parts read-only.
  const staffCorrection = editingPaid && isStaff;
  // 457 (the Owner, 22 Oct 2026): correcting a completed FOC invoice. Its
  // instalment terms mean nothing on a free invoice: the fields are not shown
  // and not sent, so the server keeps whatever is saved.
  const correctingFoc = editingPaid && !!editingInvoiceId && editBaseRef.current?.status === 'completed_foc';
  // 570 (the Owner, 24 Dec 2026): correcting the invoice of an exchange. Its items, prices, discount and store are
  // the exchange's own: shown, but locked. Its date follows the rule for exchanges (424).
  const correctingExchange = editingPaid && !!editingInvoiceId && Boolean((editBaseRef.current as any)?.is_exchange);
  const exchangeDates = correctingExchange ? exchangeInvoiceDates(editBaseRef.current ? invoiceDate(editBaseRef.current) : '', singaporeToday(), paymentsBeforeEdit.length > 0) : null;
  // 409: everyone uses the guided Refund / Cancel. An Owner or Manager
  // confirms it there; anyone else raises it as a request (the dialog's
  // canApprove=false), which changes nothing on the invoice until an Owner or
  // Manager approves it on Approvals. A cancelled or refunded invoice has
  // nothing left to refund or cancel (the server refuses it).
  // 417 (AFTER-14): while a request waits, the button says so: an Owner or
  // Manager opens it to review, anyone else is told it is waiting.
  const requestWaiting = !!detailRequest?.pending && detailRequest?.invoice_id === detail?.id;
  const refundCancelButton = detail && profile?.role && !['cancelled', 'refunded'].includes(String(detail.status)) ? (
    <button className="btn invoice-refund-cancel" onClick={() => setGuidedOpen(true)} data-testid="invoice-refund-cancel"
      title={requestWaiting
        ? (canManageInvoice ? 'A refund or cancellation request is waiting: review it' : 'A request is already waiting for an Owner or Manager')
        : canManageInvoice ? 'Cancel this invoice, or record a refund'
        : 'Ask an Owner or Manager to cancel this invoice or refund it. Nothing changes until they approve.'}>
      <FileText size={14} /> {requestWaiting
        ? (canManageInvoice ? 'Review request' : 'Request waiting')
        : canManageInvoice ? 'Refund / Cancel' : 'Request refund / cancel'}</button>
  ) : null;
  // 417 (AFTER-14): what the invoice says about its request: one waiting, or
  // the last one rejected with the approver's reason. The requester's own
  // reason is not given here (invoice_request_status leaves it out).
  const requestBanner = (() => {
    const r = detailRequest?.invoice_id === detail?.id ? detailRequest?.request : null;
    if (!r) return null;
    const what = r.action === 'cancel' ? 'cancellation' : r.action === 'refund_partial' ? 'partial refund' : 'refund';
    if (detailRequest.pending) {
      return { kind: 'waiting' as const, text: `A ${what} request is waiting for approval${r.requested_at ? ` since ${displayDay(r.requested_at)}` : ''}${r.requested_by ? ` (raised by ${r.requested_by})` : ''}.` };
    }
    if (r.status === 'rejected') {
      return { kind: 'rejected' as const, text: `The ${what} request was rejected${r.resolved_by ? ` by ${r.resolved_by}` : ''}${r.resolved_at ? ` on ${displayDay(r.resolved_at)}` : ''}${r.rejection_reason ? `: ${r.rejection_reason}` : '.'}` };
    }
    return null;
  })();
  // 409: money still owed back on a cancelled or refunded invoice (a
  // cancellation approved before the money went back) is recorded when it is
  // actually paid back. Owner or Manager; the server checks again. Not on a
  // cancelled invoice whose customer already had part of it: the cancellation
  // kept that, so not all of what it holds is owed back (the finance section
  // says so instead).
  const refundStillDue = Number(detailFinancial?.refund_due ?? 0);
  const recordRefundDueButton = detail && canManageInvoice && ['cancelled', 'refunded'].includes(String(detail.status))
      && refundStillDue > 0.005
      && (String(detail.status) === 'refunded' || (detailUsedValue !== null && detailUsedValue.length === 0)) ? (
    <button className="btn btn-primary" onClick={() => setFinanceRequest({ mode: 'refund_due' })}
      title={`Record that the ${money(refundStillDue)} still due has gone back to the customer`}>
      <CreditCard size={14} /> Record refund paid</button>
  ) : null;

  const openEdit = () => {
    if (!detail) return;
    const selByItem: Record<string, Record<string, Record<string, number>>> = {};
    for (const s0 of detailSelections) {
      const it = s0.invoice_item_id as string, g = s0.group_id as string;
      // Whatever the group offered. Reading only product-or-voucher silently
      // dropped a therapy, credit-package or promotion choice when an invoice
      // was reopened or corrected, so the cashier was shown an unanswered group
      // and the original pick was lost on save.
      const key = (s0.product_id ?? s0.voucher_id ?? (s0 as any).therapy_package_id
                ?? (s0 as any).credit_package_id ?? (s0 as any).child_promotion_id) as string;
      if (!key) continue;
      selByItem[it] = selByItem[it] ?? {};
      selByItem[it][g] = selByItem[it][g] ?? {};
      selByItem[it][g][key] = (selByItem[it][g][key] ?? 0) + Number(s0.quantity ?? 0);
    }
    const lines: LineDraft[] = [];
    for (const it of detailItems) {
      const ovr = { invoice_item_id: it.id, unit_price: Number(it.unit_price), saved_topup: Number((it as any).topup_amount ?? 0) };
      // The line's discount exactly as saved, on every kind of line (a voucher
      // saved before 384 shows under its voucher's category), and the money
      // the server keeps for it while the line is left unchanged.
      const disc = {
        ...restoreLineDiscount(it, id => voucherCategory(voucherById(id)) ?? 'voucher'),
        saved_money: { line_total: Number(it.line_total ?? 0), line_discount: Number(it.line_discount ?? 0), foc_amount: Number(it.foc_amount ?? 0) },
      };
      if (it.line_kind === 'therapy') {
        lines.push({ kind: 'therapy', product_id: '', voucher_id: '', promotion_id: '', therapy_package_id: (it as any).therapy_package_id ?? '', therapy_service_id: (it as any).therapy_service_id ?? '', therapy_service_name: (it as any).therapy_service_name_snapshot ?? '', quantity: it.quantity, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else if (it.line_kind === 'credit_package') {
        // ...disc: a package given away with Make FOC must go back unchanged, or the save re-charges it.
        lines.push({ kind: 'credit_package', product_id: '', voucher_id: '', promotion_id: '', credit_package_id: (it as any).credit_package_id ?? '', quantity: 1, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else if (it.line_kind === 'premium_bundle') {
        // Rebuild the reward-voucher basket from the stored selection so editing
        // shows what was chosen and re-validates against the same rule.
        const basket: Record<string, number> = {};
        const raw = (it as any).bundle_voucher_selection;
        const arr = Array.isArray(raw) ? raw : (typeof raw === 'string' ? (() => { try { return JSON.parse(raw); } catch { return []; } })() : []);
        for (const s of (arr as any[])) { if (s && s.voucher_id) basket[s.voucher_id] = (basket[s.voucher_id] ?? 0) + Number(s.quantity ?? 0); }
        lines.push({ kind: 'premium_bundle', product_id: '', voucher_id: '', promotion_id: '', premium_bundle_id: (it as any).premium_bundle_id ?? '', bundle_voucher_selection: basket, quantity: 1, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else if (it.line_kind === 'voucher') {
        lines.push({ kind: 'voucher', product_id: '', voucher_id: (it as any).voucher_id ?? '', promotion_id: '', quantity: it.quantity, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else if (it.line_kind === 'promotion') {
        lines.push({ kind: 'promotion', product_id: '', voucher_id: '', promotion_id: (it as any).promotion_id ?? '', quantity: it.quantity, line_voucher_id: '', selections: selByItem[it.id] ?? {}, ...ovr, ...disc });
      } else if (it.line_kind === 'event_ticket') {
        // The people come from the guest list, by guest id, so a correction
        // keeps each person's record and check-ins.
        const saved = ((detailEvent?.lines ?? []) as any[]).find(x => x.invoice_item_id === it.id);
        lines.push({ kind: 'event_ticket', product_id: '', voucher_id: '', promotion_id: '',
          event_ticket_option_id: it.event_ticket_option_id ?? '',
          event_days: ((it.event_days ?? []) as string[]).map(d => String(d).slice(0, 10)),
          // One person per person paid for: a missing name is left blank to be
          // filled in, never taken as fewer people.
          attendees: [
            ...((saved?.guests ?? []) as any[]).map(g => ({ guest_id: g.guest_id, name: g.name ?? '', phone: g.phone ?? '', customer_id: g.customer_id ?? undefined,
              // 561: a Standard ticket's own days, and the upgrade it became or stands on.
              ...(saved?.kind ? { linked_as: g.name ?? '', upgrade_of: g.upgrade_of ?? undefined, upgraded_by: g.upgraded_by ?? undefined } : {}),
              ...(saved?.kind === 'standard' ? { days: ((g.days ?? []) as string[]).map(d => String(d).slice(0, 10)) } : {}) })),
            ...Array.from({ length: Math.max(0, it.quantity - ((saved?.guests ?? []) as any[]).length) }, () => ({ name: '' })),
          ],
          quantity: it.quantity, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else if (it.line_kind === 'special_product' || it.line_kind === 'rental') {
        // Without this branch a special or rental line fell through to
        // 'product' with an empty product_id, and reopening the invoice
        // rendered a line the rest of the form could not describe.
        lines.push({ kind: it.line_kind as LineDraft['kind'], product_id: '', voucher_id: '', promotion_id: '',
          special_product_id: (it as any).special_product_id ?? '',
          rental_rate_type: (it as any).rental_rate_type ?? 'day',
          rental_periods: Number((it as any).rental_periods ?? 1),
          rental_start_date: (it as any).rental_start_date
            ? String((it as any).rental_start_date).slice(0, 10) : '',
          rental_return_date: (it as any).rental_return_date
            ? String((it as any).rental_return_date).slice(0, 10) : '',
          quantity: it.quantity, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      } else {
        lines.push({ kind: 'product', product_id: it.product_id ?? '', voucher_id: '', promotion_id: '', quantity: it.quantity, line_voucher_id: '', selections: {}, ...ovr, ...disc });
      }
    }
    setOriginalDrafts(lines);
    // A saved ticket keeps its option in the form even when it is no longer on sale.
    setKeptTicketOptions(((detailEvent?.lines ?? []) as any[]).map(x => ({
      option_id: x.option_id, option_name: x.option_name, days_count: Number(x.days_count), price: 0, unit_price: 0,
      early_bird: false, early_bird_until: null, event_id: x.event_id, event_name: x.event_name, kind: x.kind ?? null,
      days: ((x.event_days ?? []) as string[]).map(d => ({ day: String(d).slice(0, 10), capacity: null, registered: 0 })) })));
    setCStore(detail.store_id);
    setCBusinessDate((detail as any).business_date ?? ''); setCNotes((detail as any).notes ?? '');
    setCPrintNote(detail.print_note ?? '');
    setCInstalment({ instalment_category: (detail as any).instalment_category ?? '',
      instalment_method_id: (detail as any).instalment_method_id ?? '', instalment_months: (detail as any).instalment_months ?? '' });
    setExpectedEditCount((detail as any).edit_count ?? 0); setEditRequestId(crypto.randomUUID());
    editBaseRef.current = detail; setEditConflict(null);
    setCCustomer(detail.customer_id);
    setIssuedRecipientsConfirmed(false);
    // What counts as "this invoice issued benefits" is decided by the server
    // (322), and it means vouchers, credit and allowances — not credit alone.
    // The form used to test invoice items for credit_issued_at, which is the
    // predicate 322 replaced, so a voucher-only invoice was refused for a
    // choice it never offered. Ask the same function the refusal comes from.
    setIssuedHeaderBefore(null);
    setBenefitAction('');
    void (async () => {
      const { data } = await supabase.rpc('invoice_transferable_benefits', { p_invoice_id: detail.id });
      if (!((data as any[]) ?? []).length) return;
      setIssuedHeaderBefore({ customer: detail.customer_id, store: detail.store_id });
      // Moving them with the customer is what a reassignment almost always
      // means, so it is offered ready to save. Keeping them is still one click
      // away, because the two outcomes are not interchangeable.
      setBenefitAction('transfer');
      setIssuedRecipientsConfirmed(true);
    })();
    setCLines(lines.length ? lines : [{ kind: 'product', product_id: '', voucher_id: '', promotion_id: '', quantity: 1, line_voucher_id: '', selections: {} }]);
    setCDiscount(Number((detail as any).manual_discount ?? 0));
    setCDiscountVoucher((detail as any).discount_voucher_id ?? '');
    // Restored exactly as saved, so an unrelated edit cannot erase it. The
    // amount at open decides whether a reason is demanded on save: only a
    // changed positive amount needs one, so history is never asked to invent.
    setCDiscountReason(String((detail as any).manual_discount_reason ?? ''));
    setDiscountReasonErr(null);
    setDiscountBeforeEdit(Number((detail as any).manual_discount ?? 0));
    setCServiceStaff(detailServiceStaff); setCSavedStaff(servedBy());
    setEditingInvoiceId(detail.id);
    // 457: as the server decides it (correct_invoice): a once-settled
    // (locked) invoice, a refund top-up and an exchange's replacement invoice
    // are corrections too, with a reason, even while unpaid with no payment.
    setEditingPaid(!['draft', 'unpaid'].includes(String(detail.status)) || detailPayments.length > 0
      || Boolean(detail.locked_at) || Boolean((detail as any).is_topup) || Boolean((detail as any).is_exchange));
    setEditReason(''); setReasonOpen(false); setReasonErr(null);
    setCAffiliate((detail as any).affiliate_id ?? '');
    setAffTouched(false);
    {
      // Only payments still standing are offered; a reversed entry and the
      // receipt it superseded are history.
      const current = currentPaymentsOf(detailPayments);
      setPayEdits(Object.fromEntries(current
        .filter(p2 => !(methods.find(m => m.id === p2.payment_method_id) as any)?.is_wallet_credit)
        .map(p2 => [p2.id, { parts: [{ amount: Number(p2.amount).toFixed(2), date: sgDateOf(p2), payment_method_id: p2.payment_method_id }], remove: false }])));
      setPaymentsBeforeEdit(current);
      setStatusBeforeEdit(String(detail.status));
    }
    setCCreatedBy((detail as any).created_by ?? '');
    setCreatedByBeforeEdit((detail as any).created_by ?? '');
    void loadAffiliateOptions();
    setDetail(null);
    setCErr(null);
    // CREATE-5: a summary left open on another invoice is not this one's.
    setCorrectionPreview(null); setCorrectionNotice(null); correctionReviewedRef.current = null;
    setCreateOpen(true);
  };

  // Event sales (370). An invoice is an event's sale when it is dated on an
  // event day at one of the event's stores, or holds a ticket to it; staff can
  // mark it otherwise, and undo that.
  const canTagEvents = ['owner', 'admin', 'manager', 'staff'].includes(String(profile?.role ?? ''));
  const loadEventsForTag = async () => {
    if (eventOptionsForTag.length > 0) return;
    const { data } = await supabase.rpc('events_list');
    setEventOptionsForTag(((data as any[]) ?? []).map(e => ({ id: e.id, name: e.name })));
  };
  const changeInvoiceEvent = async (choice: string) => {
    if (!detail) return;
    setEventTagBusy(true); setEventTagErr(null);
    const { error } = choice === 'auto'
      ? await supabase.rpc('clear_invoice_event', { p_invoice_id: detail.id })
      : await supabase.rpc('set_invoice_event', { p_invoice_id: detail.id, p_event_id: choice === 'none' ? null : choice, p_reason: null });
    if (error) { setEventTagErr(error.message); setEventTagBusy(false); return; }
    const { data } = await supabase.rpc('invoice_event_guests', { p_invoice_id: detail.id });
    setDetailEvent(data ?? null); setEventTagBusy(false);
    setEventByInvoice(prev => ({ ...prev, [detail.id]: (data as any)?.event?.event_name ?? '' }));
  };

  const loadAffiliateOptions = async () => {
    const { data } = await supabase.rpc('active_affiliates_for_picker');
    setAffiliateOptions((data as any[]) ?? []);
  };

  // The affiliate that will actually be credited: the explicit choice on the
  // invoice, or the customer's own referrer (Tier 1) when nothing is chosen.
  const loadEffectiveAffiliate = async (invoiceId: string) => {
    const { data } = await supabase.rpc('invoice_effective_affiliate', { p_invoice_id: invoiceId });
    setEffAffiliate(data ?? null);
  };

  const changeInvoiceAffiliate = async (affiliateId: string | null) => {
    if (!detail) return;
    setAffiliateBusy(true); setAffiliateErr(null);
    const { error } = await supabase.rpc('set_invoice_affiliate', { p_invoice_id: detail.id, p_affiliate_id: affiliateId });
    setAffiliateBusy(false);
    if (error) { setAffiliateErr(error.message); return; }
    noteLocalChangeRef.current([detail.id]);
    await loadEffectiveAffiliate(detail.id);
    const { data: invRow } = await supabase.from('invoices').select('*').eq('id', detail.id).single();
    if (invRow) await openDetail(invRow as Invoice);
    void refreshList({ afterSave: 'The affiliate was saved', changed: [detail.id] });
  };

  // Every detail load takes a ticket. A slower, older load that finishes after
  // a newer one must not write its results over the top, and must not reopen an
  // invoice the user has already navigated away from.
  const detailLoadSeq = useRef(0);
  const detailIdRef = useRef<string | null>(null);
  // Closing the invoice forgets it: a live signal about it, or a slow open
  // still in flight, must not bring it back.
  useEffect(() => {
    if (detail) return;
    detailIdRef.current = null; detailLoadSeq.current++;
    detailDataForRef.current = null; setDetailLoadedFor(null); setDetailReadsOut([]);
    setDetailStale(false); setDetailUpdatedNote(null); setDetailReloadError(null);
  }, [detail]);
  /**
   * Reload the invoice that is open, by its own id.
   *
   * A refund or cancellation changes status, paid_amount, refunds, payments
   * and benefits. refreshList() refreshes the LIST, but `detail` still holds the
   * row as it was when the invoice was opened, so the screen went on saying
   * "Paid · net S$15 · refunded S$0" after a S$15 refund had been recorded.
   * Nothing was wrong with the money; the screen was reading a stale copy.
   *
   * Throws on failure so the caller can say the action was saved and offer a
   * read-only retry, rather than presenting stale figures as current.
   */
  const refreshDetail = useCallback(async (invoiceId: string) => {
    // Only the invoice that is open is reloaded: never one the user has since
    // closed or navigated away from.
    if (detailIdRef.current !== invoiceId) return;
    // The copies wait from here, not only once openDetail has the new row.
    const { data, error } = await holdCopiesDuring(invoiceId, supabase.from('invoices')
      .select('*').eq('id', invoiceId).is('deleted_at', null).maybeSingle());
    if (error) throw error;
    if (!data) throw new Error('The invoice could not be read back.');
    if (detailIdRef.current !== invoiceId) return;
    await openDetail(data as Invoice);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  /** The payment form, empty; without an id nothing can be recorded from it (only readyPayment gives one). */
  const emptyPayment = (amount = 0, requestId: string | null = null) => {
    // No method is chosen for the operator. Defaulting to the first method, or
    // to whatever the previous customer used, is how the wrong one gets
    // recorded without anyone noticing.
    programmaticPayRef.current = true; payTouchedRef.current = false;
    setPaymentRequestId(requestId);
    setPayLines([{ payment_method_id: '', amount }]);
  };
  /**
   * The figures are read: a payment can be typed. The server knows a repeated
   * payment by its id only, so a payment that went out keeps its id until it is
   * known to be recorded: by the server's answer, or because the invoice now
   * read has a payment more from the same person. Typed again before that, it
   * is found and not written a second time (26 Dec 2026).
   */
  const readyPayment = (invoiceId: string, payments: InvoicePayment[], outstanding: number) => {
    const sent = paySentRef.current;
    const unknown = sent?.invoiceId === invoiceId && !payments.some(p => p.received_by === sent.by && !sent.seen.includes(p.id));
    emptyPayment(Math.max(outstanding, 0), unknown ? sent.requestId : crypto.randomUUID());
  };

  const openDetail = async (inv: Invoice) => {
    const seq = ++detailLoadSeq.current;
    detailIdRef.current = inv.id;
    // The copy buttons and Correct / Edit Invoice wait for this load to finish
    // (detailLoadedFor), from its very first read — on a reload of the open
    // invoice too (Record Payment, an FOC change, a change from another tab):
    // the screen is out of date from here, and a copy made before the new row,
    // its payments, items and Bill To are all back would show the invoice as it
    // was, or mix the two. A reload keeps its own rows on screen meanwhile;
    // another invoice's rows go once its row is in (below).
    setDetailLoadedFor(null); setPaymentRequestId(null);
    const superseded = () => seq !== detailLoadSeq.current;
    // The list row is the page's narrow shape (324): enough to show, not
    // enough to correct from — it carries no notes, manual discount, voucher
    // or instalment fields, and openEdit restores all of those from `detail`.
    // Open from the full row, so nothing the form restores is silently blank.
    const { data: fullRow } = await supabase.from('invoices').select('*').eq('id', inv.id).maybeSingle();
    if (superseded()) return;
    if (fullRow) inv = fullRow as Invoice;
    setDetail(inv); setDetailFinancial(null); setDetailUsedValue(null);
    // Still not ready (set above, before the first read): `detail` is the new
    // row from here; another invoice's rows and typed payment go at once.
    if (detailDataForRef.current !== inv.id) {
      detailDataForRef.current = null;
      setDetailItems([]); setDetailPayments([]); setDetailRefunds(null); setDetailPromoItems([]); setDetailSelections([]);
      setDetailServiceStaff([]); setDetailExchange(null); setDetailRevisions([]);
      emptyPayment();
    }
    setDetailStale(false); setDetailUpdatedNote(null); setDetailReloadError(null);
    setDetailNames(null);
    const namesLoaded = supabase.rpc('invoice_display_names', { p_invoice_id: inv.id })
      .then(({ data }) => { if (!superseded()) setDetailNames(data ?? null); });
    // 399: its goods: collected, to collect, handed over early. A part payment
    // asks what the customer took from these, so they are read before it can
    // be recorded (paymentBlocker). Before 399 is in the database there is
    // nothing to read and nothing to ask.
    setDetailGoods(null); setDetailGoodsErr(null); setGoodsUnavailable(false);
    setHandoverAnswer(null); setHandoverPick(emptyPick()); setGoodsModal(null); setGoodsNote(null);
    const goodsLoaded = supabase.rpc('invoice_goods_status', { p_invoice_id: inv.id })
      .then(({ data, error }) => {
        if (superseded()) return;
        if (!error) { setDetailGoods(goodsFromRpc(data)); return; }
        if ((error as any).code === 'PGRST202' || /Could not find the function/i.test(error.message)) setGoodsUnavailable(true);
        else setDetailGoodsErr(`The goods on this invoice could not be read (${error.message}). Reload the invoice before recording a part payment.`);
      });
    void loadAffiliateOptions();
    void loadEffectiveAffiliate(inv.id);
    setSendErr(null); setSendNote(null); setCreditNote(null); setEmailRetry(null);
    setRevisions([]);
    supabase.rpc('invoice_revision_history', { p_invoice_id: inv.id })
      .then(({ data }) => { if (!superseded()) setRevisions((data as any[]) ?? []); });
    setBillToSource('-');
    // Printed in Bill To, so a slow answer for the invoice before is ignored.
    const billToLoaded = supabase.rpc('invoice_bill_to_source', { p_invoice_id: inv.id })
      .then(({ data }) => { if (!superseded()) setBillToSource((data as string) || '-'); });
    // 417 (AFTER-14): the invoice's refund or cancellation request, waiting or
    // last. Without 417 in the database there is nothing to read, and the
    // invoice shows no banner, as before.
    setDetailRequest((r: any) => (r?.invoice_id === inv.id ? r : null));
    supabase.rpc('invoice_request_status', { p_invoice_id: inv.id })
      .then(({ data, error }) => { if (!superseded()) setDetailRequest(error ? null : (data ?? null)); });
    void ensureCustomers([inv.customer_id]);
    if (warehouses.length === 0) {
      supabase.from('warehouses').select('id,name').is('deleted_at', null).order('name')
        .then(({ data }) => setWarehouses((data as any[]) ?? []));
    }
    // The wallet Record Payment offers. A wallet loaded for a different customer
    // is dropped at once, and a slow answer for the invoice opened before this
    // one is ignored, so one customer's credit is never offered on another's
    // invoice. (Printing and sending read the balance afresh: creditBalanceNow.)
    setPayWallet((prev: any) => (prev?.customer_id && prev.customer_id === inv.customer_id ? prev : null));
    if (inv.customer_id) {
      supabase.rpc('customer_credit_balances', { p_customer_id: inv.customer_id })
        .then(({ data }) => { if (!superseded()) setPayWallet(data ?? null); });
    }
    // 443: the same care for what each wallet method can pay of this invoice
    // (read again with the invoice, so after each payment): figures read for
    // this invoice when it had another customer (Edit Invoice, here or in
    // another tab) are dropped at once, as the wallet is. Without 443 the read
    // answers with an error and the page shows what it showed before.
    setPayAvail(prev => (prev?.invoice_id === inv.id && prev?.customer_id === inv.customer_id ? prev : null));
    if (inv.customer_id) {
      supabase.rpc('invoice_wallet_availability', { p_invoice_id: inv.id })
        .then(({ data, error }) => { if (!superseded()) setPayAvail(error ? null : ((data as WalletAvailability) ?? null)); });
    }
    // 476 (answer E): who receives a package's credit when it is not the
    // invoice's customer (a 'keep' change left its benefits with the buyer),
    // with the same care: an answer for this invoice's earlier customer is
    // dropped at once. Read only while Record Payment can show; without 476
    // the read answers with an error and no note shows.
    setPayReceivers(prev => (prev?.invoice_id === inv.id && prev?.customer_id === inv.customer_id ? prev : null));
    if (inv.customer_id && !['paid', 'cancelled', 'refunded', 'completed_foc'].includes(inv.status)) {
      supabase.rpc('invoice_credit_receivers', { p_invoice_id: inv.id })
        .then(({ data, error }) => { if (!superseded()) setPayReceivers(error ? null : ((data as CreditReceivers) ?? null)); });
    }
    // And the sources of its wallet payments (CREDIT-SPLIT-13), which the
    // copies print beside each one, so the copies wait for them (below): a
    // payment just recorded or corrected is never printed without its source.
    // A failed read (or a server before 443) prints the method's own name and
    // never holds the copies.
    const sourcesLoaded = supabase.rpc('invoice_payment_credit_sources', { p_invoice_id: inv.id })
      .then(({ data, error }) => { if (!superseded()) setPaySources(error ? {} : ((data as Record<string, string[]>) ?? {})); },
        () => { if (!superseded()) setPaySources({}); });
    setDetailEvent(null); setEventTagErr(null);
    const [items, pays, svc, financial, evt, refunds] = await Promise.all([
      supabase.from('invoice_items').select('*').eq('invoice_id', inv.id),
      supabase.from('invoice_payments').select('*').eq('invoice_id', inv.id),
      supabase.from('invoice_service_staff').select('staff_id').eq('invoice_id', inv.id),
      supabase.rpc('invoice_financial_position', { p_invoice_id: inv.id }),
      // Which event this is a sale of, and the people on its tickets (370).
      supabase.rpc('invoice_event_guests', { p_invoice_id: inv.id }),
      // Its refunds: which went back into the wallet, under the wallet
      // credit's line on the copies and the screen (13 Nov 2026).
      supabase.from('invoice_refunds').select('id,payment_id,amount,credit_returned,created_at,reason').eq('invoice_id', inv.id),
    ]);
    if (superseded()) return;
    setDetailEvent(evt.error ? null : (evt.data ?? null));
    const its = (items.data as InvoiceItem[]) ?? [];
    setDetailItems(its);
    setDetailPayments((pays.data as InvoicePayment[]) ?? []);
    setDetailRefunds(refunds.error ? null : ((refunds.data as WalletRefundLike[] | null) ?? []));
    setDetailServiceStaff(((svc.data as any[]) ?? []).map(r => r.staff_id));
    // Promotion contents: fixed items of the promotions on this invoice + this invoice's chosen selections.
    const promoIds = its.filter(i => i.line_kind === 'promotion' && (i as any).promotion_id).map(i => (i as any).promotion_id);
    const itemIds = its.map(i => i.id);
    // The vouchers this invoice was given (on its lines or the whole
    // invoice), whatever their state now, so a retired one still names its
    // line and a correction restores it under its category.
    const voucherIds = Array.from(new Set([...its.map(i => i.line_voucher_id), (inv as any).discount_voucher_id]
      .filter(Boolean) as string[]));
    const [pi, sel, usedVouchers] = await Promise.all([
      promoIds.length ? supabase.from('promotion_items').select('*').in('promotion_id', promoIds) : Promise.resolve({ data: [] } as any),
      itemIds.length ? supabase.from('invoice_promotion_selections').select('*').in('invoice_item_id', itemIds) : Promise.resolve({ data: [] } as any),
      voucherIds.length ? supabase.from('vouchers').select('*').in('id', voucherIds) : Promise.resolve({ data: [] } as any),
    ]);
    // A newer open owns the screen from here: nothing below is this invoice's to set.
    if (superseded()) return;
    const used = ((usedVouchers?.data as Voucher[] | null) ?? []);
    if (used.length) setSavedVouchers(prev => ({ ...prev, ...Object.fromEntries(used.map(v => [v.id, v])) }));
    setDetailPromoItems((pi.data as any[]) ?? []);
    setDetailSelections((sel.data as any[]) ?? []);
    // Phase 13 — exchange context + revision history.
    if ((inv as any).is_exchange) {
      const { data: exd } = await supabase.rpc('exchange_invoice_details', { p_invoice_id: inv.id });
      if (superseded()) return;
      setDetailExchange(exd ?? null);
    } else setDetailExchange(null);
    const { data: revs } = await supabase.from('invoice_revisions')
      .select('id, invoice_id, revision_no, edited_by, edit_reason, edited_at')
      .eq('invoice_id', inv.id).order('revision_no', { ascending: false });
    if (superseded()) return;
    setDetailRevisions((revs as InvoiceRevision[]) ?? []);
    setDetailFinancial(financial.data);
    // 409: money still held on a cancelled invoice is only owed back in full
    // when its customer had nothing from it; the cancellation's own plan says
    // what was used. Read before "Record refund paid" is offered.
    if (financial.data?.status === 'cancelled' && Number(financial.data?.refund_due ?? 0) > 0.005) {
      supabase.rpc('invoice_action_plan', { p_invoice_id: inv.id, p_action: 'cancel', p_lines: [] })
        .then(({ data, error }) => {
          if (superseded()) return;
          // Unreadable: offered, and the database refuses it if anything was used.
          setDetailUsedValue(error ? [] : usedValueCodes(data as any));
        });
    } else setDetailUsedValue([]);
    readyPayment(inv.id, (pays.data as InvoicePayment[]) ?? [], Number(financial.data?.outstanding ?? 0));
    setPayQr(null);
    setPayInstalment({
      instalment_category: (inv as any).instalment_category ?? '',
      instalment_method_id: (inv as any).instalment_method_id ?? '',
      instalment_months: (inv as any).instalment_months ?? '',
    });
    setPayErr(null); setPayOutcome(null); setPayDate(singaporeToday());
    // Everything the printed and sent copies read is in: they may be made now.
    await Promise.all([namesLoaded, billToLoaded, goodsLoaded, sourcesLoaded]).catch(() => { /* the copy falls back to the page's own names */ });
    if (superseded()) return;
    detailDataForRef.current = inv.id; setDetailLoadedFor(inv.id);
  };

  const payTotal = useMemo(() => payLines.reduce((s, p) => s + (p.amount || 0), 0), [payLines]);

  // PayNow, GrabPay and Atome show a QR for the customer to scan (Owner, 6 Oct
  // 2026): this invoice's store's, or another store's when it has none.
  const storeQrFor = (methodId: string | undefined) =>
    methodId ? paymentQrFor(methods.find(m => m.id === methodId), detail?.store_id, stores) : null;
  /** Staff picked a method on a line: a QR method shows its code straight away. */
  const showPayQr = (line: number, methodId: string, instalment: boolean) => {
    if (detail && storeQrFor(methodId)?.image) setPayQr({ invoiceId: detail.id, line, methodId, instalment });
  };
  // A QR belongs to the invoice it was opened on.
  useEffect(() => { setPayQr(null); }, [detail?.id]);
  const payQrButtonRef = (line: number, instalment: boolean) => (el: HTMLButtonElement | null) => {
    const k = `${line}:${instalment}`;
    if (el) payQrButtons.current.set(k, el); else payQrButtons.current.delete(k);
  };
  /** Where focus goes when the QR closes: its line's Show QR, else that line's method picker. */
  const payQrReturnFocus = (line: number, instalment: boolean) =>
    payQrButtons.current.get(`${line}:${instalment}`)
      ?? payLineRows.current[line]?.querySelector<HTMLElement>('.invoice-search-select > button');

  // Phase 12 — close a fully-FOC invoice with no payment.
  useEffect(() => {
    const review = searchParams.get('review');
    if (!review) return;
    let alive = true;
    supabase.from('invoices').select('*').eq('id', review).single().then(({ data, error }) => {
      if (!alive) return;
      if (error) { setPayErr(error.message); return; }
      void openDetail(data as Invoice);
      const next = new URLSearchParams(searchParams); next.delete('review'); setSearchParams(next, { replace: true });
    });
    return () => { alive = false; };
  }, [searchParams]);

  const handleConfirmFoc = async () => {
    if (!detail) return;
    setConfirmFocOpen(false);
    setFocBusy(true); setFocErr(null);
    const invoiceId = detail.id;
    const { data, error } = await supabase.rpc('confirm_foc_invoice', { p_invoice_id: invoiceId, p_note: null });
    setFocBusy(false);
    if (error) { setFocErr(error.message); return; }
    noteLocalChangeRef.current([invoiceId]);
    const res = data as any;
    if (res && res.review_required) {
      // CREATE-19 (e): the lines were repriced. Show the invoice as it is now
      // before saying so, not the figures from before.
      try { await refreshDetail(invoiceId); } catch { /* the message below still stands */ }
      if (detailIdRef.current === invoiceId) {
        setFocErr('Prices changed since this invoice was created. Check the repriced invoice with the customer, then confirm again.');
      }
      void refreshList({ changed: [invoiceId] }); return;
    }
    setDetail(null); void refreshList({ afterSave: 'The FOC invoice was confirmed', changed: [invoiceId] });
  };

  const handleApplyLineFoc = async () => {
    if (!focLine) return;
    if (!focReasonId && !focNote.trim()) { setFocErr('A FOC reason is required.'); return; }
    setFocBusy(true); setFocErr(null);
    const { error } = await supabase.rpc('apply_line_foc', {
      p_invoice_item_id: focLine.id, p_foc_quantity: focQty,
      p_reason_id: focReasonId || null, p_reason_text: focNote.trim() || null,
    });
    setFocBusy(false);
    if (error) { setFocErr(error.message); return; }
    if (detail) noteLocalChangeRef.current([detail.id]);
    setFocLine(null);
    if (detail) { const { data: invRow } = await supabase.from('invoices').select('*').eq('id', detail.id).single(); if (invRow) await openDetail(invRow as Invoice); }
    void refreshList({ afterSave: 'The FOC line was saved', changed: detail ? [detail.id] : [] });
  };

  // CREATE-19 (f): an optional reason, kept with the change (p_reason).
  const handleRemoveLineFoc = async (itemId: string, reason: string) => {
    setFocBusy(true); setFocErr(null);
    const { error } = await supabase.rpc('remove_line_foc', { p_invoice_item_id: itemId, p_reason: reason.trim() || null });
    setFocBusy(false);
    if (error) { setFocErr(error.message); return; }
    setRemoveFocLine(null); setRemoveFocReason('');
    if (detail) { noteLocalChangeRef.current([detail.id]); await openDetail(detail); }
    void refreshList({ afterSave: 'The FOC was removed', changed: detail ? [detail.id] : [] });
  };

  /* Why Record Payment is or is not available. Returned as a sentence so the
   * reason can be shown rather than left to a disabled button. The server
   * checks all of this again; this only stops an avoidable round trip. */
  const paymentBlocker = (): string | null => {
    if (!detail) return 'No invoice open.';
    if (payBusy) return 'A payment is already being recorded.';
    if (!paymentRequestId) return payOutcome ? 'Reopen the invoice before recording another payment.' : 'Reading the invoice…';
    const filled = payLines.filter(p => p.amount > 0 || p.payment_method_id);
    if (filled.length === 0) return 'Add at least one payment.';
    // A row with money in it and no method is a mistake, not a row to skip.
    if (filled.some(p => p.amount > 0 && !p.payment_method_id)) return 'Choose a payment method for every amount entered.';
    // An instalment is a label on money that has arrived, so its line needs an
    // amount exactly like every other method.
    const isInstalment = (p: typeof payLines[number]) => p.payment_method_id === INSTALMENT_METHOD;
    if (filled.some(p => p.payment_method_id && !(p.amount > 0))) {
      return 'Enter an amount for every selected payment method.';
    }
    if (filled.some(p => !Number.isFinite(p.amount) || p.amount <= 0)) {
      return 'Amounts must be positive.';
    }
    // 416 rule 4 (CREATE-9): 99.995 is refused, never rounded to 100.00.
    if (filled.some(p => !hasAtMostTwoDecimals(p.amount))) return TWO_DECIMALS_MESSAGE;
    const badPortion = filled.map((p, i) => isInstalment(p)
      ? portionProblem(p.instalment, p.amount || 0) : null).find(Boolean);
    if (badPortion) return badPortion;
    const instalmentError = validateInstalment(payInstalment);
    if (instalmentError) return instalmentError;
    if (!payDate) return 'Choose the date this payment was received.';
    if (payDate > singaporeToday()) return 'A payment cannot be dated in the future.';
    // 399: a part payment on an invoice with goods to collect is saved only
    // with an answer: "Nothing taken" or the items taken now (the Owner, 6 Oct
    // 2026). The goods must have been read to ask.
    const outstanding = Number(detailFinancial?.outstanding ?? 0);
    if (!goodsUnavailable && payTotal > 0 && payTotal < outstanding - 0.005
        && ['draft', 'unpaid', 'partially_paid'].includes(detail.status)) {
      if (detailGoodsErr) return detailGoodsErr;
      if (!detailGoods) return 'Reading the goods on this invoice…';
    }
    if (needsHandoverAnswer(detailGoods, payTotal, outstanding)) {
      const problem = handoverProblem(detailGoods, handoverAnswer, handoverPick);
      if (problem) return problem;
    }
    return null;
  };
  const payBlockedReason = paymentBlocker();
  /** 399: whether this payment is a part payment that asks what the customer took. */
  const askGoods = needsHandoverAnswer(detailGoods, payTotal, Number(detailFinancial?.outstanding ?? 0));

  const handlePay = async () => {
    if (!detail) return;
    const blocked = paymentBlocker();
    if (blocked) { setPayErr(blocked); return; }
    // An instalment line is a receipt like any other, recorded under the real
    // method the money came through. The duration is a label, stamped on the
    // invoice afterwards; no arrangement to collect anything later is written.
    const lineErrors: Record<number, string> = {};
    payLines.forEach((p, i) => {
      if (p.payment_method_id !== INSTALMENT_METHOD) return;
      const problem = portionProblem(p.instalment, p.amount || 0);
      if (problem) lineErrors[i] = problem;
    });
    setPayLineErrors(lineErrors);
    if (Object.keys(lineErrors).length > 0) {
      setPayErr('Check the instalment details below.');
      return;
    }

    const receipts: any[] = [];
    // The instalment label to stamp on the invoice once the money is recorded.
    // The last instalment line wins: the invoice carries one set of terms.
    let instalmentLabel: { method_id: string; months: number } | null = null;
    // Every receipt carries a key that is stable for this request, so a retry
    // finds what it already wrote instead of writing again.
    payLines.forEach((p, i) => {
      if (!p.payment_method_id || !(p.amount > 0)) return;
      if (p.payment_method_id === INSTALMENT_METHOD) {
        const inst = p.instalment!;
        // Money goes in under the REAL method, never "Instalment".
        receipts.push({ key: `line-${i}`, payment_method_id: inst.method_id,
                        amount: p.amount, payment_date: payDate || undefined });
        instalmentLabel = { method_id: inst.method_id, months: Number(inst.months) };
        return;
      }
      receipts.push({ key: `line-${i}`, payment_method_id: p.payment_method_id,
                      amount: p.amount, payment_date: payDate || undefined });
    });
    if (receipts.length === 0) {
      setPayErr('Choose a payment method and an amount.');
      return;
    }

    setPayBusy(true); setPayErr(null); setPayOutcome(null);
    const invoiceId = detail.id;
    // 399: the goods the customer took with a part payment are saved with it,
    // in the same transaction ("Nothing taken" is an answer too).
    const handover = askGoods && detailGoods ? handoverPayload(detailGoods, handoverAnswer, handoverPick) : null;
    // The money goes in first. The instalment label is stamped afterwards, so a
    // failed payment can never leave terms behind for money that was not taken.
    paySentRef.current = { invoiceId, requestId: paymentRequestId!, by: profile?.id, seen: detailPayments.map(p => p.id) };
    const { data, error } = await supabase.rpc('record_invoice_settlement', {
      p_invoice_id: invoiceId,
      p_payload: { receipts, arrangements: [], ...(handover ? { handover } : {}) },
      p_request_id: paymentRequestId,
    });
    setPayBusy(false);
    if (error) {
      // Refused, or the answer was lost: the entered values stay, and the
      // request id stays the same so a retry cannot double-charge.
      setPayErr(error.message);
      return;
    }
    // Recorded: the typed payment goes now, and nothing more can be recorded on
    // this invoice until it has been read again. What was being read before is
    // out: it may not know this payment yet.
    paySentRef.current = null;
    if (detailIdRef.current === invoiceId) { detailLoadSeq.current++; emptyPayment(); }
    // Terms for money that has actually been recorded. If this stamp fails the
    // payment still stands — the invoice simply shows no instalment terms, which
    // an edit can put right; it is not worth failing a taken payment over.
    if (instalmentLabel) {
      const label = instalmentLabel as { method_id: string; months: number };
      const { error: labelError } = await supabase.rpc('set_invoice_instalment_label', {
        p_invoice_id: invoiceId, p_method_id: label.method_id, p_months: label.months,
      });
      if (labelError) setPayErr(`The payment was recorded. The instalment terms were not: ${labelError.message}`);
    }
    // record_invoice_settlement either records the payment or refuses it; it
    // never comes back asking for a price review (CREATE-18), so there is no
    // review step here.
    const res: any = data;
    // Recorded. From here a failure is a DISPLAY failure, never a reason to pay
    // again, so it is reported as exactly that.
    noteLocalChangeRef.current([invoiceId]);
    // The payment is in but not yet on screen: no copy until it is.
    const { data: invRow, error: refreshError } = await holdCopiesDuring(invoiceId,
      supabase.from('invoices').select('*').eq('id', invoiceId).single());
    if (refreshError || !invRow) {
      setPayOutcome('The payment was recorded. This invoice could not be reloaded just now — reopen it from the list to see its updated status. Do not record the payment again.');
      void refreshList({ afterSave: 'The payment was recorded', changed: [invoiceId] });
      return;
    }
    await openDetail(invRow as Invoice);
    const taken = (res?.handover?.items ?? []) as { name: string; quantity: number }[];
    // 547: and the special, consignment and rental items recorded with it.
    const takenSpecial = (res?.handover?.specials ?? []) as { name: string; quantity: number; how: string }[];
    if ((taken.length > 0 || takenSpecial.length > 0) && detailIdRef.current === invoiceId) {
      setGoodsNote([taken.length ? `Handed over with this payment: ${taken.map(i => `${i.name} × ${i.quantity}`).join(', ')}.` : '',
                    takenSpecial.length ? `Recorded with this payment: ${takenSpecial.map(i => `${i.name} × ${i.quantity} ${i.how === 'delivered' ? 'delivered' : 'collected'}`).join(', ')}; it waits for an Owner or Manager to release it on Special & Rentals.` : '']
        .filter(Boolean).join(' '));
    }
    void refreshList({ afterSave: 'The payment was recorded', changed: [invoiceId] });
  };

  /** 399: a hand-over or a return was recorded: reload the invoice and the list. */
  const goodsDone = async (message: string) => {
    const id = detail?.id;
    setGoodsModal(null);
    if (!id) return;
    noteLocalChangeRef.current([id]);
    try { await refreshDetail(id); } catch { /* the note below still says it was saved */ }
    if (detailIdRef.current === id) setGoodsNote(message);
    void refreshList({ afterSave: message, changed: [id] });
  };

  // 417 (the Owner, 9 Oct 2026, Q4 = A): any member of staff of the store may
  // delete a draft or unpaid invoice, with a short reason kept in the
  // history. The server says why when it refuses (paid, FOC, goods out).
  // A top-up or an exchange is undone with Refund / Cancel. The list's rows
  // do not say which invoices those are, so the invoice is read first, and
  // Delete stays off until it is.
  const askDelete = async (inv: Invoice) => {
    deleteForRef.current = inv.id;
    setDeleteFor(inv); setDeleteReason(''); setDeleteErr(null); setDeleteCheck('checking');
    const { data, error } = await supabase.from('invoices').select('is_topup,is_exchange').eq('id', inv.id).maybeSingle();
    if (!mountedRef.current || deleteForRef.current !== inv.id) return;
    if (error || !data) {
      setDeleteCheck('blocked');
      setDeleteErr('This invoice could not be checked. Close this and try again.');
      return;
    }
    if ((data as any).is_topup || (data as any).is_exchange) {
      setDeleteCheck('blocked');
      setDeleteErr('Top-up and exchange invoices are undone with Refund / Cancel, not deleted.');
      return;
    }
    setDeleteCheck('ok');
  };
  const closeDelete = () => { deleteForRef.current = null; setDeleteFor(null); };
  const handleDelete = async () => {
    const inv = deleteFor;
    if (!inv || deleteBusy || deleteCheck !== 'ok') return;
    const reason = deleteReason.trim();
    if (!reason) { setDeleteErr('Give a short reason for deleting this invoice. It is kept in the history.'); return; }
    setDeleteBusy(true); setDeleteErr(null);
    const { error } = await supabase.rpc('delete_invoice', { p_invoice_id: inv.id, p_reason: reason });
    setDeleteBusy(false);
    if (error) { setDeleteErr(error.message); return; }
    closeDelete(); setDeleteReason('');
    noteLocalChangeRef.current([inv.id]);
    void refreshList({ afterSave: 'The invoice was deleted', changed: [inv.id] });
  };

  // Refund and cancellation requests go through the guided Refund / Cancel
  // for every role (409); the retired request_invoice_action moved the
  // invoice itself to "Refund requested" and could never be approved.

  const canExport = isOwnerOrManager(profile?.role);
  const serviceStaffOptions = useMemo(() => profiles.filter(p => SERVICE_STAFF_ROLES.includes(p.role)), [profiles]);
  // 562: someone on the invoice being corrected who could not be chosen for a new one: their login is off, or
  // their role has changed. The form sends everyone ticked, so without a chip they could not be unticked.
  const servedByFormer = useMemo(() => (profiles.length ? cSavedStaff : []).filter(s => !serviceStaffOptions.some(p => p.id === s.id)).map(s => {
    const now = profiles.find(p => p.id === s.id);
    return { ...s, note: now ? ` (now ${ROLE_LABELS[now.role]})` : ' (former staff)' };
  }), [cSavedStaff, serviceStaffOptions, profiles]);
  const formerTakenOff = servedByFormer.filter(s => !cServiceStaff.includes(s.id));
  const effectiveStore = isStaff
    ? (staffMustChooseStore ? cStore : (cStore || assignedStoreId || myStores[0]?.store_id || ''))
    : cStore;

  // Multi-customer split: offered when a Credit Package OR Premium Bundle is
  // the sole line (never in edit mode). The panel + RPC are authoritative.
  const creditPkgLineId = (cLines.find(l => l.kind === 'credit_package' && l.credit_package_id)?.credit_package_id) ?? '';
  const bundleLineId = (cLines.find(l => l.kind === 'premium_bundle' && l.premium_bundle_id)?.premium_bundle_id) ?? '';
  const splitKind: 'credit_package' | 'premium_bundle' | null = creditPkgLineId ? 'credit_package' : (bundleLineId ? 'premium_bundle' : null);
  const splitLineId = creditPkgLineId || bundleLineId;
  const splitOnly = cLines.length === 1
    && ((splitKind === 'credit_package' && !!cLines[0].credit_package_id)
        || (splitKind === 'premium_bundle' && !!cLines[0].premium_bundle_id));
  useEffect(() => { if (!splitLineId || editingInvoiceId) setSplitMode(false); }, [splitLineId, editingInvoiceId]);
  const handleSplitCreated = (result: any) => {
    setCreateOpen(false); setSplitMode(false); resetCreate();
    setEditingInvoiceId(null); setEditingPaid(false);
    const made = (result?.invoices ?? []) as any[];
    noteLocalChangeRef.current(made.map(iv => iv.id).filter(Boolean));
    setSplitSummary({ package_name: result?.package_name ?? result?.bundle_name ?? 'Split', invoices: made });
    void ensureCustomers(made.map(iv => iv.customer_id));
    void refreshList({ afterSave: 'The split invoices were created', changed: made.map(iv => iv.id).filter(Boolean) });
  };

  // A request per keystroke would be one per letter of a customer's name.
  useEffect(() => {
    const t = setTimeout(() => setDebouncedSearch(invSearch), 300);
    return () => clearTimeout(t);
  }, [invSearch]);

  const listQuery = useMemo(() => ({
    search: debouncedSearch,
    status: statusFilter,
    dateMode: dateFilter,
    dateFrom, dateTo,
    storeId: '',
    sortField, sortDir,
  }), [debouncedSearch, statusFilter, dateFilter, dateFrom, dateTo, sortField, sortDir]);

  /** Pull one customer into the local cache so the selector and the invoice
   *  can show their name immediately, without refetching the whole table. */
  const refreshCustomer = useCallback(async (id: string) => {
    const { data } = await supabase.from('customers')
      .select('id, full_name, phone, email, referred_by, date_of_birth').eq('id', id).maybeSingle();
    if (!data) return;
    setCustomerById(cur => ({ ...cur, [id]: data }));
  }, []);

  /** Payment methods for a set of invoices, in batches — one request per page
   *  of rows, never one per row. Merged rather than replaced so an export can
   *  add to what the page already resolved. Each request stamps the invoices
   *  it is about to label; a slower, older response may not write a label a
   *  newer request has since claimed. */
  // The event each listed invoice is a sale of (370).
  const loadEventsFor = useCallback(async (ids: string[]) => {
    const wanted = ids.filter(Boolean);
    if (wanted.length === 0) return;
    const { data, error } = await supabase.rpc('invoice_events', { p_invoice_ids: wanted });
    if (error || !mountedRef.current) return;
    const out: Record<string, string> = Object.fromEntries(wanted.map(id => [id, '']));
    for (const r of ((data as any[]) ?? [])) out[r.invoice_id] = r.event_name ?? '';
    setEventByInvoice(prev => ({ ...prev, ...out }));
  }, []);

  // 399: which listed unpaid or part-paid invoices have goods out with the
  // customer ("Goods out"), and how many. A failure leaves the badges off.
  const loadGoodsOutFor = useCallback(async (ids: string[]) => {
    const wanted = ids.filter(Boolean);
    if (wanted.length === 0) return;
    const { data, error } = await supabase.rpc('invoice_list_goods_out', { p_invoice_ids: wanted });
    if (error || !mountedRef.current) return;
    const out: Record<string, number> = Object.fromEntries(wanted.map(id => [id, 0]));
    for (const r of ((data as any[]) ?? [])) out[r.invoice_id] = Number(r.quantity ?? 0);
    setGoodsOutByInvoice(prev => ({ ...prev, ...out }));
  }, []);

  // The phones of a page's customers, read by id each time the page loads, so
  // a number changed elsewhere shows on the next refresh. A failure leaves the
  // names without a phone, as before.
  const loadPhonesFor = useCallback(async (ids: (string | null | undefined)[]) => {
    const wanted = Array.from(new Set(ids.filter(Boolean) as string[]));
    if (wanted.length === 0) return;
    const found: Record<string, string | null> = {};
    for (let i = 0; i < wanted.length; i += 200) {
      const slice = wanted.slice(i, i + 200);
      const { data, error } = await supabase.from('customers').select('id, phone').in('id', slice);
      if (error) { console.warn(`Customer phones not read for ${slice.length} customer(s): ${error.message}`); continue; }
      for (const c of (data as any[]) ?? []) found[c.id] = c.phone ?? null;
    }
    if (!mountedRef.current || Object.keys(found).length === 0) return;
    setPhoneById(prev => ({ ...prev, ...found }));
  }, []);

  // AFTER-6: the names come back from the read itself (fetchPaymentMethodNames),
  // and a batch that could not be read leaves its rows as they were, never
  // blank as if they had no payment. The export reads its own (withPaymentLabels).
  const loadPaymentMethodsFor = useCallback(async (ids: string[]) => {
    const missing = ids.filter(Boolean);
    if (missing.length === 0) return;
    const token = labelStamps.current.stamp(missing);
    const { names, failed, error } = await fetchPaymentMethodNames(missing);
    if (failed.length) console.warn(`Payment methods not read for ${failed.length} invoice(s): ${error ?? 'unknown'}`);
    if (!mountedRef.current) return;
    const unread = new Set(failed);
    const current = missing.filter(id => labelStamps.current.accepts(id, token));
    setPayMethodsByInvoice(prev => {
      const next = { ...prev };
      for (const id of current) if (!unread.has(id)) next[id] = names[id] ?? [];
      return next;
    });
    setPayMethodsUnread(prev => {
      const next = new Set(prev);
      for (const id of current) { if (unread.has(id)) next.add(id); else next.delete(id); }
      return next.size === prev.size && current.every(id => next.has(id) === prev.has(id)) ? prev : next;
    });
  }, []);

  /**
   * One page of the list, from the server, for the current query.
   *
   * A foreground load (first open, a filter or page change) shows the empty
   * state while it waits and replaces the rows when it lands. A background
   * refresh (after a save, a realtime event, the Refresh button) keeps the
   * rows it has and only swaps them for the answer; if the answer never
   * comes, the rows stay and the failure is reported beside them.
   * Returns false only when this request failed and was the latest.
   */
  const loadPage = useCallback(async (which: number, opts: { background?: boolean } = {}): Promise<boolean> => {
    const ticket = ++pageRequestRef.current;
    const startedAt = Date.now();
    if (opts.background) setRefreshing(true);
    else { foregroundTicketRef.current = ticket; setPageLoading(true); setPageError(null); }
    try {
      const res = await fetchInvoicePage({ ...listQuery, page: which, pageSize });
      if (ticket !== pageRequestRef.current || !mountedRef.current) return true;   // a newer request won
      lastRefreshStartedRef.current = startedAt;
      // Deleting or filtering can strand the viewer past the end; step back
      // to the last page that exists rather than showing an empty page that
      // looks like "no results". The rows stay until that page arrives.
      const target = pageAfterRefresh(which, res.pages, res.total);
      if (target !== which) { setPage(target); return true; }
      setPageRows(res.rows); setPageTotal(res.total);
      setPageCount(res.pages); setPageSummary(res.summary);
      setPageError(null); setRefreshError(null);
      rememberNames(res.rows as any[]);
      void loadPhonesFor(res.rows.map(r => r.customer_id));
      void loadPaymentMethodsFor(res.rows.map(r => r.id));
      void loadEventsFor(res.rows.map(r => r.id));
      void loadGoodsOutFor(res.rows.filter(r => ['draft', 'unpaid', 'partially_paid'].includes(String(r.status))).map(r => r.id));
      return true;
    } catch (e: any) {
      if (ticket !== pageRequestRef.current || !mountedRef.current) return true;
      const message = e?.message ?? 'The invoice list could not be loaded.';
      if (opts.background && pageRowsRef.current.length > 0) setRefreshError({ message });
      else setPageError(message);
      return false;
    } finally {
      if (mountedRef.current) {
        if (opts.background) setRefreshing(false);
        // Cleared by the newest foreground load whoever answered first; a
        // background refresh that overtook it showed the same page already.
        else if (ticket === foregroundTicketRef.current) setPageLoading(false);
      }
    }
  }, [listQuery, pageSize, loadPaymentMethodsFor, loadPhonesFor, rememberNames]);

  // Any change to what is being asked for goes back to page one.
  useEffect(() => { setPage(1); }, [listQuery, pageSize]);
  // A reversed range is never sent. The list keeps its last good result and
  // the inputs say what is wrong, rather than the server refusing, or worse,
  // the dates being quietly swapped.
  const rangeInvalid = Boolean(dateFrom && dateTo && dateFrom > dateTo);
  useEffect(() => { if (rangeInvalid) return; void loadPage(page); }, [loadPage, page, rangeInvalid]);

  /**
   * Refresh what the list shows: the current page for the current search,
   * filters, sort and page size, with its count, page count, totals and
   * payment labels. The server answers; nothing is patched locally.
   *
   * Every save calls this. Calls that overlap are coalesced — one in flight,
   * at most one queued behind it — and each resolves once the list has been
   * asked again after the call was made. `afterSave` is the sentence to show
   * if the save went through but the list could not be refreshed: the action
   * is done and must not be repeated, only the screen is behind.
   */
  const loadPageRef = useRef(loadPage);
  loadPageRef.current = loadPage;
  const lastRefreshOkRef = useRef(true);
  const refreshQueue = useRef(createRefreshQueue(async () => {
    if (rangeInvalidRef.current) { lastRefreshOkRef.current = true; return; }
    lastRefreshOkRef.current = await loadPageRef.current(pageRef.current, { background: true });
  })).current;
  /**
   * This tab changed these invoices. Called the moment a save succeeds — before
   * the invoice is re-read — so the realtime echo of the save, however early it
   * arrives, is recognised as this tab's own; and the other tabs of this
   * browser are told at once.
   */
  const noteLocalChangeImpl = useCallback((ids: string[]) => {
    const recent = recentChangeRef.current;
    // Noted once per change: a save path notes it at success and again when it
    // asks for the refresh, and the other tabs must hear it once.
    const already = recent.source === 'local' && Date.now() - recent.at < 3000 && ids.every(id => recent.ids.has(id));
    if (already) return;
    recentChangeRef.current = { at: Date.now(), ids: new Set(ids), source: 'local' };
    announceRef.current(ids);
  }, []);
  noteLocalChangeRef.current = noteLocalChangeImpl;
  const refreshList = useCallback(async (opts: { afterSave?: string; changed?: string[] } = {}): Promise<boolean> => {
    if (opts.afterSave) noteLocalChangeImpl(opts.changed ?? []);
    lastRefreshRequestedRef.current = Date.now();
    await refreshQueue.request();
    const ok = lastRefreshOkRef.current;
    if (!ok && opts.afterSave && mountedRef.current) {
      const sentence = opts.afterSave;
      setRefreshError(e => ({ message: e?.message ?? 'The invoice list could not be refreshed.', afterSave: sentence }));
    }
    return ok;
  }, [refreshQueue, noteLocalChangeImpl]);

  /** The invoice being edited was changed elsewhere: keep the entries, ask for a review. */
  // A conflict that has already been reviewed, and then another change arrives,
  // is a new conflict: the review is asked for again. A preview computed before
  // the change no longer describes what the save would do.
  const markEditConflict = () => {
    setEditConflict(c => (c && !c.reviewed) ? c : { reviewed: false, fresh: null, loading: false });
    setCorrectionPreview(null);
  };
  const reviewEditConflict = async () => {
    const id = editingIdRef.current; if (!id) return;
    setEditConflict(c => c && { ...c, loading: true });
    const { data } = await supabase.from('invoices').select('*').eq('id', id).maybeSingle();
    if (data) void ensureCustomers([(data as any).customer_id]);
    setEditConflict(c => c && { ...c, loading: false, fresh: (data as Invoice) ?? null });
  };
  // Reviewed: the save proceeds against the invoice as it is now, and says so.
  const continueAfterReview = () => {
    setEditConflict(c => {
      if (c?.fresh) setExpectedEditCount(Number((c.fresh as any).edit_count ?? 0));
      return c && { ...c, reviewed: true };
    });
    setCorrectionPreview(null); setCErr(null);
  };
  /** Closes the invoice form. Its correction summary goes with it, so the
   *  next Correct or Edit Invoice opens unlocked (CREATE-5). */
  const closeEditor = () => {
    setCreateOpen(false); setEditingInvoiceId(null); setEditingPaid(false); setStockReviewFor(null);
    setCorrectionPreview(null); setCorrectionNotice(null); correctionReviewedRef.current = null;
    setReasonOpen(false); setReasonErr(null);
  };
  const discardAndReopen = async () => {
    const id = editingIdRef.current;
    setCreateOpen(false); setEditingInvoiceId(null); setEditingPaid(false); setStockReviewFor(null);
    setEditConflict(null); setCorrectionPreview(null); setCErr(null); setReasonOpen(false); setReasonErr(null);
    if (!id) return;
    const { data } = await supabase.from('invoices').select('*').eq('id', id).is('deleted_at', null).maybeSingle();
    if (data) void openDetail(data as Invoice);
  };
  const conflictRows = (before: Invoice | null, after: Invoice) => {
    const b: any = before ?? {}; const a: any = after;
    const row = (label: string, x: string, y: string) => ({ label, before: x, after: y, changed: x !== y });
    const affiliate = (i: any) => i.affiliate_id ? 'set' : i.affiliate_selection_explicit ? 'None chosen' : 'none'; // 572
    return [
      row('Status', String(b.status ?? '—'), String(a.status ?? '—')),
      row('Total', money(Number(b.total_amount ?? 0)), money(Number(a.total_amount ?? 0))),
      row('Paid', money(Number(b.paid_amount ?? 0)), money(Number(a.paid_amount ?? 0))),
      row('Customer', b.customer_id ? custName(b.customer_id) : '—', a.customer_id ? custName(a.customer_id) : '—'),
      row('Store', b.store_id ? storeName(b.store_id) : '—', a.store_id ? storeName(a.store_id) : '—'),
      row('Invoice date', b.business_date ?? '—', a.business_date ?? '—'),
      row('Affiliate', affiliate(b), affiliate(a)),
      row('Manual discount', money(Number(b.manual_discount ?? 0)), money(Number(a.manual_discount ?? 0))),
      // Every discount together, the lines' own included.
      row('All discounts', money(Number(b.discount_total ?? 0)), money(Number(a.discount_total ?? 0))),
      row('Internal notes', String(b.notes ?? '—'), String(a.notes ?? '—')),
      row('Printed note', String(b.print_note ?? '—'), String(a.print_note ?? '—')),
      row('Edits', String(b.edit_count ?? 0), String(a.edit_count ?? 0)),
    ];
  };

  /** The open invoice was changed elsewhere: reload it if nothing is being entered, else say so. */
  const noteDetailChanged = () => {
    const id = detailIdRef.current; if (!id) return;
    const busy = payTouchedRef.current || financeActiveRef.current || dialogsOpenRef.current;
    if (busy) { setDetailStale(true); return; }
    refreshDetail(id).then(() => {
      if (mountedRef.current && detailIdRef.current === id) setDetailUpdatedNote('Updated just now — this invoice was changed by another user or tab.');
    }).catch(() => { if (mountedRef.current && detailIdRef.current === id) setDetailStale(true); });
  };
  const reloadStaleDetail = async () => {
    const id = detailIdRef.current; if (!id) return;
    setDetailStale(false); setDetailReloadError(null);
    try { await refreshDetail(id); }
    catch (e: any) { if (detailIdRef.current === id) setDetailReloadError(`This invoice could not be reloaded${e?.message ? ` (${e.message})` : ''}. Try again, or close and reopen it.`); }
  };
  // The payment entry counts as touched once it changes after the invoice was
  // opened. The first run after opening is the reset itself and is skipped.
  useEffect(() => {
    if (programmaticPayRef.current) { programmaticPayRef.current = false; return; }
    payTouchedRef.current = true;
  }, [payLines, payDate, payInstalment]);

  /**
   * Something the list shows may have changed: another user saved, another
   * tab saved, the tab came back, the realtime channel reconnected. The list
   * is asked again — through the same access-checked query — unless a refresh
   * already covers the change. The open invoice and an open edit are told
   * first, so entries are never silently overwritten.
   */
  const handleLiveChange = useCallback((change: LiveChange) => {
    const ids = change.ids;
    // One change reaches this tab more than once: this tab's own save and its
    // realtime echo; another tab's announcement and the realtime event for the
    // same rows. A signal from a different source, about the same invoices,
    // within three seconds of one this tab already knows, is that same change:
    // the open invoice and an open edit were told the first time, and the
    // refresh for it is either pending (the queue covers it) or has landed
    // (the ordinary coverage check below decides). Two signals from the SAME
    // source are two changes and both count.
    const recent = recentChangeRef.current;
    const duplicate = ids.length > 0 && change.source !== recent.source
      && change.at - recent.at < 3000 && ids.every(id => recent.ids.has(id));
    if (!duplicate && ids.length > 0) {
      recentChangeRef.current = { at: change.at, ids: new Set(ids), source: change.source };
      if (createOpenRef.current && editingIdRef.current && ids.includes(editingIdRef.current)) markEditConflict();
      if (detailIdRef.current && ids.includes(detailIdRef.current)) noteDetailChanged();
    }
    if (duplicate && lastRefreshStartedRef.current < recent.at) return;   // its refresh is still on its way
    // A signal whose every announced row equals the row the list already shows
    // is not news, whatever route it came by: the echo of a change already on
    // screen, or the second event of the same transaction. Anything not
    // comparable — a payment-row event, an invoice not on this page — is news.
    if (ids.length > 0 && change.rows && ids.every(id => announcedMatchesShown(change.rows![id], pageRowsRef.current.find(r => r.id === id)) === true)) return;
    if ((change.source === 'realtime' || change.source === 'tab')
        && (refreshCovers(lastRefreshStartedRef.current, change.at) || lastRefreshRequestedRef.current >= change.at)) return;
    if ((change.source === 'visible' || change.source === 'poll') && Date.now() - lastRefreshStartedRef.current < 5000) return;
    void refreshList();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [refreshList]);
  const live = useInvoiceLiveUpdates({ userId: session?.user?.id ?? null, onChange: handleLiveChange });
  announceRef.current = live.announce;
  const liveLabel = live.state === 'live' ? 'Live' : live.state === 'unavailable' ? 'Updates paused' : live.state === 'connecting' ? 'Connecting…' : '';
  const liveTitle = live.state === 'live'
    ? 'Changes made by other staff or in other tabs appear here as they happen.'
    : live.state === 'unavailable'
      ? 'Live updates are not available right now. The list is checked once a minute while this tab is open, and whenever you come back to it.'
      : '';

  /* The database filters, searches, sorts, counts and totals over every
     invoice the user may see; this is the page it returned. The previous
     version downloaded the whole table — plus every payment row and every
     customer, because the search matches those — and did the work here. */
  const sorted = pageRows;

  /** Clicking a column sorts by it; clicking again flips the direction. */
  const sortBy = (field: InvoiceSortField) => {
    if (!isInvoiceSortField(field)) return;
    if (sortField === field) { setSortDir(d => (d === 'asc' ? 'desc' : 'asc')); return; }
    setSortField(field);
    // Dates and money read most usefully newest/largest first; names A-Z.
    setSortDir(field === 'created_at' || field === 'business_date'
      || field === 'total' || field === 'outstanding' ? 'desc' : 'asc');
  };
  const sortIndicator = (field: InvoiceSortField) =>
    sortField === field ? (sortDir === 'asc' ? ' \u25B2' : ' \u25BC') : '';

  // Shared by the printed document and the WhatsApp / email message.
  const KIND_LABEL: Record<string, string> = { product: 'Product', voucher: 'Voucher', promotion: 'Promotion',
    therapy: 'Therapy', credit_package: 'Credit Package', premium_bundle: 'Premium Bundle',
    special_product: 'Special product', rental: 'Rental', treatment: 'Treatment', event_ticket: 'Event ticket',
    late_fee: 'Late fee' };
  // An event ticket's days and people, as the guest list holds them now.
  const ticketDetail = (it: any): { days: string; people: string } | null => {
    if (it.line_kind !== 'event_ticket') return null;
    const saved = ((detailEvent?.lines ?? []) as any[]).find(x => x.invoice_item_id === it.id);
    const listed = (ds: unknown) => ((ds ?? []) as string[]).map(d => shortDay(String(d).slice(0, 10))).join(', ');
    // 561: each person on a Standard ticket has days of their own.
    if (saved?.kind === 'standard') return { days: '', people: ((saved.guests ?? []) as any[]).map(g => `${g.name} (${listed(g.days)})`).join(', ') };
    const days = listed(it.event_days);
    const people = ((saved?.guests ?? []) as any[]).map(g => g.name).join(', ');
    return { days, people };
  };
  // 561: which paid-entry ticket a saved line is. A VIP upgrade is never made free; a Standard ticket is, for everyone on its line.
  const entryKindOf = (it: any): EntryTicketKind | null => ((detailEvent?.lines ?? []) as any[]).find(x => x.invoice_item_id === it.id)?.kind ?? null;
  const txt = (v: any): string => (typeof v === 'string' ? v.trim() : '');
  const srvName = (id: any): string => (id ? txt(detailNames?.names?.[id]) : '');
  /** The line's own name: sale-time snapshot, then the server, then the page's
   *  lists, then the kind. Never blank, never a dash. */
  const itemName = (it: any): string =>
    txt(it.item_name_snapshot) || txt(detailNames?.lines?.[it.id])
    || ((it.line_kind === 'credit_package' || it.line_kind === 'premium_bundle') ? txt(it.plan_name_snapshot) : '')
    // A therapy line is a session or an unlimited package; the id that is set
    // decides, because a session edited into a package keeps the old session name.
    || (it.line_kind === 'therapy' ? (it.therapy_package_id
          ? (txt(it.plan_name_snapshot) || txt(it.therapy_service_name_snapshot))
          : (txt(it.therapy_service_name_snapshot) || txt(it.plan_name_snapshot))) : '')
    || txt(it.line_kind === 'voucher' ? vouchers.find(v => v.id === it.voucher_id)?.name
         : it.line_kind === 'promotion' ? promotions.find(p => p.id === it.promotion_id)?.name
         : (it.line_kind === 'special_product' || it.line_kind === 'rental') ? specialProducts.find((p: any) => p.id === it.special_product_id)?.name
         : products.find(p => p.id === it.product_id)?.name)
    || KIND_LABEL[it.line_kind ?? 'product'] || 'Item';
  /** A promotion's content (fixed item or chosen option), by id first because
   *  a chosen option carries the id without an item_type. */
  const contentName = (x: any): string => {
    const pick = (id: any, list: any[], fb: string) => srvName(id) || txt(list.find((r: any) => r.id === id)?.name) || fb;
    if (x.product_id) return pick(x.product_id, products, 'Product');
    if (x.voucher_id) return pick(x.voucher_id, vouchers, 'Voucher');
    if (x.child_promotion_id) return pick(x.child_promotion_id, promotions, 'Promotion');
    if (x.therapy_package_id) return pick(x.therapy_package_id, therapyPackages, 'Therapy');
    if (x.credit_package_id) return srvName(x.credit_package_id) || 'Credit package';
    return txt(x.treatment_name) || KIND_LABEL[x.item_type] || 'Item';
  };
  const lineName = (it: InvoiceItem) =>
    it.line_kind === 'voucher' ? `Voucher: ${itemName(it)}`
    : it.line_kind === 'promotion' ? `Promotion: ${itemName(it)}`
    : it.line_kind === 'rental' ? `Rental: ${itemName(it)}`
    : itemName(it);
  // Served-by and the signature come from the server so a member of staff who
  // has since left is still named, and nobody else's name is ever signed.
  const servedBy = (): { id: string; name: string; work_phone?: string | null }[] =>
    detailNames?.service_staff
    ?? detailServiceStaff.map(id => ({ id, name: profiles.find(p => p.id === id)?.full_name ?? 'Former staff member',
         work_phone: profiles.find(p => p.id === id)?.work_phone ?? null }));
  const creatorName = (d: any): string =>
    txt(detailNames?.created_by_name) || txt(profiles.find(u => u.id === d?.created_by)?.full_name)
    || (d?.created_by ? '' : (profile?.full_name ?? ''));
  // The server resolves these whatever state the record is in now, so a
  // deactivated payment method, a deleted voucher or customer still prints.
  const printedMethod = (id: any): string => srvName(id) || txt(methods.find(m => m.id === id)?.name);
  /** 443 (CREDIT-SPLIT-13): a payment row's method, with where a wallet
   *  payment's credit came from when its method does not say, e.g.
   *  'Wallet — Paid Credit (Premium Bundle)'. Payment ids are unique, so a
   *  label is never another invoice's. */
  const paymentLabel = (p: any, fallback = ''): string => {
    const name = printedMethod(p?.payment_method_id) || fallback;
    return name ? paymentMethodLabel(name, paySources[p?.id], methods.find(m => m.id === p?.payment_method_id) as any) : name;
  };
  /** The user's answers, 13 Nov 2026 (src/lib/invoices/walletCreditLines.mjs):
   *  wallet credit is a line under Discount on every copy (both printed
   *  halves, the PDF and the image) and on the invoice screen, and Total is
   *  what it left to pay; PAYMENT METHODS lists only money. Only how the
   *  invoice is shown: its own total is the full amount, as before. Null: it
   *  shows as before (no wallet credit, or refunds that could not be read). */
  const walletCopy = () => detail ? walletCredit({
    payments: detailPayments as any[],
    // Retired wallet methods too (walletMethodIds), as well as the active ones.
    isWallet: (p: any) => walletMethodIds.includes(p?.payment_method_id)
      || !!(methods.find(m => m.id === p?.payment_method_id) as any)?.is_wallet_credit,
    lineLabel: (p: any) => walletLineLabel(paymentLabel(p, 'Wallet'), methods.find(m => m.id === p?.payment_method_id) as any),
    refunds: detailRefunds,
    refunded: detailFinancial?.refunded,
    total: detail.total_amount,
    day: displayDay,
  }) : null;
  const printedVoucher = (id: any): string => srvName(id) || txt(voucherById(id)?.name);
  const printedCustomer = (d: any): string => txt(detailNames?.customer_name) || txt(customerOf(d?.customer_id)?.full_name) || '—';
  // A saved line's discount other than FOC: a voucher (any category), a
  // manual amount or a percentage. Exchange credit is not one: it is the
  // value returned, and FOC may still go beside it as before.
  const lineHasDiscount = (it: InvoiceItem) => !!it.line_discount_type || !!it.line_voucher_id;
  /** A line's discount on the invoice screen, for staff: what it is, how much,
   *  and for a manual or percentage discount its internal reason, which no
   *  printed or sent copy carries. */
  const lineDiscountDetail = (it: InvoiceItem): React.ReactNode => {
    const amount = Number(it.line_discount ?? 0);
    if (!(amount > 0)) return null;
    const type = it.line_discount_type ?? (it.line_voucher_id ? null : 'exchange');
    const typed = type === 'manual' || type === 'percentage';
    const label = type === 'manual' ? 'Manual discount'
      : type === 'percentage' ? `Percentage discount ${formatPercent(it.line_discount_percent)}%`
      : type === 'exchange' ? 'Exchange credit'
      : (() => {
        const category = (it.line_discount_type as 'voucher' | 'birthday' | 'staff' | null) ?? voucherCategory(voucherById(it.line_voucher_id)) ?? 'voucher';
        return `🎟 ${printedVoucher(it.line_voucher_id) || 'Voucher'}${category !== 'voucher' ? ` (${VOUCHER_CATEGORY_LABELS[category].toLowerCase()} discount)` : ''}`;
      })();
    return (
      <div data-testid="invoice-line-discount" style={{ fontSize: 11, color: 'var(--success)' }}>
        {label} − {money(amount)}
        {typed && (
          <span data-testid="invoice-line-discount-reason" style={{ color: 'var(--text-muted)' }}>
            {' '}· internal reason:{' '}
            {String(it.line_discount_reason ?? '').trim() ? <strong>{it.line_discount_reason}</strong> : <em>none recorded</em>}
          </span>
        )}
      </div>
    );
  };

  // W4-B16-PRICE-REASON (the Owner, 18 Oct 2026): a hand-changed price and
  // its reason, for staff on screen only. No customer copy prints the reason.
  const priceOverrideDetail = (it: InvoiceItem): React.ReactNode => {
    if (!it.price_overridden) return null;
    return (
      <div data-testid="invoice-line-price-override" style={{ fontSize: 11, color: 'var(--text-muted)' }}>
        Manual price override
        <span data-testid="invoice-line-price-override-reason">
          {' '}· internal reason:{' '}
          {String(it.override_reason ?? '').trim() ? <strong>{it.override_reason}</strong> : <em>none recorded</em>}
        </span>
      </div>
    );
  };

  const [sendErr, setSendErr] = useState<string | null>(null);
  const [sendBusy, setSendBusy] = useState<'whatsapp' | 'email' | null>(null);
  // Changes after each send, so "Links sent" shows a link made while the invoice is open.
  const [linksKey, setLinksKey] = useState(0);
  // One send at a time: a ref, because a fast second tap still sees the
  // state from before the first one.
  const sendingRef = useRef(false);

  // The customer's credit balance for a print or send, read from the server at
  // the moment the button is pressed (owner, 2 Oct 2026). payWallet is not used:
  // it is loaded when an invoice opens and can still hold the previous
  // invoice's customer. Resolves to null — print without the line — when it
  // does not apply or cannot be read; it never holds a print up for long.
  // When it could not be read (a timeout or an error, not a role that may not
  // see credit), the copy goes ahead without it (`unreadable`), and once the
  // copy has gone out the page says so: copyWentWithoutCredit.
  const creditBalanceNow = (inv: Invoice, pays: InvoicePayment[]): Promise<{ line: CreditBalanceLine | null; unreadable: boolean }> =>
    readCreditBalanceForInvoice({
      invoice: inv, payments: pays as any[],
      // Retired wallet methods too (walletMethodIds), as well as the active ones.
      walletMethodIds: [...walletMethodIds, ...methods.filter(m => (m as any).is_wallet_credit).map(m => m.id)],
      fetchBalances: customerId => supabase.rpc('customer_credit_balances', { p_customer_id: customerId }),
    });
  // 399: an unpaid or part-paid copy lists what was collected and what is
  // still to collect instead of "checked and collected", read fresh when the
  // copy is made (a hand-over may have been recorded elsewhere since). A fully
  // paid invoice keeps the standard line and reads nothing. If the read fails,
  // the goods already on screen for this invoice are used, else the copy says
  // nothing about collection.
  // 547 (the Owner, 27 Nov 2026, answer 6): a paid one too, for a special,
  // consignment or rental item still to collect.
  const goodsForCopy = async (inv: Invoice): Promise<GoodsStatus | null> => {
    if (!copyReadsGoods(inv.status)) return null;
    const { data, error } = await supabase.rpc('invoice_goods_status', { p_invoice_id: inv.id });
    if (!error) return goodsFromRpc(data);
    return detailGoods && detailGoods.invoice_id === inv.id ? detailGoods : null;
  };
  // Called once a copy has actually gone out — written into the print window,
  // sent, or saved — never before, so it never reports a copy that was not
  // made. Says so when it went without the credit balance: it could not be
  // read, or (PDF and image) there was no room for it on the page. Only on the
  // invoice the copy was made from: if another one is open by now, it is not
  // that invoice's news.
  const copyWentWithoutCredit = (invoiceId: string, done: 'Printed' | 'Saved' | 'Sent', why: 'unreadable' | 'no-room' | null) => {
    if (!why || detailIdRef.current !== invoiceId) return;
    setCreditNote(`${done} without the credit balance — ${why === 'unreadable' ? 'it could not be read' : 'no room on the page'}.`);
  };
  /** Why a PDF or image copy went without the line, once it has been drawn. */
  const pdfCreditMissing = (built: { pdf: PdfDoc; unreadable: boolean }): 'unreadable' | 'no-room' | null =>
    built.unreadable ? 'unreadable' : creditBalanceShown(built.pdf) === 'none' ? 'no-room' : null;
  // The open invoice's own rows are loaded: its copies may be made, and it may
  // be corrected (Correct / Edit Invoice build their form from those rows).
  const docReady = !!detail && detailLoadedFor === detail.id && !detailReadsOut.some(h => h.invoiceId === detail.id);
  const docWaitTitle = docReady ? undefined : 'Loading this invoice…';
  // 399: goods a customer takes on an unpaid or part-paid invoice with no
  // payment (a later visit). Anyone who may record a payment here may.
  // 547 (the Owner, 27 Nov 2026): and special, consignment or rental items,
  // Collected or Delivered, on a paid invoice too (staff of its store).
  const handOverButton = detail && canHandOver(detailGoods) && detailGoods?.invoice_id === detail.id ? (
    <button className="btn btn-secondary" onClick={() => { setGoodsNote(null); setGoodsModal('handover'); }}
      disabled={!docReady} title={docWaitTitle ?? (detailGoods?.can_hand_over
        ? 'Record goods the customer takes now, before paying in full'
        : 'Record a special, consignment or rental item the customer collected, or its supplier delivered')}>
      {detailGoods?.can_hand_over ? 'Hand over items' : 'Record items collected'}</button>
  ) : null;

  // The customer copy as a real A5 PDF — same content as the printed customer
  // half. Built in src/lib/invoicePdf.ts. Async because the credit balance on it
  // is read fresh each time; `unreadable` says it could not be.
  const buildPdfDoc = async (): Promise<{ pdf: PdfDoc; invoiceId: string; unreadable: boolean } | null> => {
    if (!detail) return null;
    const [{ line: creditBalance, unreadable }, goodsNow] = await Promise.all([
      creditBalanceNow(detail, detailPayments), goodsForCopy(detail)]);
    const store: any = stores.find(s2 => s2.id === detail.store_id) ?? {};
    const cust = customerOf(detail.customer_id);
    // AFTER-9: an exchange invoice says so, as the printed copy does.
    const exLabels = exchangeCopyLabels(detailExchange);
    // 13 Nov 2026: wallet credit as lines under Discount, Total what it left,
    // and only money under PAYMENT METHODS, as the printed copy says it.
    const wallet = walletCopy();
    const shownPayments = wallet ? wallet.moneyPayments : detailPayments;
    const pdf: PdfDoc = {
      kindLabel: 'Tax Invoice',
      docNo: detail.invoice_no,
      date: displayInvoiceDate(detail),
      status: String(INVOICE_STATUS_LABELS[detail.status as InvoiceStatus] ?? detail.status).toUpperCase(),
      storeName: store.name ?? (txt(detailNames?.store_name) || null),
      storeAddress: store.address ?? null,
      storePhone: [store.phone, store.whatsapp_phone ? `WhatsApp ${store.whatsapp_phone}` : '']
        .filter(Boolean).join(' · ') || null,
      customerName: `${printedCustomer(detail)} (${billToSource || '-'})`,
      customerContact: [cust?.phone, cust?.email].filter(Boolean).join(' · ') || null,
      headerNote: exLabels.headerNote,
      // 456: the exchange's own note under EXCHANGE DETAILS, and the note
      // printed on the invoice above the signatures (never the internal Notes).
      exchangeNote: exchangeNote(detailExchange),
      note: printedNote(detail),
      lines: detailItems.map(it => {
        const notes: string[] = [];
        // Q7 (the Owner, 9 Oct 2026): 'FOC' and its value, never its reason.
        const foc = focCopyNote(it);
        if (foc) notes.push(foc);
        // The line's discount by name and amount, as on the print (an ASCII
        // minus: the PDF's built-in fonts have no other). Never its reason.
        const lineDiscount = printedLineDiscount(it, printedVoucher(it.line_voucher_id), '-');
        if (lineDiscount) notes.push(lineDiscount);
        // W4-B16-PRICE-REASON (the Owner, 18 Oct 2026): a hand-changed
        // price says so, never its reason.
        const priceNote = priceOverrideCopyNote(it);
        if (priceNote) notes.push(priceNote);
        const tk = ticketDetail(it);
        if (tk) {
          if (tk.days) notes.push(`Day${(it as any).event_days?.length === 1 ? '' : 's'}: ${tk.days}`);
          if (tk.people) notes.push(`For: ${tk.people}`);
        }
        // AFTER-9: what is inside a promotion, and its top-up, as on the print.
        if (it.line_kind === 'promotion') {
          notes.push(...promotionCopyNotes(it.quantity,
            detailPromoItems.filter(p => p.promotion_id === (it as any).promotion_id),
            detailSelections.filter(s => s.invoice_item_id === it.id), contentName, (it as any).topup_amount));
        }
        return {
          name: lineName(it), qty: it.quantity,
          unit: Number(it.unit_price ?? 0), total: Number(it.line_total ?? 0), notes,
        };
      }),
      totals: [
        ['Subtotal', `S$${Number(detail.subtotal ?? 0).toFixed(2)}`],
        ...copyDiscountRows(detailExchange, detail, '-'),
        // 13 Nov 2026: each kind of wallet credit, an ASCII minus as on the
        // discount, and under it any of it refunded back into the wallet.
        ...(wallet?.lines ?? []).flatMap(l => [
          [l.label, `-S$${l.amount.toFixed(2)}`] as TotalsRow,
          ...l.returned.map(n => [n, '', 'note'] as TotalsRow)]),
      ],
      grandTotal: [exLabels.totalLabel, `S$${Number(wallet ? wallet.totalLeft : detail.total_amount ?? 0).toFixed(2)}`],
      // AFTER-10: what was paid, refunded and is still due back, as the
      // printed copy says it; with wallet credit shown above, money only.
      // The user, 17 Nov 2026: under the total, so the copy reads Total, Paid,
      // Balance due.
      afterTotal: copyMoneyRows(wallet
        ? { paid: wallet.moneyPaid, refunded: wallet.moneyRefunded, netPaid: wallet.moneyPaid - wallet.moneyRefunded,
            refundDue: detailFinancial?.refund_due, outstanding: detailFinancial?.outstanding, minus: '-' }
        : { paid: paymentsTotal(detailPayments as any[]), refunded: detailFinancial?.refunded,
            netPaid: detailFinancial?.net_received, refundDue: detailFinancial?.refund_due,
            outstanding: detailFinancial?.outstanding, minus: '-' }),
      payments: shownPayments.map((pm: any) => [
        `${paymentLabel(pm, 'Payment')} · ${displayDay(pm.effective_at || pm.created_at)}${pm.entry_kind === 'correction_reversal' ? ' · Reversal' : pm.entry_kind === 'correction_replacement' ? ' · Replacement' : ''}`,
        `S$${(Number(pm.amount ?? 0) * (pm.entry_kind === 'correction_reversal' ? -1 : 1)).toFixed(2)}`,
      ] as [string, string]),
      paymentsTotal: `S$${(wallet ? wallet.moneyPaid : paymentsTotal(detailPayments as any[])).toFixed(2)}`,
      creditBalance,
      payDetails: [
        instalmentText(detail as any, methods),
        store.paynow_uen ? `CIMB UEN: ${store.paynow_uen}` : '',
        store.bank_account ? `CIMB corporate account: ${store.bank_account}` : '',
      ].filter(Boolean),
      staffName: creatorName(detail),
      // 399: an unpaid or part-paid invoice lists its goods, Collected and To
      // collect, and its terms never say "checked and collected"; once paid
      // in full it keeps the standard line. On a long invoice the lists
      // shorten, or go into the terms in a few words (fitAroundCollection).
      termsText: copyTermsText(detail.status, goodsNow),  // 547: a paid one with a special item to collect too
      collection: copyCollection(detail.status, goodsNow),
      policyText: store.policy_text ?? null,
      footerBits: [
        store.phone ? `DID: ${store.phone}` : '',
        store.email ? `Email: ${store.email}` : '',
        store.website ? `Website: ${store.website}` : '',
        store.co_reg_no ? `Co. Reg No.: ${store.co_reg_no}` : '',
      ].filter(Boolean),
    };
    return { pdf, invoiceId: detail.id, unreadable };
  };

  // What a send did, said once it is done: where the link or the PDF went.
  // It never says the customer received anything; that happens in WhatsApp
  // or the mail app, after this page.
  const [sendNote, setSendNote] = useState<string | null>(null);
  const [revisions, setRevisions] = useState<any[]>([]);
  // Resolved server-side so the printed Bill To is right whether or not the
  // affiliate list happens to be loaded in the browser.
  const [billToSource, setBillToSource] = useState<string>('-');
  // WhatsApp gets a link to the PDF; email goes from this device's own mail
  // app (Q6), the PDF itself on a phone, a link to it on a computer. See
  // src/lib/sendDoc.ts.
  const sendPdf = async (channel: 'whatsapp' | 'email') => {
    if (!detail || sendingRef.current) return;
    sendingRef.current = true;
    // AFTER-11: WhatsApp's window opens now, in the click, before anything is
    // awaited, or a phone's pop-up blocker stops it once the PDF is ready.
    const win = channel === 'whatsapp' ? openSendWindow() : undefined;
    // Busy from the start: building the copy now waits on the credit balance.
    // Whatever happens, the button comes back.
    setSendBusy(channel); setSendErr(null); setSendNote(null); setCreditNote(null); setEmailRetry(null);
    const invoiceId = detail.id;
    let handedOver = false;
    try {
      const built = await buildPdfDoc();
      if (!built) return;
      const { pdf } = built;
      const cust = customerOf(detail.customer_id);
      const args = {
        pdf, kindLabel: 'Invoice', docNo: detail.invoice_no, docId: detail.id,
        docKind: 'invoice' as const, storeId: detail.store_id,
        customerId: detail.customer_id, customerName: cust?.full_name,
        phone: cust?.phone, email: cust?.email,
      };
      handedOver = true;
      if (channel === 'whatsapp') {
        const r = await sendViaWhatsAppLink(args, { win: win ?? null });
        if (!r.ok) { setSendErr(r.reason ?? 'Could not send.'); return; }
        copyWentWithoutCredit(built.invoiceId, 'Sent', pdfCreditMissing(built));
        setSendNote('WhatsApp should now be open with the invoice link; send the message there.');
        return;
      }
      const r = await sendViaEmailAttachment(args);
      emailDone(invoiceId, built, r);
    } catch (e: any) {
      console.error('The invoice could not be sent', e);
      setSendErr(`Could not send${e?.message ? ` (${e.message})` : ''}.`);
    } finally {
      // A window opened for a send that never reached WhatsApp is closed.
      if (win && !handedOver) { try { if (!win.closed) win.close(); } catch { /* gone already */ } }
      sendingRef.current = false;
      setSendBusy(null);
      setLinksKey(k => k + 1);
    }
  };
  /** AFTER-M3: say what the email did, never more: where the PDF or its link
   *  went, or that it was not sent. A share sheet that needs a fresh tap, and
   *  the mail link, are offered again beside the note. */
  const emailDone = (invoiceId: string, built: { pdf: PdfDoc; invoiceId: string; unreadable: boolean }, r: EmailResult) => {
    if (detailIdRef.current !== invoiceId) return;
    if (r.shareAgain) {
      setEmailRetry({ invoiceId, shareAgain: r.shareAgain, creditMissing: pdfCreditMissing(built) });
      setSendNote('The PDF is ready. Press "Share the PDF" to choose your mail app.');
      return;
    }
    if (!r.ok) { setSendErr(r.reason ?? 'Not sent.'); return; }
    copyWentWithoutCredit(built.invoiceId, 'Sent', pdfCreditMissing(built));
    if (r.mailto) setEmailRetry({ invoiceId, mailto: r.mailto });
    setSendNote(r.reason ?? 'Your mail app should open; send the email from there.');
  };
  /** The share sheet again, from a tap of its own. */
  const shareEmailAgain = async () => {
    const retry = emailRetry;
    if (!retry?.shareAgain || !detail || retry.invoiceId !== detail.id) return;
    setEmailRetry(null); setSendErr(null); setSendNote(null);
    const r = await retry.shareAgain();
    if (detailIdRef.current !== retry.invoiceId) return;
    if (r.shareAgain) { setEmailRetry(retry); setSendErr(r.reason ?? 'The share sheet did not open.'); return; }
    if (!r.ok) { setSendErr(r.reason ?? 'Not sent.'); return; }
    copyWentWithoutCredit(retry.invoiceId, 'Sent', retry.creditMissing ?? null);
    setSendNote(r.reason ?? 'The PDF went to the app you chose; send the email from there.');
  };
  // Saves the customer copy; once it is saved, says if it went without the
  // credit balance. A save that fails says so instead.
  const saveCopy = async (format: DocFormat) => {
    setCreditNote(null); setSendErr(null);
    const built = await buildPdfDoc();
    if (!built) return;
    try {
      await saveDocumentFile(built.pdf, format, built.pdf.docNo);
    } catch (e: any) {
      console.error('The invoice copy could not be saved', e);
      if (detailIdRef.current === built.invoiceId) setSendErr(`Could not save${e?.message ? ` (${e.message})` : ''}.`);
      return;
    }
    copyWentWithoutCredit(built.invoiceId, 'Saved', pdfCreditMissing(built));
  };
  const savePdf = () => saveCopy('pdf');
  const saveImg = () => saveCopy('image');

  // Print opens its window at once, while the click still counts as the user's:
  // a pop-up opened after waiting on the network is blocked. The credit balance
  // is read next and the invoice written into the window once it is in. If
  // anything fails after the window opened, the window says so rather than
  // staying on "Preparing the invoice…".
  const startPrint = async () => {
    if (!detail) return;
    const w = window.open('', '_blank');
    if (!w) { alert('Please allow pop-ups to print.'); return; }
    try { if (w.document.body) w.document.body.textContent = 'Preparing the invoice…'; } catch { /* left blank instead */ }
    try {
      await printInvoice(w);
    } catch (e) {
      console.error('The invoice could not be prepared for printing', e);
      try {
        if (!w.closed) {
          w.document.open();
          w.document.write('<!doctype html><title>Invoice</title><p style="font:14px Arial,sans-serif;padding:16px">'
            + 'The invoice could not be prepared for printing. Close this window and try again.</p>');
          w.document.close();
        }
      } catch { /* the window is out of reach; the console has the error */ }
    }
  };

  /** Writes the invoice into the print window startPrint opened. */
  const printInvoice = async (w: Window) => {
    if (!detail) return;
    setCreditNote(null);
    const [credit, goodsNow] = await Promise.all([creditBalanceNow(detail, detailPayments), goodsForCopy(detail)]);
    const creditBlock = creditBalanceHtml(credit.line);
    // 399: an unpaid or part-paid invoice never says everything was collected:
    // it lists its goods, Collected and To collect, above the signatures.
    const termsText = copyTermsText(detail.status, goodsNow);  // 547
    const collectionLines = copyCollectionLines(detail.status, goodsNow);
    const store = stores.find(s => s.id === detail.store_id);
    const cust = customerOf(detail.customer_id);
    // "First Last (Referrer, Source)" — a missing referrer or source prints
    // as a dash so the two slots stay readable.
    // Affiliate if the invoice has one, otherwise the customer's source,
    // otherwise a dash. Matches invoice_bill_to_source() in migration 103.
    const billTo = `${printedCustomer(detail)} (${billToSource || '-'})`;
    // The staff signature is printed, not signed by hand. Use whoever raised the
    // invoice; fall back to the person printing it if that is not recorded.
    const signedByName = creatorName(detail);
    // CREATE-18: a full escape, quotes included, since some of these go
    // inside attributes (the logos' src).
    const esc = escapeHtml;
    const collectionBlock = collectionLines
      ? `<h2>Goods</h2><div data-testid="print-goods">${collectionLines.map(l => `<div>${esc(l)}</div>`).join('')}</div>` : '';
    // 456 (the Owner, 22 Oct 2026): the note printed on the invoice, on both
    // halves, above the signatures; never the internal Notes. Escaped, its
    // line breaks kept, never squeezed (only the credit block gives way).
    const printNote = printedNote(detail);
    // Item 5: a note taller than a page goes on between its lines (data-p-lines, printPages.mjs).
    const noteBlock = printNote
      ? `<h2>Note</h2><div data-testid="print-note" data-p-lines style="flex:0 0 auto;overflow-wrap:anywhere">${noteHtml(printNote)}</div>` : '';
    // The user, 17 Nov 2026: the OFFICE COPY alone (never the customer's half,
    // the PDF, the image, WhatsApp or email) carries one block of the reasons
    // staff gave and the internal notes, right above the signatures. The lines
    // are built in officeNoteLines (customerCopy.ts), numbered as the lines
    // print; escaped, a multi-line note keeps its breaks. No lines, no block.
    const officeLines = officeNoteLines({
      invoice: detail, items: detailItems, lineName: i => lineName(detailItems[i]),
      focReasonName: id => focReasons.find(r => r.id === id)?.label,
      refunds: detailRefunds, payments: detailPayments as any[],
      day: x => displayDay(x as string),
    });
    // data-p-office: printPages.mjs counts it with the signatures' row, so both halves keep the same rows.
    const officeBlock = officeLines.length
      ? `<div data-p-office data-testid="print-office-notes" style="flex:0 0 auto;overflow-wrap:anywhere"><h2>Office notes (not on the customer copy)</h2>${officeLines.map(l => `<div>${noteHtml(l)}</div>`).join('')}</div>` : '';
    const subFor = (it: InvoiceItem) => {
      const fixed = detailPromoItems.filter(p => p.promotion_id === (it as any).promotion_id);
      const chosen = detailSelections.filter(s => s.invoice_item_id === it.id);
      // Therapy and credit packages were missing here, so a promotion containing
      // therapy printed "— × 1 (included)" with a blank name: the row appeared
      // but the therapy itself was invisible once the invoice was created. The
      // creation form resolves these correctly; this list did not.
      const nameOf = contentName;
      return [
        ...fixed.map(f => `<tr class="sub"><td colspan="3">— ${esc(nameOf(f))} × ${f.quantity * it.quantity} (included)</td><td></td></tr>`),
        ...chosen.map(s => `<tr class="sub"><td colspan="3">— ${esc(nameOf(s))} × ${s.quantity} (chosen)</td><td></td></tr>`),
      ].join('');
    };
    const itemRows = detailItems.map(it => {
      // The line's one discount: "<voucher name> −S$x", "Discount −S$x" or
      // "Discount 10% −S$x". Its reason is internal and never printed.
      const lineDiscount = printedLineDiscount(it, printedVoucher(it.line_voucher_id));
      const lv = lineDiscount ? `<div class="mut">${esc(lineDiscount)}</div>` : '';
      const tu = Number((it as any).topup_amount ?? 0) > 0 ? `<div class="mut">incl. top-up S$${Number((it as any).topup_amount).toFixed(2)}</div>` : '';
      const md = '';
      // The same words as the PDF. W4-B16-PRICE-REASON (the Owner, 18 Oct
      // 2026): the reason for a hand-changed price is internal, as an FOC
      // reason is (Q7), so the paper never prints it either.
      const priceNote = priceOverrideCopyNote(it);
      const ov = priceNote ? `<div class="mut"><b>${esc(priceNote)}</b></div>` : '';
      const mem = '';
      const focQty = Number((it as any).foc_quantity ?? 0);
      const focAmt = Number((it as any).foc_amount ?? 0);
      // Q7 (the Owner, 9 Oct 2026): FOC reasons are internal. The customer's
      // copy says 'FOC' and its value only, as the PDF does.
      const fc = focQty > 0
        ? `<div class="mut"><b>FOC</b> ${focQty === it.quantity ? '(full line)' : `${focQty} of ${it.quantity} free`} — value S$${focAmt.toFixed(2)}</div>`
        : '';
      const amountCell = focQty === it.quantity && focQty > 0
        ? `<s>S$${(Number(it.line_total) + focAmt).toFixed(2)}</s> <b>FOC</b>`
        : `<b>S$${Number(it.line_total).toFixed(2)}</b>`;
      const tk = ticketDetail(it);
      const td = tk ? `${tk.days ? `<div class="mut">Day${(it as any).event_days?.length === 1 ? '' : 's'}: ${esc(tk.days)}</div>` : ''}${tk.people ? `<div class="mut">For: ${esc(tk.people)}</div>` : ''}` : '';
      // Item 5 (the Owner, 22 Oct 2026): each line with its promotion
      // sub-rows in a body of its own, so a copy that goes on to another sheet
      // never splits them (src/lib/invoices/printPages.mjs).
      return `<tbody class="p-row"><tr><td>${esc(lineName(it))}${td}${md}${ov}${mem}${lv}${tu}${fc}</td><td class="r">${it.quantity}</td><td class="r">S$${Number(it.unit_price).toFixed(2)}</td><td class="r">${amountCell}</td></tr>` +
        (it.line_kind === 'promotion' ? subFor(it) : '') + '</tbody>';
    }).join('');
    // 13 Nov 2026 (walletCreditLines.mjs): wallet credit is a line under
    // Discount, Total what it left to pay, and only money is a payment row.
    const wallet = walletCopy();
    const payRows = (wallet ? wallet.moneyPayments : detailPayments).map(p =>
      `<tr><td>${esc(paymentLabel(p))}${p.payment_reference ? ' · ' + esc(p.payment_reference) : ''} · ${esc(displayDay((p as any).effective_at || p.created_at))}${(p as any).entry_kind === 'correction_reversal' ? ' · Reversal' : (p as any).entry_kind === 'correction_replacement' ? ' · Replacement' : ''}</td><td class="r">S$${(Number(p.amount) * ((p as any).entry_kind === 'correction_reversal' ? -1 : 1)).toFixed(2)}</td></tr>`).join('');
    // Each kind of credit, with a minus as the discount has, and under it any
    // of it refunded back into the wallet. One line, never wrapped.
    const walletRows = (wallet?.lines ?? []).map(l =>
      `<tr class="wallet-line"><td>${esc(l.label)}</td><td class="r">−S$${l.amount.toFixed(2)}</td></tr>` +
      l.returned.map(n => `<tr class="wallet-note"><td colspan="2">${esc(n)}</td></tr>`).join('')).join('');

    // Service Provided By = the invoice's service staff, each with their work phone.
    const staffRows = servedBy().map(p => ({ full_name: p.name, work_phone: p.work_phone }));
    const authorisedBlock = staffRows.length
      ? `<h2>Service Provided By</h2><div>${staffRows.map(p =>
          `<div>${esc(p.full_name)}${p.work_phone ? ` — ${esc(p.work_phone)}` : ''}</div>`).join('')}</div>`
      : '';

    // What the rows above it add up to. Every payment is stored as a positive
    // amount and a correction reversal prints as a minus, so it must count as
    // one here too — adding them all up overstated Total Paid on every
    // corrected invoice.
    const totalPaid = paymentsTotal(detailPayments as any[]);
    // AFTER-10: under the rows, what was paid, what went back and what is
    // still due back, from the invoice's financial position, as the PDF says;
    // with wallet credit shown above, money only (credit put back into the
    // wallet is the note under its line).
    const moneyRows = wallet
      ? copyMoneyRows({ paid: wallet.moneyPaid, refunded: wallet.moneyRefunded,
        netPaid: wallet.moneyPaid - wallet.moneyRefunded, refundDue: detailFinancial?.refund_due,
        outstanding: detailFinancial?.outstanding })
      : copyMoneyRows({ paid: totalPaid, refunded: detailFinancial?.refunded,
        netPaid: detailFinancial?.net_received, refundDue: detailFinancial?.refund_due,
        outstanding: detailFinancial?.outstanding });
    const moneyRowsHtml = moneyRows.map(([label, value]) =>
      `<tr><td><strong>${esc(label)}</strong></td><td class="r"><strong>${esc(value)}</strong></td></tr>`).join('');
    const ex = detailExchange?.found ? detailExchange : null;
    const exLabels = exchangeCopyLabels(detailExchange);
    // 456 (item 6, the exchange half): the exchange's own note, under Exchange Details.
    const exNote = exchangeNote(detailExchange);
    // Item 5 (the Owner, 22 Oct 2026): on a copy longer than its half, the
    // exchange's note goes on between its lines (data-p-lines) and the
    // returned items between their rows, each in a body of its own (the
    // returned value with the last), under the table's head again
    // (printPages.mjs).
    const returnedRows = (ex?.returned_items ?? []).map((r: any) => `<tr><td>${esc(r.product ?? '')}</td><td class="r">${r.quantity}</td><td class="r">S$${Number(r.line_total).toFixed(2)}</td></tr>`);
    const returnedValue = ex ? `<tr><td colspan="2"><b>Returned value (exchange credit)</b></td><td class="r"><b>S$${Number(ex.returned_total ?? 0).toFixed(2)}</b></td></tr>` : '';
    const exchangeBlock = ex ? `
      <h2>Exchange Details</h2>
      <div class="mut">Exchange ${esc(ex.exchange_no ?? '')} · Original invoice <b>${esc(ex.original_invoice_no ?? '')}</b>${ex.reason ? ` · Reason: ${esc(ex.reason)}` : ''}</div>
      ${exNote ? `<div class="mut" data-testid="print-exchange-note" data-p-lines style="overflow-wrap:anywhere">Note: ${noteHtml(exNote)}</div>` : ''}
      <table><thead><tr><th>Returned Item</th><th class="r">Qty</th><th class="r">Value</th></tr></thead>${(returnedRows.length ? returnedRows : ['']).map((r: string, k: number, all: string[]) =>
        `<tbody class="p-row">${r}${k === all.length - 1 ? returnedValue : ''}</tbody>`).join('')}</table>` : '';
    const focTotal = Number((detail as any).foc_total ?? 0);
    const focStamp = focTotal > 0
      ? `<div class="mut"><b>${(detail as any).is_full_foc ? 'FREE OF CHARGE' : 'INCLUDES FOC ITEMS'}</b> — FOC value S$${focTotal.toFixed(2)}</div>`
      : '';
    const st: any = store ?? {};
    const storePhone = st.phone ?? '';
    const gstEnabled = !!st.gst_enabled;
    const gstRate = Number(st.gst_rate ?? 0);
    // GST treated as inclusive of the shown Total (common SG retail); the line
    // is informational: Total already equals what the customer pays.
    const gstAmount = gstEnabled && gstRate > 0
      ? Number(detail.total_amount) - Number(detail.total_amount) / (1 + gstRate / 100)
      : 0;

    const logosTop = (st.company_logo_url || st.store_logo_url)
      ? `<div style="display:flex;gap:16px;align-items:center;margin-bottom:10px">
          ${st.company_logo_url ? `<img src="${esc(st.company_logo_url)}" style="max-height:48px;max-width:180px;object-fit:contain" />` : ''}
          ${st.store_logo_url ? `<img src="${esc(st.store_logo_url)}" style="max-height:48px;max-width:180px;object-fit:contain" />` : ''}
        </div>` : '';

    // Payment details as text only. The QR codes were dropped so two copies fit
    // an A4 sheet, and they are printed at the foot rather than mid-document.
    const payDetailBits = [
      st.paynow_uen ? `CIMB UEN: ${esc(st.paynow_uen)}` : '',
      st.bank_account ? `CIMB corporate account: ${esc(st.bank_account)}` : '',
    ].filter(Boolean);
    const payRow = payDetailBits.length
      ? `<div class="paydetail">${payDetailBits.join(' &nbsp;·&nbsp; ')}</div>`
      : '';

    const footerBits = [
      storePhone ? `DID: ${esc(storePhone)}` : '',
      st.email ? `Email: ${esc(st.email)}` : '',
      st.website ? `Website: ${esc(st.website)}` : '',
      st.co_reg_no ? `Co. Reg No.: ${esc(st.co_reg_no)}` : '',
    ].filter(Boolean).join(' &nbsp;|&nbsp; ');

    // One invoice copy — rendered twice (customer + store) on a single A4 page.
    // Item 5 (the Owner, 22 Oct 2026): its head (.p-head) and its tail
    // (.p-tail) are wrapped, drawing no box of their own, so a copy longer
    // than its half goes on to more sheets: page k of each copy on sheet k,
    // the head on page 1 only, the tail whole on the last (printPages.mjs).
    const copyHtml = (copyLabel: string) => `
      <div class="copy" data-doc-no="${esc(detail.invoice_no)}">
        <div class="p-head">
        ${logosTop}
        <div class="head">
          <div><h1>Energia</h1><div class="mut">Wellness &amp; Retail</div>
            <div class="copytag">${copyLabel}</div></div>
          <div style="text-align:right"><h1>${esc(detail.invoice_no)}</h1>
            <div class="mut">${esc(store?.name ?? txt(detailNames?.store_name))}</div>
            ${st.address ? `<div class="mut">${esc(st.address)}</div>` : ''}
            ${storePhone ? `<div class="mut">Tel: ${esc(storePhone)}</div>` : ''}
            ${st.whatsapp_phone ? `<div class="mut">Shop WhatsApp: ${esc(st.whatsapp_phone)}</div>` : ''}
            <div class="mut">Date: ${displayInvoiceDate(detail)}</div><div class="mut">${esc(instalmentText(detail as any, methods))}</div>
            <div class="mut">Status: <b class="statusword">${esc(String(detail.status).replace(/_/g, ' ').toUpperCase())}</b></div></div>
        </div>
        ${focStamp}
        ${exLabels.headerNote ? `<div class="mut"><b>${esc(exLabels.headerNote)}</b></div>` : ''}
        <h2>Bill To</h2>
        <div>${esc(billTo)}</div><div class="mut">${esc(cust?.phone ?? '')}</div>
        <h2>Items</h2>
        ${exchangeBlock}
        </div>
        <table class="p-items"><thead><tr><th>${ex ? 'Replacement Item' : 'Item'}</th><th class="r">Qty</th><th class="r">Unit</th><th class="r">Total</th></tr></thead>${itemRows}</table>
        <div class="p-tail">
        <table class="totals">
          ${focTotal > 0 ? `<tr><td>Normal value</td><td class="r">S$${(Number(detail.subtotal) + focTotal).toFixed(2)}</td></tr>
          <tr><td>FOC (free of charge)</td><td class="r">−S$${focTotal.toFixed(2)}</td></tr>` : ''}
          <tr><td>Subtotal${focTotal > 0 ? ' (chargeable)' : ''}</td><td class="r">S$${Number(detail.subtotal).toFixed(2)}</td></tr>
          ${copyDiscountRows(detailExchange, detail).map(([k, v]) => `<tr><td>${esc(k)}</td><td class="r">${esc(v)}</td></tr>`).join('')}
          ${ex && Number(ex.foc_waived ?? 0) > 0 ? `<tr><td>incl. FOC waived top-up</td><td class="r">−S$${Number(ex.foc_waived).toFixed(2)}</td></tr>` : ''}
          ${gstEnabled && gstRate > 0 ? `<tr><td>GST (${gstRate}%, incl.)</td><td class="r">S$${gstAmount.toFixed(2)}</td></tr>` : ''}
          ${walletRows}
          <tr class="grand"><td>${esc(exLabels.totalLabel)}</td><td class="r">S$${Number(wallet ? wallet.totalLeft : detail.total_amount).toFixed(2)}</td></tr>
        </table>
        ${payRows || moneyRowsHtml ? `<h2>Payment Methods</h2><table class="paytbl"><tbody>${payRows}${moneyRowsHtml}</tbody></table>` : ''}
        ${creditBlock}
        ${authorisedBlock}
        ${collectionBlock}
        ${noteBlock}
        ${copyLabel === 'OFFICE COPY' ? officeBlock : ''}
        <div class="signrow">
          <div class="sign">
            <div class="signline signed">${esc(signedByName)}</div>Staff Signature
          </div>
          <div class="sign"><div class="signline"></div>Customer Signature</div>
        </div>
        ${termsText
          ? `<div class="terms"><b>${esc(termsText.toUpperCase())}</b></div>`
          : `<div class="terms"><b>GOODS AND SERVICES SOLD ARE NEITHER REFUNDABLE NOR EXCHANGEABLE.
          GOODS AND SERVICES HAVE BEEN CHECKED AND COLLECTED.</b></div>`}
        ${st.policy_text ? `<div class="policy"><b>CANCELLATION / EXCHANGE / REFUND POLICY</b><br/>${esc(st.policy_text).replace(/\n/g, '<br/>')}</div>` : ''}
        ${payRow ? `<div class="payfoot"><strong>How to pay</strong> &nbsp; ${payRow}</div>` : ''}
        ${footerBits ? `<div class="footer">${footerBits}</div>` : ''}
        </div>
      </div>`;

    const html = `<!doctype html><html><head><title>${esc(detail.invoice_no)}</title><style>
      /* Shared with the Special Products / Rentals receipts so the two cannot
         drift apart — see src/lib/printDoc.ts */
      ${PRINT_CSS}
      /* 13 Nov 2026: wallet credit under Discount. Each credit line, and the
         note of what went back to the wallet, stays on one line: the totals
         table (170px, right-aligned) widens to them, as a table cannot be
         narrower than what it holds. */
      .totals tr.wallet-line td:first-child{white-space:nowrap;padding-right:12px;}
      .totals tr.wallet-note td{padding:0 3px 1px 12px;font-size:9px;color:#666;white-space:nowrap;}
    </style></head><body>
      <div class="sheet">
        ${copyHtml('CUSTOMER COPY')}
        <div class="cut"><span>✂  CUT HERE</span></div>
        ${copyHtml('OFFICE COPY')}
      </div>
    </body></html>`;
    // Closed while the balance was being read: there is nothing to print into.
    if (w.closed) return;
    w.document.write(html); w.document.close();
    // No script in the print window (the app's Content-Security-Policy): the pages, then the credit block, are laid out from here.
    printWhenReady(w, [doc => paginatePrintCopies(planCopyPages, doc), doc => fitCreditBalance(doc)]);
    // Written: now say if it went without the credit balance.
    copyWentWithoutCredit(detail.id, 'Printed', credit.unreadable ? 'unreadable' : null);
    // Audit: record that this invoice was printed. The server writes the row
    // for an invoice of the person's stores (406); the print never waits on it.
    supabase.rpc('record_document_printed', { p_kind: 'invoice', p_record_id: detail.id })
      .then(() => {}, () => {});
  };

  // The customer copies and Close, the same on every invoice. Email goes from
  // this device's own mail app (Q6), and the button says so.
  // A payment being entered, so closing the invoice asks first. Its amount starts
  // at what is owed and follows a background reload, so that alone is not an entry.
  const payEntered = !!detail && (payLines.length > 1 || payLines.some(l => !!l.payment_method_id));
  const closeDetail = () => { if (okToDiscard(payEntered)) setDetail(null); };
  const copyButtons = detail ? (<>
    <button className="btn btn-secondary" onClick={startPrint} disabled={!docReady} title={docWaitTitle}><Printer size={14} /> Print</button>
    <button className="btn btn-secondary" onClick={savePdf} disabled={!docReady} title={docWaitTitle ?? 'Download the customer copy as a PDF'}><Download size={14} /> PDF</button>
    <button className="btn btn-secondary" onClick={saveImg} disabled={!docReady} title={docWaitTitle ?? 'Download the customer copy as an image'}><Download size={14} /> Image</button>
    <button className="btn btn-secondary" onClick={() => sendPdf('whatsapp')}
      disabled={!docReady || !!sendBusy || !whatsappNumber(customerOf(detail.customer_id)?.phone)}
      title={whatsappNumber(customerOf(detail.customer_id)?.phone)
        ? 'Open WhatsApp with this invoice ready to send'
        : 'This customer has no usable mobile number'}>
      <MessageCircle size={14} /> {sendBusy === 'whatsapp' ? 'Preparing…' : 'WhatsApp'}</button>
    <button className="btn btn-secondary" onClick={() => sendPdf('email')}
      disabled={!docReady || !!sendBusy || !emailAddress(customerOf(detail.customer_id)?.email)}
      title={emailAddress(customerOf(detail.customer_id)?.email)
        ? 'Send from this device’s mail app: the PDF on a phone, a link to it on a computer'
        : 'This customer has no valid email address'}>
      <Mail size={14} /> {sendBusy === 'email' ? 'Preparing…' : 'Email (from this device)'}</button>
    <button className="btn btn-secondary" onClick={closeDetail}>Close</button>
  </>) : null;
  // A fully FOC invoice is confirmed (asking first, CREATE-19 f); anything else
  // takes a payment. The database refuses FOC to Inventory Managers, so they
  // are not offered it (CREATE-19 a).
  const settleButton = !detail ? null
    : detail.is_full_foc && Number(detail.total_amount) <= 0
      ? (canGiveFoc(profile?.role)
          ? <button className="btn btn-primary" onClick={() => { setFocErr(null); setConfirmFocOpen(true); }} disabled={focBusy}><Sparkles size={15} /> {focBusy ? 'Confirming…' : 'Confirm FOC Invoice'}</button>
          : null)
      : <button className="btn btn-primary" onClick={handlePay} disabled={payBusy || Boolean(payBlockedReason)}
          title={payBlockedReason ?? undefined}><CreditCard size={15} /> {payBusy ? 'Processing…' : 'Record Payment'}</button>;

  // CREATE-19 (c): FOC invoices can be listed on their own. No 'requested'
  // filter: 409 retired those statuses.
  const statusOptions: ('all' | InvoiceStatus)[] = ['all', 'unpaid', 'partially_paid', 'paid', 'completed_foc', 'cancelled', 'refunded'];
  const statusFilterLabel = (s: 'all' | InvoiceStatus) => s === 'all' ? 'All' : s === 'completed_foc' ? 'FOC (completed)' : INVOICE_STATUS_LABELS[s];

  // Read by handlers that run after this render, without a stale closure.
  pageRef.current = page; rangeInvalidRef.current = rangeInvalid; pageRowsRef.current = pageRows;
  createOpenRef.current = createOpen; editingIdRef.current = editingInvoiceId;
  // The QR stays up only while its line still has the method it was opened for.
  const payQrView = (() => {
    if (!payQr || !detail || payQr.invoiceId !== detail.id) return null;
    const line = payLines[payQr.line];
    const now = !line ? undefined : payQr.instalment
      ? (line.payment_method_id === INSTALMENT_METHOD ? line.instalment?.method_id : undefined)
      : line.payment_method_id;
    const qr = now === payQr.methodId ? storeQrFor(now) : null;
    return qr?.image ? { qr, image: qr.image, amount: line.amount || 0, line: payQr.line, instalment: payQr.instalment } : null;
  })();
  dialogsOpenRef.current = createOpen || guidedOpen || !!focLine
    || confirmFocOpen || !!removeFocLine || !!deleteFor
    || !!stockReviewFor || !!quickCustomerFor || !!payQrView;

  return (
    <div>
      <div className="page-header">
        <div><h2>Invoices</h2><p>Create invoices for a store. Stock is deducted when an invoice is paid in full, or earlier for goods handed over before that.</p></div>
        <div style={{ display: 'flex', gap: 10 }}>
          <button className="btn btn-secondary" onClick={() => void refreshList()} disabled={refreshing} aria-busy={refreshing}
            title="Reload this page of invoices with its count and totals">
            <RefreshCw size={15} className={(loading || refreshing) ? 'spin' : ''} /> {refreshing ? 'Refreshing…' : 'Refresh'}</button>
          {liveLabel && <span className="invoice-live-status" data-live={live.state} title={liveTitle} role="status">{liveLabel}</span>}
          {/* canExport is already Owner/Manager only. */}
          {exportProgress && exportProgress.got < exportProgress.all && (
            <span className="invoice-page-busy" role="status" aria-live="polite">
              Preparing export… {exportProgress.got} of {exportProgress.all}
            </span>
          )}
          {canExport && <XeroExportButton
            stores={stores.map(s2 => ({ id: s2.id, name: s2.name }))}
            defaultStoreId={activeStore ?? ''} />}
          {canExport && <PaymentSummaryExport
            stores={stores.map(s2 => ({ id: s2.id, name: s2.name }))}
            defaultStoreId={activeStore ?? ''} />}
          {canExport && <ExcelExportButton
            rows={sorted}
            /* The export covers every matching invoice, not the page on screen.
               Fetched in batches of 500 so a large one cannot be truncated by
               the API row limit — the failure XERO_ROW_LIMIT_FIX.md records. */
            fetchAll={async () => {
              // AFTER-6: each row carries its own payment methods, read for this
              // export; a read that fails stops it. The progress always clears.
              try {
                const all = await fetchAllMatchingInvoices(listQuery,
                  (got, total) => setExportProgress({ got, all: total }));
                return await withPaymentLabels(all);
              } finally {
                setExportProgress(null);
              }
            }}
            filename="invoices" sheetName="Invoices"
            dateOf={(i: Invoice) => i.business_date} dateLabel="Invoice business date" dateTimeZone="Asia/Singapore"
            columns={[
              { header: 'Invoice', value: (i: any) => i.invoice_no },
              { header: 'Date', value: (i: Invoice) => displayInvoiceDate(i) },
              { header: 'Store', value: (i: any) => storeName(i.store_id) },
              { header: 'Customer', value: (i: any) => i.customer_name ?? custName(i.customer_id) },
              { header: 'Total', value: (i: any) => Number(i.total_amount ?? 0) },
              // 409: as the table's column: nothing on a cancelled, refunded or FOC invoice.
              { header: 'Outstanding', value: (i: any) => invoiceListOutstanding(i) },
              { header: 'Net payments held', value: (i: any) => Number(i.paid_amount ?? 0) },
              { header: 'Instalments', value: (i: any) => instalmentText(i, methods) },
              // Kept in step with the table: the export mirrors these columns,
              // and a sheet missing a column the screen shows is confusing.
              { header: 'Payment', value: (i: any) => i.payment_methods_label ?? (payMethodsByInvoice[i.id] ?? []).join(', ') },
              { header: 'Status', value: (i: any) => INVOICE_STATUS_LABELS[i.status as InvoiceStatus] ?? i.status },
            ]} />}
          {/* 540 ("Stock only"): an Inventory Manager makes no invoice; the database refuses it too. */}
          {canMakeInvoices(profile?.role) && <button className="btn btn-primary" onClick={() => { resetCreate(); setCreateOpen(true); }}><Plus size={16} /> New Invoice</button>}
        </div>
      </div>

      {splitSummary && (
        <div className="alert alert-success" style={{ marginBottom: 10, display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 12 }}>
          <div>
            <strong>{splitSummary.invoices.length} invoice{splitSummary.invoices.length === 1 ? '' : 's'} created</strong> from {splitSummary.package_name}
            <div style={{ fontSize: 12.5, marginTop: 4 }}>
              {splitSummary.invoices.map((iv: any) => (
                <div key={iv.invoice_id}>{iv.invoice_no} — {custName(iv.customer_id)} — {money(Number(iv.payment_amount ?? 0))}</div>
              ))}
            </div>
          </div>
          <button className="btn btn-secondary btn-sm" onClick={() => setSplitSummary(null)}>Dismiss</button>
        </div>
      )}

          <div style={{ marginBottom: 10 }}>
            <input value={invSearch} onChange={e => setInvSearch(e.target.value)}
              placeholder="Search invoice number, customer, store, payment method or invoice date…"
              style={{ maxWidth: 460 }} />
            {invSearch && (
              <span style={{ marginLeft: 10, fontSize: 12.5, color: 'var(--text-muted)' }}>
                {/* The count is the whole filtered set, not this page. */}
                {pageTotal} match{pageTotal === 1 ? '' : 'es'}
                {pageLoading && <span className="invoice-page-busy" aria-live="polite"> · loading…</span>}
                <span className="invoice-sort-picker">
                  <label htmlFor="invoice-sort">Sort</label>
                  <select id="invoice-sort" value={sortField}
                    onChange={e => { const v = e.target.value; if (isInvoiceSortField(v)) { setSortField(v); } }}>
                    {INVOICE_SORT_FIELDS.map(f => <option key={f.value} value={f.value}>{f.label}</option>)}
                  </select>
                  <button type="button" className="btn btn-secondary btn-sm"
                    aria-label={sortDir === 'asc' ? 'Sorted ascending, switch to descending' : 'Sorted descending, switch to ascending'}
                    onClick={() => setSortDir(d => (d === 'asc' ? 'desc' : 'asc'))}>
                    {sortDir === 'asc' ? '\u25B2' : '\u25BC'}
                  </button>
                </span>
                <button className="btn btn-secondary btn-sm" style={{ marginLeft: 8 }}
                  onClick={() => setInvSearch('')}>Clear</button>
              </span>
            )}
          </div>
      <div style={{ display: 'flex', gap: 6, marginBottom: 14, flexWrap: 'wrap' }}>
        {statusOptions.map(s => (
          <button key={s} className={`btn btn-sm ${statusFilter === s ? 'btn-primary' : 'btn-secondary'}`} onClick={() => setStatusFilter(s)}>
            {statusFilterLabel(s)}
          </button>
        ))}
      </div>

      {refreshError && (
        <div className="alert alert-warning invoice-refresh-error" role="alert" data-testid="invoice-list-refresh-error">
          <div>
            {refreshError.afterSave
              ? <><strong>{refreshError.afterSave}.</strong> The invoice list could not be refreshed and may still show the earlier state. Do not repeat the action. </>
              : <>The invoice list could not be refreshed and may be out of date. </>}
            <span style={{ color: 'var(--text-muted)' }}>{refreshError.message}</span>
          </div>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => void refreshList()} disabled={refreshing}>
            <RefreshCw size={13} className={refreshing ? 'spin' : ''} /> Try again
          </button>
        </div>
      )}
      <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', marginBottom: 14, alignItems: 'end' }}>
        <label>Date status<select aria-label="Invoice date status" value={dateFilter} onChange={e => {
          const value = e.target.value as typeof dateFilter; setDateFilter(value);
          if (value === 'pending') { setDateFrom(''); setDateTo(''); }
        }}>
          <option value="all">All invoice dates</option><option value="confirmed">Confirmed dates</option>
          <option value="pending">Date from creation only</option>
        </select></label>
        <label>Invoice date from<input aria-label="Invoice date from" type="date" value={dateFrom} max={dateTo || undefined}
          disabled={dateFilter === 'pending'} onChange={e => setDateFrom(e.target.value)} /></label>
        <label>Invoice date to<input aria-label="Invoice date to" type="date" value={dateTo} min={dateFrom || undefined}
          disabled={dateFilter === 'pending'} onChange={e => setDateTo(e.target.value)} /></label>
        <button className="btn btn-secondary btn-sm" onClick={() => { setDateFilter('all'); setDateFrom(''); setDateTo(''); }}>All dates</button>
      </div>
      {rangeInvalid && (
        <p role="alert" data-testid="invoice-date-range-error" style={{ color: 'var(--danger)', fontSize: 12.5, marginTop: -8, marginBottom: 12 }}>
          The "from" date is after the "to" date. Correct the range to filter the list.
        </p>
      )}
      {!rangeInvalid && (dateFrom || dateTo) && dateFilter !== 'pending' && (
        <p data-testid="invoice-date-range-note" style={{ fontSize: 12.5, color: 'var(--text-muted)', marginTop: -8, marginBottom: 12 }}>
          Showing invoices whose recorded invoice date is {dateFrom && dateTo ? `from ${dateFrom.split('-').reverse().join('/')} to ${dateTo.split('-').reverse().join('/')}` : dateFrom ? `on or after ${dateFrom.split('-').reverse().join('/')}` : `on or before ${dateTo.split('-').reverse().join('/')}`}, both ends included.
          Invoices with no recorded date are not shown; choose "Date from creation only" to see those.
        </p>
      )}
      {dateFilter === 'pending' && <p>These invoices show the date they were created, because no separate invoice date was recorded. Received money is reported on the day it was received, so their reporting is unaffected.
        {isOwnerOrManager(profile?.role) && ' Open an invoice and use Edit Invoice or Correct Invoice to enter a verified date.'}</p>}
      <div className="card">
        <div className="table-wrap">
          {pageError ? (
            <div className="empty-state" role="alert">
              <AlertTriangle size={30} style={{ opacity: 0.5 }} />
              <p style={{ fontWeight: 600, marginTop: 8 }}>The invoice list could not be loaded.</p>
              <p style={{ fontSize: 12.5, color: 'var(--text-muted)' }}>{pageError}</p>
              <button className="btn btn-secondary btn-sm" style={{ marginTop: 10 }}
                onClick={() => void loadPage(page)}>
                <RefreshCw size={13} /> Try again
              </button>
            </div>
          )
          : (loading || (pageLoading && sorted.length === 0)) ? <div className="empty-state"><RefreshCw size={24} className="spin" style={{ opacity: 0.4 }} /></div>
          : sorted.length === 0 ? (
            <div className="empty-state">
              <FileText size={32} style={{ opacity: 0.3 }} />
              <p style={{ fontWeight: 600, marginTop: 8 }}>
                {pageTotal === 0 && (debouncedSearch || statusFilter !== 'all' || dateFilter !== 'all' || dateFrom || dateTo)
                  ? 'No invoices match these filters'
                  : 'No invoices yet'}
              </p>
              {pageTotal === 0 && (debouncedSearch || statusFilter !== 'all' || dateFilter !== 'all' || dateFrom || dateTo) && (
                <p style={{ fontSize: 12.5, color: 'var(--text-muted)' }}>
                  Try a different search, or widen the status and date filters.
                </p>
              )}
            </div>
          )
          : (
            <table>
              <thead><tr>
                {([
                  ['invoice_no', 'Invoice', undefined],
                  ['business_date', 'Date', undefined],
                  ['store', 'Store', undefined],
                  ['customer', 'Customer', undefined],
                  ['total', 'Total', 'right'],
                  ['outstanding', 'Outstanding', 'right'],
                ] as [InvoiceSortField, string, 'right' | undefined][]).map(([field, label, align]) => (
                  <th key={field} style={{ textAlign: align }}
                    aria-sort={sortField === field ? (sortDir === 'asc' ? 'ascending' : 'descending') : 'none'}>
                    <button type="button" className="invoice-sort-header" onClick={() => sortBy(field)}
                      title={`Sort by ${label.toLowerCase()}`}>
                      {label}<span aria-hidden="true">{sortIndicator(field)}</span>
                    </button>
                  </th>
                ))}
                <th>Payment</th>
                <th aria-sort={sortField === 'status' ? (sortDir === 'asc' ? 'ascending' : 'descending') : 'none'}>
                  <button type="button" className="invoice-sort-header" onClick={() => sortBy('status')}
                    title="Sort by status">Status<span aria-hidden="true">{sortIndicator('status')}</span></button>
                </th>
                <th></th>
              </tr></thead>
              <tbody>
                {sorted.map(inv => (
                  <tr key={inv.id}>
                    <td><strong style={{ fontFamily: 'var(--font-display)' }}>{inv.invoice_no}</strong>
                      {/* The "Voucher claim" badge is gone (CREATE-18): the list never
                          carried is_voucher_claim, and no invoice has ever had it. */}
                      {eventByInvoice[inv.id] && (
                        <div><span className="badge badge-primary" style={{ fontSize: 10 }} title="Event sale">🎉 {eventByInvoice[inv.id]}</span></div>
                      )}
                      {['draft', 'unpaid', 'partially_paid'].includes(String(inv.status)) && (() => {
                        const b = goodsOutBadge(goodsOutByInvoice[inv.id]);
                        return b ? <div><span className="badge badge-accent" style={{ fontSize: 10 }} title={b.title}
                          data-testid="invoice-goods-out">{b.label}</span></div> : null;
                      })()}</td>
                    <td style={{ fontSize: 12.5, whiteSpace: 'nowrap' }}>{displayInvoiceDate(inv)}</td>
                    <td style={{ fontSize: 12.5 }}>{storeName(inv.store_id)}</td>
                    <td style={{ fontSize: 13 }}>{custName(inv.customer_id)}
                      {(() => {
                        const phone = phoneOf(inv.customer_id);
                        return phone ? <div style={{ fontSize: 12, color: 'var(--text-muted)', whiteSpace: 'nowrap' }}
                          data-testid="invoice-row-customer-phone">{phone}</div> : null;
                      })()}</td>
                    <td style={{ textAlign: 'right', fontWeight: 700 }}>{money(inv.total_amount)}</td>
                    {/* 409: a cancelled, refunded or FOC invoice owes nothing, as on the invoice itself. */}
                    <td style={{ textAlign: 'right', color: invoiceListOutstanding(inv) > 0 ? 'var(--accent)' : 'var(--success)' }}
                      title={`Paid ${money(inv.paid_amount)}`} data-testid="invoice-row-outstanding">
                      {money(invoiceListOutstanding(inv))}
                    </td>
                    <td style={{ fontSize: 12.5 }}>
                      {(payMethodsByInvoice[inv.id] ?? []).length > 0
                        ? (payMethodsByInvoice[inv.id] ?? []).join(', ')
                        : payMethodsUnread.has(inv.id)
                        ? <span style={{ color: 'var(--text-muted)' }} title="The payment methods could not be read. Press Refresh."
                            data-testid="invoice-row-payments-unread">Not read</span>
                        : <span style={{ color: 'var(--text-muted)' }}>—</span>}
                    </td>
                    <td><StatusBadge s={inv.status} /></td>
                    <td>
                      <div style={{ display: 'flex', gap: 4 }}>
                        <button className="btn btn-secondary btn-sm" onClick={() => openDetail(inv)}><Eye size={13} /> View</button>
                        {/* 417 (CREATE-14): only where a delete can succeed, a draft or
                            unpaid invoice with nothing paid. Anything else is undone
                            with Refund / Cancel. The row does not say if it is a
                            top-up or an exchange: askDelete reads that first. */}
                        {canDeleteInvoice(inv as any) && (
                          <button className="btn btn-danger btn-sm btn-icon" onClick={() => void askDelete(inv)}
                            aria-label={`Delete invoice ${inv.invoice_no}`} title="Delete this invoice (a short reason is needed)">
                            <Trash2 size={13} /></button>
                        )}
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}

          {/* Paging sits below the rows whether or not this page has any, so a
              viewer stranded past the end by a filter can still step back. */}
          {!pageError && pageTotal > 0 && (
            <div className="invoice-paging">
              <div className="invoice-paging-count" aria-live="polite">
                {(() => {
                  const first = (page - 1) * pageSize + 1;
                  const last = Math.min(page * pageSize, pageTotal);
                  return `${first}–${last} of ${pageTotal}`;
                })()}
                {pageSummary.matching > 0 && (
                  <span className="invoice-paging-sum">
                    {' · '}{money(pageSummary.total_amount)} total
                    {/* 409: how much of that total is cancelled or refunded (nothing is owed on it). */}
                    {Number(pageSummary.closed_total ?? 0) > 0 && (
                      <span data-testid="invoice-paging-closed">{` (${money(Number(pageSummary.closed_total))} of it cancelled or refunded)`}</span>)}
                    {pageSummary.outstanding > 0 && `, ${money(pageSummary.outstanding)} outstanding`}
                  </span>
                )}
              </div>
              <div className="invoice-paging-controls">
                <label htmlFor="invoice-page-size">Per page</label>
                <select id="invoice-page-size" value={pageSize}
                  onChange={e => setPageSize(Number(e.target.value))}>
                  <option value={25}>25</option>
                  <option value={50}>50</option>
                  <option value={100}>100</option>
                </select>
                <button type="button" className="btn btn-secondary btn-sm"
                  disabled={page <= 1 || pageLoading}
                  onClick={() => setPage(p => Math.max(1, p - 1))}>Previous</button>
                <span className="invoice-paging-where">
                  Page {page} of {Math.max(1, pageCount)}
                </span>
                <button type="button" className="btn btn-secondary btn-sm"
                  disabled={page >= pageCount || pageLoading}
                  onClick={() => setPage(p => p + 1)}>Next</button>
              </div>
            </div>
          )}
        </div>
      </div>


      {createOpen && (
        <Modal title={editingPaid ? "Correct Invoice" : editingInvoiceId ? "Edit Invoice" : "New Invoice"} wide confirmClose onClose={closeEditor}
          footer={<><button className="btn btn-secondary" onClick={closeEditor}>Cancel</button>{!splitMode && !correctionPreview && <button className="btn btn-primary" onClick={() => void handleCreate()} disabled={cSaving || previewing}>{previewing ? 'Checking…' : cSaving ? 'Saving…' : editingInvoiceId ? 'Review Changes' : 'Create Invoice'}</button>}</>}>
          <div className="form-grid">
          {/* CREATE-5: locked while its summary is open, so what is saved is
              what was reviewed. Back to the form unlocks it. */}
          <fieldset className="form-grid invoice-editor invoice-editor-lock" disabled={!!correctionPreview}
            data-testid="invoice-editor">
            {editingInvoiceId && editConflict && (
              <div className="alert alert-warning" role="alert" data-testid="invoice-edit-conflict" style={{ marginBottom: 0, display: 'block' }}>
                <strong>This invoice was changed by another user or tab while you were editing it.</strong>{' '}
                Your entries are kept. Review the current invoice before saving, so their change is not overwritten unseen.
                {!editConflict.fresh ? (
                  <div style={{ display: 'flex', gap: 8, marginTop: 8, flexWrap: 'wrap' }}>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => void reviewEditConflict()} disabled={editConflict.loading}>
                      {editConflict.loading ? 'Loading…' : 'Review the current invoice'}
                    </button>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => void discardAndReopen()}>Discard my entries and reopen</button>
                  </div>
                ) : (
                  <div style={{ marginTop: 8 }}>
                    <table className="invoice-conflict-table">
                      <thead><tr><th></th><th>When you opened it</th><th>Now</th></tr></thead>
                      <tbody>
                        {conflictRows(editBaseRef.current, editConflict.fresh).map(r => (
                          <tr key={r.label} style={{ fontWeight: r.changed ? 700 : 400 }}>
                            <td>{r.label}</td><td>{r.before}</td><td>{r.after}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                    <div style={{ display: 'flex', gap: 8, marginTop: 8, flexWrap: 'wrap', alignItems: 'center' }}>
                      {editConflict.reviewed
                        ? <span>Reviewed. Saving now applies your entries over the invoice as it is now.</span>
                        : <button type="button" className="btn btn-primary btn-sm" onClick={continueAfterReview}>I have reviewed it — keep my entries</button>}
                      <button type="button" className="btn btn-secondary btn-sm" onClick={() => void discardAndReopen()}>Discard my entries and reopen</button>
                    </div>
                  </div>
                )}
              </div>
            )}
            {/* The user, 17 Nov 2026: the audited notice and the reason are not
                at the top of a correction; Save the correction asks for them
                (the reason window). Staff still see, before they start, what
                stays with an Owner or Manager: one small note. */}
            {staffCorrection && (
              <p data-testid="staff-correction-note" style={{ fontSize: 12, color: 'var(--text-muted)', margin: 0 }}>
                You can change the lines and quantities, the customer, the referrer, the service staff, a
                payment’s method, the date and the notes. Prices, payment amounts and dates, removing or
                splitting a payment, and the store stay with an Owner or Manager.
              </p>
            )}
            {correctingExchange && <ExchangeCorrectionNote />}
            {/* 416 rule 3: never after today in Singapore, and a date once set
                cannot be cleared (CREATE-11). */}
            <label>Invoice business date<input type="date" value={cBusinessDate} max={singaporeToday()}
              min={exchangeDates && !exchangeDates.fixed ? exchangeDates.min : undefined} disabled={!!exchangeDates?.fixed}
              required={!editingInvoiceId || !!editBaseRef.current?.business_date}
              onChange={e => setCBusinessDate(e.target.value)} /></label>
            {exchangeDates && <p data-testid="exchange-date-hint" style={{ fontSize: 12, margin: '-4px 0 0', color: 'var(--text-muted)' }}>{exchangeDates.hint}</p>}
            {/* A missing historical date stays missing. Filling it with today to
                silence this would invent the date the sale happened on. */}
            {editingInvoiceId && !cBusinessDate && !editBaseRef.current?.business_date && !exchangeDates?.fixed && <p>This legacy invoice’s business date is pending review. Enter the date the sale actually happened; it is not filled in for you.</p>}
            {editingInvoiceId && !cBusinessDate && !!editBaseRef.current?.business_date && (
              <p role="alert" style={{ color: 'var(--danger)' }}>Keep the invoice date; it cannot be cleared.</p>
            )}
            {/* The instalment arrangement moved to Record Payment for a new
                invoice. On a correction it stays here, in the payment part of
                the form, so saved values can be seen and edited. */}
            {editingPaid && !correctingFoc && <InstalmentFields value={cInstalment} onChange={setCInstalment} methods={methods} />}
            {/* 456 (the Owner, 22 Oct 2026): two notes. The printed one is on
                every copy, above the signatures; the internal one never prints
                (it also holds what the system writes: website order and
                Stripe ids, exchange and top-up reasons, late-fee and
                voucher-claim references). */}
            <label>Note printed on the invoice
              <textarea data-testid="invoice-print-note" value={cPrintNote} maxLength={PRINT_NOTE_MAX}
                onChange={e => setCPrintNote(e.target.value.slice(0, PRINT_NOTE_MAX))} />
            </label>
            <p data-testid="invoice-print-note-hint" style={{ fontSize: 12, margin: '-4px 0 0', color: 'var(--text-muted)' }}>
              The customer sees it: it prints on the customer and office copies, the PDF and the image, above the signatures. {cPrintNote.length}/{PRINT_NOTE_MAX}
            </p>
            <label>Internal notes (not printed)<textarea data-testid="invoice-internal-notes" value={cNotes} onChange={e => setCNotes(e.target.value)} /></label>

            {editingPaid && (
              <div className="form-grid-2">
                {/* Referrer: add one that was missed, change it, or clear it. */}
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Referrer / affiliate</label>
                  {/* 528: Staff see it read only (correct_invoice refuses them a change). */}
                  {mayChangeInvoiceAffiliate(profile?.role) ? (<>
                  <SearchSelect placeholder="None — search name, phone or email…"
                    emptyLabel="No affiliate matches"
                    value={cAffiliate}
                    onChange={v => { setCAffiliate(v); setAffTouched(true); }}
                    options={affiliateOptions.map((a: any) => ({
                      value: a.affiliate_id,
                      label: a.full_name,
                      sublabel: [a.phone, a.email].filter(Boolean).join(' · ') || undefined,
                      search: `${a.full_name} ${a.phone ?? ''} ${a.email ?? ''}`,
                    }))} />
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    Changing this reverses the affiliate commission and re-earns it for whoever is
                    selected here.
                  </div>
                  </>) : (<>
                  <div data-correction-affiliate-readonly style={{ fontSize: 13 }}>
                    {cAffiliate
                      ? (affiliateOptions.find((a: any) => a.affiliate_id === cAffiliate)?.full_name ?? 'An affiliate who is no longer active')
                      : 'None chosen for this invoice'}
                  </div>
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>{INVOICE_AFFILIATE_LOCKED_HINT}</div>
                  </>)}
                </div>

                {/* Who raised it. Owner only: this changes what the printed
                    document says about who served the customer. */}
                {isOwner(profile?.role) && (
                  <div className="form-group" style={{ marginBottom: 0 }}>
                    <label>Raised by</label>
                    <select value={cCreatedBy} onChange={e => setCCreatedBy(e.target.value)}>
                      <option value="">— Unchanged —</option>
                      {profiles
                        .filter(u => u.is_active !== false && (!correctingExchange || mayRaiseExchange(u.role)))
                        .map(u => (
                          <option key={u.id} value={u.id}>
                            {u.full_name}{u.role ? ` · ${u.role.replace(/_/g, ' ')}` : ''}
                          </option>
                        ))}
                    </select>
                    <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                      Changes the staff signature on the printed invoice. Commission is unaffected —
                      it follows the store's staff, not this field. The person must work at this store.
                    </div>
                  </div>
                )}

                {/* Payments: amount, date received and method — or a receipt that
                    should never have been recorded. Wallet-credit payments are
                    corrected from the payment list, which checks the credit lots. */}
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Payment{paymentsBeforeEdit.length > 1 ? 's' : ''}</label>
                  {paymentsBeforeEdit.length === 0 ? (
                    <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>No payments recorded.</div>
                  ) : paymentsBeforeEdit.map(p2 => {
                    const e = payEdits[p2.id];
                    const setEdit = (patch: Partial<PayEdit>) => setPayEdits(m => ({ ...m, [p2.id]: { ...m[p2.id], ...patch } }));
                    if (!e) return (
                      <div key={p2.id} style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 5 }}>
                        <span style={{ flex: '0 0 84px', fontSize: 12.5, fontWeight: 600, fontVariantNumeric: 'tabular-nums' }}>
                          {money(Number(p2.amount))}
                        </span>
                        <span style={{ flex: 1, fontSize: 12.5, color: 'var(--text-muted)' }}>
                          {paymentLabel(p2) || '—'} — wallet credit; corrected from the payment list, not here
                        </span>
                      </div>
                    );
                    const setPart = (idx: number, patch: Partial<PayPart>) =>
                      setEdit({ parts: e.parts.map((x, j) => j === idx ? { ...x, ...patch } : x) });
                    const activeOptions = methods.filter(m => !(m as any).is_wallet_credit).map(m => ({ value: m.id, label: m.name }));
                    // A method deactivated since the payment still shows by name, so the row is not blank.
                    const methodOptionsFor = (id: string) => !id || activeOptions.some(o => o.value === id) ? activeOptions
                      : [...activeOptions, { value: id, label: `${printedMethod(id) || 'Payment method'} (no longer active)` }];
                    return (
                      <div key={p2.id} style={{ marginBottom: 6 }}>
                        {e.parts.map((part, idx) => (
                          // CREATE-13: a class, not an inline grid, so a phone gets two
                          // columns and Remove stays on the screen.
                          <div key={idx} className="invoice-correction-payment-part" style={{ opacity: e.remove ? 0.55 : 1 }}>
                            {/* 377: staff change only the method; the amount and the
                                date stay as recorded. */}
                            <input type="number" min="0.01" step="0.01" aria-label="Payment amount" value={part.amount}
                              disabled={e.remove || staffCorrection}
                              title={staffCorrection ? 'Only an Owner or Manager can change a payment’s amount' : undefined}
                              onChange={ev => setPart(idx, { amount: ev.target.value })} />
                            {/* AFTER-16: never after today in Singapore (416 refuses it). */}
                            <input type="date" aria-label="Date received" value={part.date} max={singaporeToday()}
                              disabled={e.remove || staffCorrection}
                              title={staffCorrection ? 'Only an Owner or Manager can change the date a payment was received' : undefined}
                              onChange={ev => setPart(idx, { date: ev.target.value })} />
                            <div className="invoice-correction-payment-method">
                              {e.remove
                                ? <span style={{ fontSize: 12.5 }}>{printedMethod(part.payment_method_id) || '—'}</span>
                                : <InvoiceSearchSelect value={part.payment_method_id} onChange={id => setPart(idx, { payment_method_id: id })}
                                    options={methodOptionsFor(part.payment_method_id)} />}
                            </div>
                            {staffCorrection ? <span className="invoice-correction-payment-action" /> : idx === 0 ? (
                              <button type="button" className="btn btn-secondary btn-sm invoice-correction-payment-action" onClick={() => setEdit({ remove: !e.remove })}
                                title={e.remove ? 'Keep this payment' : 'This receipt was recorded by mistake'}>
                                {e.remove ? 'Keep' : 'Remove'}
                              </button>
                            ) : (
                              <button type="button" className="btn btn-secondary btn-sm invoice-correction-payment-action" aria-label="Drop this part"
                                onClick={() => setEdit({ parts: e.parts.filter((_, j) => j !== idx) })}>✕</button>
                            )}
                          </div>
                        ))}
                        {!e.remove && !staffCorrection && (
                          <div style={{ display: 'flex', gap: 10, alignItems: 'center', marginTop: 2 }}>
                            {/* Part of this money came through another method: add a
                                part. Each part becomes a replacement of this receipt. */}
                            <button type="button" className="btn btn-secondary btn-sm"
                              title="Part of this payment came through another method"
                              onClick={() => setEdit({ parts: [...e.parts, { amount: '', date: e.parts[0].date, payment_method_id: e.parts[0].payment_method_id }] })}>
                              + Split across methods
                            </button>
                            {e.parts.length > 1 && (
                              <span style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
                                {e.parts.length} parts totalling {money(e.parts.reduce((sum, x) => sum + (Number(x.amount) || 0), 0))} replace this {money(Number(p2.amount))} receipt.
                              </span>
                            )}
                          </div>
                        )}
                        {e.remove && (
                          <div style={{ fontSize: 11, color: 'var(--danger)', marginTop: 3 }}>
                            Recorded by mistake: this receipt is reversed with the correction’s reason. No refund is recorded, because no money goes back.
                          </div>
                        )}
                      </div>
                    );
                  })}
                  {paymentsBeforeEdit.length > 0 && (() => {
                    // The same arithmetic the preview does, against the form's live total.
                    const kept = paymentsBeforeEdit.reduce((sum, p2) => {
                      const e = payEdits[p2.id];
                      if (!e) return sum + Number(p2.amount);
                      return e.remove ? sum : sum + e.parts.reduce((t, x) => t + (Number(x.amount) || 0), 0);
                    }, 0);
                    const total = previewTotal;
                    const verdict = kept > total + 0.004
                      ? `the invoice stays paid and ${money(kept - total)} shows as refund due`
                      : kept > 0 && kept >= total - 0.004
                        ? 'which still settles the invoice'
                        : kept > 0
                          ? `the invoice ${statusBeforeEdit === 'partially_paid' ? 'stays' : 'goes back to'} partially paid with ${money(total - kept)} outstanding`
                          : 'no payment is left, so the invoice goes back to unpaid';
                    return (
                      <div style={{ fontSize: 12, marginTop: 4, fontVariantNumeric: 'tabular-nums' }}>
                        Payments will total <strong>{money(kept)}</strong> of {money(total)} — {verdict}.
                      </div>
                    );
                  })()}
                  {staffCorrection ? (
                    <div data-testid="staff-payment-note" style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                      You can change the method a payment was made with. Its amount and date, removing it as
                      recorded by mistake, and splitting it across methods are for an Owner or Manager.
                    </div>
                  ) : (
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    The original receipt stays in history: a change to the amount or date records a reversal and a
                    replacement with the correction’s reason, and no refund. Benefits already issued at payment stay issued.
                  </div>
                  )}
                </div>
              </div>
            )}
            {quickCustomerFor && (
        <QuickCustomerModal
          onCreated={(id) => {
            // Only the selector that opened this changes. The invoice draft —
            // lines, prices, promotions, staff, dates, notes — is untouched.
            if (quickCustomerFor.target === 'invoice') setCCustomer(id);
            setQuickCustomerFor(null);
            void refreshCustomer(id);
          }}
          onPickedExisting={(id) => {
            if (quickCustomerFor.target === 'invoice') setCCustomer(id);
            setQuickCustomerFor(null);
            void refreshCustomer(id);
          }}
          onClose={() => setQuickCustomerFor(null)}
        />
      )}
            {cErr &&<div className="alert alert-danger" style={{ marginBottom: 0 }}><span>⚠</span><div>{cErr}</div></div>}
            {stockReviewFor && editingInvoiceId === stockReviewFor && (
              <InvoiceStockEvidenceReview invoiceId={stockReviewFor}
                onCancel={() => setStockReviewFor(null)}
                onResolved={() => {
                  // The snapshot exists now. Clear the refusal and let the same
                  // Review Changes go through the ordinary protected correction.
                  setStockReviewFor(null);
                  // CREATE-19 (d): the buttons are Review Changes, then Save the correction.
                  setCErr('The original records are now on file. Press Review Changes again to apply the correction.');
                }} />
            )}
            <div className="form-grid-2">
              <div className="form-group">
                <label>Store *</label>
                {/* Staff assigned to a single store see it fixed, as before.
                    Assigned to several, they choose among exactly those. */}
                {editingPaid && !isStaff ? (
                  <>
                    <select value={cStore} onChange={e => setCStore(e.target.value)} disabled={correctingExchange}>
                      {storeOptions.map(s2 => <option key={s2.id} value={s2.id}>{s2.name}</option>)}
                    </select>
                    <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                      {correctingExchange ? 'The goods of the exchange came back to this store and left from there.'
                        : 'Moving the invoice returns its stock to the current store and takes it from the new one.'}
                    </div>
                  </>
                ) : isStaff && myStores.length <= 1 ? (
                  <input value={myStores[0]?.store_name
                    ?? stores.find(s => s.id === (assignedStoreId ?? ''))?.name
                    ?? 'No store assigned'} disabled style={{ background: 'var(--surface-2)' }} />
                ) : (
                  <select value={activeStore} disabled={!!editingInvoiceId && !isOwnerOrManager(profile?.role)}
                    title={editingInvoiceId ? "The store cannot be changed on an existing invoice" : undefined}
                    onChange={e => { setCStore(e.target.value); if (!editingInvoiceId) setCLines([{ kind: 'product', product_id: '', voucher_id: '', promotion_id: '', quantity: 1, line_voucher_id: '', selections: {} }]); }}>
                    {(!isStaff || staffMustChooseStore) && <option value="">— Select store —</option>}
                    {storeOptions.map(s => <option key={s.id} value={s.id}>{s.name}</option>)}
                  </select>
                )}
                {isStaff && myStores.length > 1 && !staffCorrection && (
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    You are assigned to {myStores.length} stores, so none is chosen for you.
                    The invoice, its prices and its stock all belong to the one you select here.
                  </div>
                )}
                {staffCorrection && (
                  <div data-testid="staff-store-note" style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    Only an Owner or Manager can move an invoice to another store.
                  </div>
                )}
              </div>
              <div className="form-group">
                <label>Customer *</label>
                <div className="customer-with-add">
                  <CustomerSearchSelect value={cCustomer} onChange={v => { setCCustomer(v); setCLines(ls => ls); }} />
                  {/* W4-B04-IM-ADD-CUSTOMER (the Owner, 18 Oct 2026): not for
                      Inventory Managers, who pick a customer already on file. */}
                  {canAddCustomer(profile?.role) && (
                    <button type="button" className="btn btn-secondary btn-sm"
                      onClick={() => setQuickCustomerFor({ target: 'invoice' })}>
                      <Plus size={13} aria-hidden="true" /> Add customer
                    </button>
                  )}
                </div>
              </div>
            </div>
            {issuedHeaderBefore && (issuedHeaderBefore.customer !== cCustomer || issuedHeaderBefore.store !== cStore) && <div className="alert alert-info">
              <p><strong>This invoice issued benefits.</strong> They move with the customer unless
                you say otherwise. The review summary lists exactly what moves before anything is
                saved.</p>
              <div className="benefit-options" role="radiogroup" aria-label="What happens to the benefits">
                <label className={`benefit-option${benefitAction === 'transfer' ? ' picked' : ''}`}>
                  <input type="radio" name="benefit-action" value="transfer"
                    checked={benefitAction === 'transfer'}
                    onChange={() => { setBenefitAction('transfer'); setIssuedRecipientsConfirmed(true); }} />
                  <span>
                    <strong>Move the unused benefits to the new customer</strong>
                    <span className="benefit-option-note">
                      Only the unused benefits this invoice issued. Anything already used stays with
                      whoever used it, and a partly used benefit stops the correction for review.
                    </span>
                  </span>
                </label>
                <label className={`benefit-option${benefitAction === 'keep' ? ' picked' : ''}`}>
                  <input type="radio" name="benefit-action" value="keep"
                    checked={benefitAction === 'keep'}
                    onChange={() => { setBenefitAction('keep'); setIssuedRecipientsConfirmed(true); }} />
                  <span>
                    <strong>Keep the benefits with who holds them now</strong>
                    <span className="benefit-option-note">
                      Only the invoice's customer changes. The invoice still finds these benefits for
                      refunds and later corrections, so the two will differ on screen.
                    </span>
                  </span>
                </label>
              </div>
            </div>}
            {cCustomer && (() => {
              // 572: not where the invoice has a choice of its own (an affiliate, or "None"), or one was just made here.
              const saved: any = editingInvoiceId ? editConflict?.fresh ?? editBaseRef.current : null;
              if (editingInvoiceId && (affTouched || saved?.affiliate_id || saved?.affiliate_selection_explicit)) return null;
              const cust = customerOf(cCustomer);
              const referrer = cust?.referred_by ? customerOf(cust.referred_by) : null;
              return (
                <div className="alert alert-info" style={{ marginBottom: 0 }}>
                  <span>ℹ️</span>
                  <div>{referrer
                    ? <>Commission referrer: <strong>{referrer.full_name}</strong> earns Tier 1 on this invoice{referrer.referred_by ? ', and their referrer earns Tier 2.' : '.'}</>
                    : <>This customer has no referrer set, so no commission will be earned. You can set a referrer on the Customers page.</>}</div>
                </div>
              );
            })()}


            {effectiveStore && (
              <div>
                <label>Served by <span style={{ fontWeight: 400, color: 'var(--text-muted)' }}>— select everyone who served this customer (Owner / Manager / Staff)</span></label>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 6 }}>
                  {serviceStaffOptions.length === 0 && <span style={{ fontSize: 12.5, color: 'var(--text-muted)' }}>No eligible staff found.</span>}
                  {[...serviceStaffOptions.map(p => ({ id: p.id, name: p.full_name, note: '' })), ...servedByFormer].map(s => {
                    const on = cServiceStaff.includes(s.id);
                    return (
                      <button key={s.id} type="button"
                        className={`btn btn-sm ${on ? 'btn-primary' : 'btn-secondary'}`}
                        onClick={() => setCServiceStaff(prev => on ? prev.filter(x => x !== s.id) : [...prev, s.id])}>
                        {on ? '✓ ' : ''}{s.name}{s.note}
                      </button>
                    );
                  })}
                </div>
                {formerTakenOff.length > 0 && <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 6 }}>Once you save without {formerTakenOff.map(s => s.name).join(' and ')}, they cannot be added to this invoice again.</div>}
                {cServiceStaff.length > 0 && <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 6 }}>Staff commission will be split equally among {cServiceStaff.length} selected once the invoice is paid.</div>}
              </div>
            )}

            {/* ---- Multi-customer Credit Package / Premium Bundle split ---- */}
            {splitLineId && !editingInvoiceId && effectiveStore && (
              <div className="form-group">
                <label>Customer Allocation</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button type="button" className={`btn btn-sm ${!splitMode ? 'btn-primary' : 'btn-secondary'}`} onClick={() => setSplitMode(false)}>Single Customer</button>
                  <button type="button" className={`btn btn-sm ${splitMode ? 'btn-primary' : 'btn-secondary'}`}
                    disabled={!splitOnly}
                    title={splitOnly ? '' : 'Remove other invoice items first'}
                    onClick={() => { if (splitOnly) setSplitMode(true); }}>Split Across Customers</button>
                </div>
                {!splitOnly && <div className="alert alert-warning" style={{ marginTop: 6, marginBottom: 0 }}>Multi-customer splitting cannot be used while other invoice items are present. Remove the other items first.</div>}
              </div>
            )}

            {splitMode && splitOnly && effectiveStore && splitKind === 'credit_package' && (
              <CreditPackageSplitPanel
                storeId={effectiveStore}
                creditPackageId={creditPkgLineId}
                serviceStaff={cServiceStaff}
                affiliateId={cAffiliate || null}
                notes={null}
                onCreated={handleSplitCreated}
                onCancel={() => setSplitMode(false)}
              />
            )}

            {splitMode && splitOnly && effectiveStore && splitKind === 'premium_bundle' && (
              <PremiumBundleSplitPanel
                storeId={effectiveStore}
                bundleId={bundleLineId}
                serviceStaff={cServiceStaff}
                affiliateId={cAffiliate || null}
                notes={null}
                onCreated={handleSplitCreated}
                onCancel={() => setSplitMode(false)}
              />
            )}

            {!splitMode && (<ExchangeLines locked={correctingExchange}>
            {effectiveStore && (
              <div>
                <label>Items <span style={{ fontWeight: 400, color: 'var(--text-muted)' }}>— products and services (priced at this store) or sellable vouchers</span></label>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8, marginTop: 6 }}>
                  {cLines.map((line, i) => {
                    const price = lineUnit(line);
                    return (
                    <React.Fragment key={i}>
                      <div className="invoice-editor-line" style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                        {/* 150 px holds the longest category, Premium Bundle (the user, 10 Nov
                            2026: Special Product was cut short at 130 px). */}
                        <select value={isServiceLine(line) ? 'service' : isConsignmentLine(line) ? 'consignment' : isClassLine(line) ? 'class' : line.kind} onChange={e => setCLines(ls => ls.map((l, j) => j === i ? { ...l, invoice_item_id: undefined, unit_price: undefined, saved_topup: undefined, kind: (e.target.value === 'service' ? 'product' : e.target.value === 'consignment' ? 'special_product' : e.target.value === 'class' ? 'voucher' : e.target.value) as LineDraft['kind'], as_service: e.target.value === 'service', as_consignment: e.target.value === 'consignment', as_class: e.target.value === 'class', product_id: '', voucher_id: '', promotion_id: '', therapy_package_id: '', therapy_service_id: '', therapy_service_name: '',
                            special_product_id: '', rental_rate_type: 'day', rental_periods: 1,
                            credit_package_id: '', premium_bundle_id: '', bundle_voucher_selection: {},
                            event_ticket_option_id: '', event_days: [],
                            attendees: e.target.value === 'event_ticket' ? [firstTicketPerson()] : [],
                            ...(e.target.value === 'event_ticket' ? { quantity: 1 } : {}),
                            // Another kind of line starts without a discount.
                            discount: '', foc_quantity: 0, foc_reason_id: '', foc_reason: '', foc_all: false, line_voucher_id: '',
                            discount_amount: '', discount_percent: '', discount_reason: '', discount_untyped: false,
                            // CREATE-4: another kind of line keeps no promotion picks.
                            selections: {},
                            // CREATE-17: today in Singapore, not the UTC day.
                            rental_start_date: singaporeToday(), rental_return_date: '' } : l))} style={{ width: 150 }}>
                          <option value="product">Product</option>
                          {products.some(isService) && <option value="service">Service</option>}
                          <option value="voucher">Voucher</option>
                          {(classVouchers.length > 0 || isClassLine(line)) && <option value="class">Class</option>}
                          <option value="promotion">Promotion</option>
                          {(therapyPackages.length > 0 || therapyServices.length > 0) && <option value="therapy">Therapy</option>}
                          {creditPkgs.length > 0 && <option value="credit_package">Credit Package</option>}
                          {creditBundles.length > 0 && <option value="premium_bundle">Premium Bundle</option>}
                          {(specialProducts.some((sp: any) => !sp.is_consignment) || (line.kind === 'special_product' && !isConsignmentLine(line)))
                            && <option value="special_product">Special Product</option>}
                          {(specialProducts.some((sp: any) => sp.is_consignment) || isConsignmentLine(line))
                            && <option value="consignment">Consignment</option>}
                          {specialProducts.length > 0 && <option value="rental">Rental</option>}
                          {(ticketOptions.length > 0 || line.kind === 'event_ticket') && <option value="event_ticket">Event ticket</option>}
                        </select>
                        {(line.kind === 'special_product' || line.kind === 'rental') ? (
                          <div style={{ flex: 1, minWidth: 0 }}>
                            <SearchSelect value={line.special_product_id ?? ''}
                              onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, { special_product_id: v }) : l))}
                              placeholder={isConsignmentLine(line) ? 'Search consignment product…' : 'Search special product…'}
                              options={specialProducts
                                .filter((sp: any) => line.kind === 'special_product'
                                  ? Number(sp.sale_price) > 0 && !!sp.is_consignment === isConsignmentLine(line)
                                  : (Number(sp.rate_day) > 0 || Number(sp.rate_week) > 0
                                     || Number(sp.rate_month) > 0 || Number(sp.rate_year) > 0))
                                .map((sp: any) => ({
                                  value: sp.id,
                                  label: line.kind === 'special_product'
                                    ? `${sp.name} — ${money(Number(sp.sale_price))}`
                                    : sp.name,
                                  sublabel: line.kind === 'rental' ? `${sp.sku ?? ''} · ${['day','week','month','year'].filter(k => Number(sp[`rate_${k}`]) > 0).map(k => `${k}: ${money(Number(sp[`rate_${k}`]))}`).join(' · ')}`
                                    : sp.is_consignment ? `${sp.sku ?? ''} · ${suppliersText(sp)}` : sp.sku,
                                  // A consignment product is found by its supplier too.
                                  search: `${sp.name} ${sp.sku ?? ''}${line.kind === 'special_product' && sp.is_consignment ? ` ${suppliersText(sp)}` : ''}`,
                                  searchPrices: line.kind === 'special_product' ? [sp.sale_price] : ['day','week','month','year'].map(k => Number(sp[`rate_${k}`]) > 0 ? sp[`rate_${k}`] : null),
                                }))} />
                            {/* 497: on a settled invoice the special sales follow their corrected line. */}
                            {line.kind === 'special_product' && editingInvoiceId && editingPaid && line.invoice_item_id && (
                              <div className="correction-hint" data-testid="special-follows-hint" style={{ marginTop: 6, fontSize: 11 }}>
                                {SPECIAL_FOLLOWS_HINT}</div>)}
                            {line.kind === 'rental' && line.special_product_id && (
                              <div style={{ display: 'flex', gap: 6, marginTop: 6, flexWrap: 'wrap', alignItems: 'flex-end' }}>
                                <div style={{ flex: '0 0 100px' }}>
                                  <div style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>Rate</div>
                                  <select value={line.rental_rate_type ?? 'day'}
                                    onChange={e => setCLines(ls => ls.map((l, j) => j === i ? withRentalDueBack(l, withCatalogueItem(l, { rental_rate_type: e.target.value as any })) : l))}>
                                    {(() => {
                                      const sp = specialProducts.find((x: any) => x.id === line.special_product_id);
                                      const avail = (['day','week','month','year'] as const)
                                        .filter(rt => Number(sp?.[`rate_${rt}`] ?? 0) > 0);
                                      return avail.length > 0
                                        ? avail.map(rt => <option key={rt} value={rt}>Per {rt}</option>)
                                        : <option value="">No rental rate set</option>;
                                    })()}
                                  </select>
                                </div>
                                <div style={{ flex: '0 0 80px' }}>
                                  <div style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>Periods</div>
                                  <input type="number" min={1} value={line.rental_periods ?? 1}
                                    onChange={e => setCLines(ls => ls.map((l, j) => j === i
                                      ? withRentalDueBack(l, withCatalogueItem(l, { rental_periods: Math.min(Math.max(1, Math.floor(+e.target.value || 1)), 3650) })) : l))} />
                                </div>
                                <div style={{ flex: '0 0 140px' }}>
                                  <div style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>From</div>
                                  <input type="date" value={line.rental_start_date ?? ''}
                                    onChange={e => setCLines(ls => ls.map((l, j) => j === i ? withRentalDueBack(l, { ...l, rental_start_date: e.target.value }) : l))} />
                                </div>
                                <div style={{ flex: '0 0 140px' }}>
                                  <div style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>Due back</div>
                                  <input type="date" value={line.rental_return_date ?? ''} min={line.rental_start_date}
                                    onChange={e => setCLines(ls => ls.map((l, j) => j === i ? { ...l, rental_return_date: e.target.value } : l))} />
                                </div>
                                {/* 458: blank, the database gives the start plus the periods by rate type. */}
                                {blankDueBackHint(line) && (
                                  <div className="correction-hint" data-testid="rental-due-back-hint" style={{ flexBasis: '100%', fontSize: 11 }}>
                                    {blankDueBackHint(line)}</div>)}
                                {/* 458: on a settled invoice the rental follows its corrected line. */}
                                {editingInvoiceId && editingPaid && line.invoice_item_id && (
                                  <div className="correction-hint" data-testid="rental-follows-hint" style={{ flexBasis: '100%', fontSize: 11 }}>
                                    {RENTAL_FOLLOWS_HINT}</div>)}
                              </div>
                            )}
                          </div>
                        ) : line.kind === 'event_ticket' ? (
                          <SearchSelect style={{ flex: 1 }} placeholder="Search event or ticket…"
                            value={line.event_ticket_option_id ?? ''}
                            onChange={v => setCLines(ls => ls.map((l, j) => {
                              if (j !== i) return l;
                              const o = ticketOption(v);
                              // A ticket covering every day of its event takes them all.
                              const all = o ? o.days.map(d => d.day) : [];
                              // The same option again keeps the saved price and days.
                              const next = withCatalogueItem(l, { event_ticket_option_id: v }, { unit_price: undefined,
                                event_days: o && o.days_count === all.length ? all : [] });
                              // 561: an upgrade's people are chosen, not typed; and it takes no discount. A Standard ticket takes FOC only, for everyone on it.
                              const people = peopleForTicket(next.attendees ?? [], ticketKind(l), o?.kind, firstTicketPerson);
                              const named = people === next.attendees ? next : { ...next, attendees: people, quantity: Math.max(1, people.length) };
                              return onePrice(named) ? wholeFoc(keepAllowedDiscount(named)) : named;
                            }))}
                            options={[...ticketOptions, ...keptTicketOptions.filter(k => !ticketOptions.some(o => o.option_id === k.option_id))].map(o => ({
                              value: o.option_id,
                              label: `🎟 ${o.event_name} — ${o.option_name}${o.kind === 'vip' ? ' (VIP)' : ''}${o.unit_price ? ` — ${money(o.unit_price)}${o.early_bird ? ' (early bird)' : ''}` : ' (saved)'}`,
                              sublabel: `${o.days.map(d => shortDay(d.day)).join(', ')} · ${o.kind === 'standard' ? 'any or all of the days, once per person'
                                : o.kind === 'upgrade' ? 'for someone with a paid Standard ticket' : `covers ${o.days_count} day${o.days_count === 1 ? '' : 's'}`}`,
                              search: `${o.event_name} ${o.option_name}`, searchPrices: [o.unit_price] }))} />
                        ) : line.kind === 'product' ? (
                          <SearchSelect style={{ flex: 1 }} placeholder={isServiceLine(line) ? 'Search service name or SKU…' : 'Search product name or SKU…'}
                            value={line.product_id}
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? keepAllowedDiscount(withCatalogueItem(l, { product_id: v })) : l))}
                            options={(isServiceLine(line) ? storeServices : storeProducts).map(p => { const a = productAvail(p.id); return {
                              value: p.id, label: `${p.name} — ${a.label}${a.needsOverride ? ' *' : ''}`,
                              sublabel: (p as any).sku, search: `${p.name} ${(p as any).sku ?? ''}`, searchPrices: [priceFor(activeStore, p.id)] }; })} />
                        ) : line.kind === 'voucher' ? (
                          <SearchSelect style={{ flex: 1 }} placeholder={isClassLine(line) ? 'Search class name or code…' : 'Search voucher name or code…'}
                            value={line.voucher_id}
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, { voucher_id: v }) : l))}
                            options={(isClassLine(line) ? classVouchers : sellableVouchers).map(v => ({
                              value: v.id,
                              label: `${v.name}${voucherPrice(v.id) != null ? ` — ${money(voucherPrice(v.id)!)}` : ' — no price for this store'}`,
                              sublabel: (v as any).code, search: `${v.name} ${(v as any).code ?? ''}`, searchPrices: [voucherPrice(v.id)] }))} />
                        ) : line.kind === 'therapy' ? (
                          <div style={{ flex: 1, minWidth: 0 }}>
                          <SearchSelect placeholder="Search therapy package or session…"
                            value={line.therapy_service_id ? `session:${line.therapy_service_id}` : line.therapy_package_id ?? ''}
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, {
                              therapy_service_id: v.startsWith('session:') ? v.slice(8) : '',
                              therapy_package_id: v.startsWith('session:') ? '' : v },
                              // The same package or session again keeps the saved price and quantity.
                              { therapy_benefit_intent: '', unit_price: undefined, quantity: 1 }) : l))}
                            options={[
                              ...therapyPackages.map(p => { const pr = therapyPrice(p.id); return {
                                value: p.id, label: `${p.name} (${p.duration_months}mo)${pr != null ? ` — ${money(pr)}` : ' — no price for this store'}`, search: `${p.name} ${(p as any).code ?? ''}`, searchPrices: [pr] }; }),
                              ...therapyServices.map(p => ({ value: `session:${p.id}`, label: `${p.name} — session${sessionPrice(p.id) != null ? ` · ${money(sessionPrice(p.id)!)}` : ' — unavailable'}`, search: `${p.name} ${p.code ?? ''}`, searchPrices: [sessionPrice(p.id)] })),
                              ...(line.therapy_service_id && !therapyServices.some(p => p.id === line.therapy_service_id)
                                ? [{ value: `session:${line.therapy_service_id}`, label: `${line.therapy_service_name || 'Saved therapy session'} (saved)`, search: line.therapy_service_name }] : []),
                            ]} />
                        {(() => {
                          // Only a package that actually offers a choice asks for one.
                          const tp: any = therapyPackages.find((t: any) => t.id === line.therapy_package_id);
                          if (!tp || tp.entitlement_kind !== 'choice') return null;
                          const months = tp.duration_months ?? 0;
                          const qty = tp.voucher_qty ?? 0;
                          const opts: Array<[string, string, string]> = [
                            ['unlimited', `Unlimited therapy — ${months} calendar ${months === 1 ? 'month' : 'months'}`,
                             'Recorded now; it does not start until it is activated.'],
                            ['voucher', `Vouchers — ${qty} ${qty === 1 ? 'voucher' : 'vouchers'}`,
                             'Recorded now; nothing is issued until they are claimed.'],
                            ['', 'Choose later', 'No usable benefit is issued until the customer chooses.'],
                          ];
                          return (
                            <div className="benefit-options" role="radiogroup" aria-label="Benefit for this package">
                              {opts.map(([val, title, note]) => (
                                <label key={val || 'later'}
                                  className={`benefit-option${(line.therapy_benefit_intent ?? '') === val ? ' picked' : ''}`}>
                                  <input type="radio" name={`benefit-${i}`} value={val}
                                    checked={(line.therapy_benefit_intent ?? '') === val}
                                    onChange={() => setCLines(ls => ls.map((l, j) => j === i
                                      ? { ...l, therapy_benefit_intent: val as any } : l))} />
                                  <span>
                                    <strong>{title}</strong>
                                    <span className="benefit-option-note">{note}</span>
                                  </span>
                                </label>
                              ))}
                            </div>
                          );
                        })()}
                          </div>
                        ) : line.kind === 'credit_package' ? (
                          <SearchSelect style={{ flex: 1 }} placeholder="Search Credit Package…"
                            value={line.credit_package_id ?? ''}
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, { credit_package_id: v, quantity: 1 }) : l))}
                            options={creditPkgs.map((p: any) => ({
                              value: p.id,
                              label: `💳 ${p.name} — ${money(Number(p.customer_price))}`,
                              search: `${p.name} ${p.code ?? ''}`, searchPrices: [p.customer_price] }))} />
                        ) : line.kind === 'premium_bundle' ? (
                          <SearchSelect style={{ flex: 1 }} placeholder="Search Premium Bundle…"
                            value={line.premium_bundle_id ?? ''}
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, { premium_bundle_id: v, quantity: 1, bundle_voucher_selection: {} }) : l))}
                            options={creditBundles.map((b: any) => ({
                              value: b.id,
                              label: `💳 ${b.name} — ${money(Number(b.customer_payment_amount))}${b.grants_reward && (b.free_voucher_qty ?? 0) > 0 ? ` · ${b.free_voucher_qty} vouchers` : ''}`,
                              search: `${b.name} ${b.code ?? ''}`, searchPrices: [b.customer_payment_amount] }))} />
                        ) : (
                          <SearchSelect style={{ flex: 1 }} placeholder="Search promotion name or code…"
                            value={line.promotion_id}
                            // CREATE-4: another promotion starts with no picks; going
                            // back to the saved one brings its picks back.
                            onChange={v => setCLines(ls => ls.map((l, j) => j === i ? withCatalogueItem(l, { promotion_id: v }, { selections: {} }) : l))}
                            options={promotionOptions(line).map(p => ({
                              value: p.id,
                              label: `${p.name}${promoPrice(p.id) != null ? ` — ${money(promoPrice(p.id)!)}` : ' — no price for this store'}${liveOnDay(p, promotionDay) ? '' : ' (saved)'}`,
                              sublabel: (p as any).code, search: `${p.name} ${(p as any).code ?? ''}`, searchPrices: [promoPrice(p.id)] }))} />
                        )}
                        <input type="number" min={1} max={9999}
                          value={(line.kind === 'credit_package' || line.kind === 'premium_bundle') ? 1 : (line.quantity || '')}
                          placeholder="Qty" style={{ width: 70 }}
                          disabled={line.kind === 'credit_package' || line.kind === 'premium_bundle' || line.kind === 'event_ticket'}
                          title={(line.kind === 'credit_package' || line.kind === 'premium_bundle') ? 'Credit purchases are always quantity 1'
                            : line.kind === 'event_ticket' ? 'One ticket per person named below' : undefined}
                          onChange={e => setCLines(ls => ls.map((l, j) => {
                            if (j !== i) return l;
                            // "All free" stays all free; any other free quantity stays as chosen (withQuantity).
                            return withQuantity(l, Math.min(Math.max(0, Math.floor(+e.target.value || 0)), 9999));
                          }))} />
                        {/* The line's value before FOC and discounts (a promotion's top-up included). */}
                        <span style={{ width: 78, textAlign: 'right', fontSize: 13, fontWeight: 600 }}>{price ? money(fromCents(linePreview[i]?.gross ?? 0)) : '—'}</span>
                        <button className="btn btn-secondary btn-sm btn-icon" onClick={() => setCLines(ls => ls.filter((_, j) => j !== i))} disabled={cLines.length === 1}><X size={13} /></button>
                      </div>
                      {editingInvoiceId && isOwnerOrManager(profile?.role) && !onePrice(line) && <label className="invoice-finance-amount">Unit price
                        <input aria-label={`Line ${i + 1} unit price`} type="number" min="0" step="0.01" value={line.unit_price ?? ''}
                          onChange={e => setCLines(ls => ls.map((l, j) => j === i ? { ...l, unit_price: Number(e.target.value) } : l))} />
                      </label>}
                      {/* One discount per line (384): FOC, or a voucher (Vouchers,
                          Birthday or Staff), or a manual S$ amount, or a
                          percentage — never two. FOC keeps the full quantity
                          (stock still moves); only the charge drops. Credit
                          purchases take none: a discount would scale down the
                          credit they grant. */}
                      {(() => {
                        const choice: DiscountChoice = line.discount ?? '';
                        const options = discountOptionsOf(line);
                        const m = linePreview[i];
                        const setLine = (fn: (l: LineDraft) => LineDraft) => setCLines(ls => ls.map((l, j) => j === i ? fn(l) : l));
                        const focText = `${(line.foc_quantity ?? 0) === line.quantity ? `all ${line.quantity}` : `${line.foc_quantity} of ${line.quantity}`} free`;
                        if (options.length === 0) {
                          // A credit purchase given away with Make FOC goes back unchanged.
                          return (line.foc_quantity ?? 0) > 0 ? (
                            <div className="invoice-choice-group" style={{ marginLeft: 118, marginTop: -2, fontSize: 11.5, color: 'var(--text-muted)' }}>
                              FOC ({focText}), given with Make FOC — kept as it is.
                            </div>) : null;
                        }
                        const ready = (line.kind !== 'product' || !!line.product_id)
                          && (line.kind !== 'event_ticket' || !!line.event_ticket_option_id) && (line.quantity ?? 0) > 0;
                        if (!ready && choice === '') return null;
                        const fixed = choice === 'legacy' || choice === 'exchange';
                        const offered = choice === '' || fixed || options.includes(choice);
                        const thirdParty = line.kind === 'product' && !!line.product_id && isThirdParty(line.product_id);
                        const less = (c: number) => <span style={{ fontSize: 11.5, color: 'var(--success)' }}>− {money(fromCents(c))}</span>;
                        const field = { fontSize: 12.5 };
                        return (
                          <div className="invoice-choice-group invoice-line-discount" style={{ display: 'flex', gap: 8, alignItems: 'center', marginLeft: 118, marginTop: -2, flexWrap: 'wrap' }}>
                            <span style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>Discount:</span>
                            <select aria-label={`Line ${i + 1} discount`} value={choice} disabled={choice === 'exchange'}
                              onChange={e => setLine(l => chooseDiscount(l, e.target.value as DiscountChoice))}
                              style={{ ...field, width: 'auto', minWidth: 190 }}>
                              {(fixed || !offered) && <option value={choice}>{DISCOUNT_CHOICE_LABELS[choice]}{offered ? '' : unchangedDraft(line) ? ' (as saved)' : ' (not on this line)'}</option>}
                              {options.map(c => <option key={c || 'none'} value={c}>{DISCOUNT_CHOICE_LABELS[c]}</option>)}
                            </select>
                            {choice === 'foc' && (
                              <>
                                <select aria-label={`Line ${i + 1} free quantity`} value={String(line.foc_quantity ?? 0)}
                                  onChange={e => { const q = +e.target.value; setLine(l => ({ ...l, foc_quantity: q, foc_all: q > 0 && q === Math.floor(l.quantity || 0) })); }}
                                  style={{ ...field, width: 108 }}>
                                  {!((line.foc_quantity ?? 0) > 0) && <option value="0">How many?</option>}
                                  {/* Free quantity is kept while the quantity is retyped; more than the quantity is refused on save. */}
                                  {(line.foc_quantity ?? 0) > Math.floor(line.quantity || 0) && <option value={String(line.foc_quantity)}>{line.foc_quantity} free — more than the quantity</option>}
                                  {Array.from({ length: Math.min(Math.max(0, Math.floor(line.quantity || 0)), 100) }, (_, k) => k + 1)
                                    .filter(q => q === line.quantity || !onePrice(line)).map(q => (
                                    <option key={q} value={q}>{q === line.quantity ? `All ${q} free` : `${q} free`}</option>
                                  ))}
                                </select>
                                <select aria-label={`Line ${i + 1} FOC reason`} value={line.foc_reason_id ?? ''}
                                  onChange={e => setLine(l => ({ ...l, foc_reason_id: e.target.value }))}
                                  style={{ ...field, flex: 1, maxWidth: 220 }}>
                                  <option value="">— Reason (required) —</option>
                                  {line.foc_reason_id && !focReasons.some(r => r.id === line.foc_reason_id) && <option value={line.foc_reason_id}>{line.foc_reason || 'Saved FOC reason'} (historical)</option>}
                                  {focReasons.map(r => <option key={r.id} value={r.id}>{r.label}{r.requires_note ? ' *' : ''}</option>)}
                                </select>
                                <input aria-label={`Line ${i + 1} FOC note`} type="text" placeholder="FOC note (internal, not printed)"
                                  title="Internal: not printed on the customer's copy" value={line.foc_reason ?? ''}
                                  onChange={e => setLine(l => ({ ...l, foc_reason: e.target.value }))}
                                  style={{ ...field, flex: 1, maxWidth: 200 }} />
                                {m && m.foc > 0 ? <span style={{ fontSize: 11.5, color: 'var(--success)' }}>free {money(fromCents(m.foc))}</span> : null}
                              </>
                            )}
                            {isVoucherChoice(choice) && (() => {
                              // Today's vouchers of this category the line is big
                              // enough for, and the one it already has even if it is
                              // no longer offered.
                              const ofCategory = discountVouchers.filter(v => voucherCategory(v) === choice);
                              const eligible = ofCategory.filter(v => v.voucher_kind !== 'fixed_discount' || toCents(v.discount_amount) < (m?.charged ?? 0));
                              const id = line.line_voucher_id;
                              const kept = !!id && !eligible.some(v => v.id === id);
                              const chosen = voucherById(id);
                              const saved = savedDraftOf(line);
                              // The birthday check the server makes, said here first.
                              // It only warns: the server has the final say. The
                              // server checks a new or changed line, and a line
                              // saved as a Birthday discount again when the
                              // correction moves the invoice's customer or date;
                              // a saved line it keeps as it is gets no warning.
                              const customer = cCustomer ? customerOf(cCustomer) : null;
                              // The invoice as saved (the detail view is closed while it is edited).
                              const savedInvoice = editingInvoiceId ? editBaseRef.current : null;
                              const moved = !!savedInvoice && ((cCustomer || '') !== (savedInvoice.customer_id || '')
                                || (cBusinessDate || '') !== String(savedInvoice.business_date ?? '').slice(0, 10));
                              const rechecked = !unchangedDraft(line) || (moved && !line.discount_untyped);
                              const birthday = choice !== 'birthday' || !rechecked ? null
                                : !cCustomer ? birthdayProblem(chosen?.birthday_rule, { hasCustomer: false })
                                : customer ? birthdayProblem(chosen?.birthday_rule, { hasCustomer: true, dob: customer.date_of_birth, businessDate: cBusinessDate
                                    // An invoice saved with no business date is dated the day it was made, as the server reads it.
                                    || (savedInvoice ? invoiceDate(savedInvoice) : '') || singaporeToday() })
                                : null;
                              return (
                                <>
                                  <select aria-label={`Line ${i + 1} voucher`} value={id}
                                    onChange={e => { const v = e.target.value; setLine(l => ({ ...l, line_voucher_id: v,
                                      // A saved untyped voucher goes back untyped only while it is the one chosen.
                                      discount_untyped: !!saved?.discount_untyped && saved.line_voucher_id === v && saved.discount === l.discount })); }}
                                    style={{ ...field, flex: 1, maxWidth: 320 }}>
                                    <option value="">— Choose a voucher —</option>
                                    {kept && <option value={id}>{printedVoucher(id) || 'Saved voucher'} ({ofCategory.some(v => v.id === id) ? 'more than this line' : 'historical'})</option>}
                                    {eligible.map(v => <option key={v.id} value={v.id}>{discountVoucherLabel(v)}</option>)}
                                  </select>
                                  {m && m.discount > 0 ? less(m.discount) : null}
                                  {m?.voucherRefused && <span style={{ fontSize: 11.5, color: 'var(--danger)' }}>
                                    This voucher needs the line's value above {money(Number(chosen?.discount_amount ?? 0))}.</span>}
                                  {birthday && <div role="note" data-testid="birthday-discount-note" style={{ flexBasis: '100%', fontSize: 11.5, color: 'var(--danger)' }}>
                                    {birthday} The server checks it again when you save.</div>}
                                </>
                              );
                            })()}
                            {(choice === 'manual' || choice === 'percentage') && (
                              <>
                                {choice === 'manual'
                                  ? <label style={{ display: 'flex', alignItems: 'center', gap: 4, margin: 0, fontSize: 12.5, fontWeight: 400 }}>S$
                                      <input aria-label={`Line ${i + 1} discount amount`} type="number" min={0} step={0.01} placeholder="0.00"
                                        value={line.discount_amount ?? ''} onChange={e => setLine(l => ({ ...l, discount_amount: e.target.value }))}
                                        style={{ ...field, width: 90 }} /></label>
                                  : <label style={{ display: 'flex', alignItems: 'center', gap: 4, margin: 0, fontSize: 12.5, fontWeight: 400 }}>
                                      <input aria-label={`Line ${i + 1} discount percent`} type="number" min={0} max={100} step="any" placeholder="0"
                                        value={line.discount_percent ?? ''} onChange={e => setLine(l => ({ ...l, discount_percent: e.target.value }))}
                                        style={{ ...field, width: 70 }} />%</label>}
                                <input aria-label={`Line ${i + 1} discount reason`} type="text" maxLength={300}
                                  placeholder="Reason (internal, required)" value={line.discount_reason ?? ''}
                                  onChange={e => setLine(l => ({ ...l, discount_reason: e.target.value }))}
                                  style={{ ...field, flex: 1, minWidth: 160, maxWidth: 280 }} />
                                {m && m.discount > 0 ? less(m.discount) : null}
                              </>
                            )}
                            {choice === 'legacy' && (
                              <div data-testid="legacy-line-discount" style={{ flexBasis: '100%', fontSize: 11.5, color: 'var(--text-muted)' }}>
                                Saved before one discount per line: FOC ({focText}) and the voucher {printedVoucher(line.line_voucher_id) || 'Saved voucher'}
                                {line.saved_money ? ` −${money(line.saved_money.line_discount)}` : ''}. Both stay as they are while this line is unchanged.
                                To change the line, choose one discount for it.
                              </div>
                            )}
                            {/* Exchange credit is kept only while the line is: the server
                                drops it from a changed line (as it did before 384), and so
                                does the preview. */}
                            {choice === 'exchange' && (unchangedDraft(line) ? (
                              <span style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
                                {line.saved_money ? `${money(line.saved_money.line_discount)} ` : ''}from the exchange{(line.foc_quantity ?? 0) > 0 ? `, and FOC (${focText})` : ''} — kept as it is.
                              </span>
                            ) : (
                              <span role="note" data-testid="exchange-credit-dropped" style={{ fontSize: 11.5, color: 'var(--danger)' }}>
                                Changing this line drops its exchange credit{line.saved_money ? ` of ${money(line.saved_money.line_discount)}` : ''}
                                {(line.foc_quantity ?? 0) > 0 ? `; its FOC (${focText}) stays` : ''}. Undo the change to keep it.
                              </span>
                            ))}
                            {(choice === 'manual' || choice === 'percentage') && (
                              <div style={{ flexBasis: '100%', fontSize: 11, color: 'var(--text-muted)' }}>
                                The reason is kept for staff and never printed or sent to the customer.
                              </div>
                            )}
                            {thirdParty && (
                              <div style={{ flexBasis: '100%', fontSize: 11, color: 'var(--text-muted)' }}>
                                3rd-party product — vouchers, birthday and staff discounts don't apply. A manual or
                                percentage discount does.
                              </div>
                            )}
                          </div>
                        );
                      })()}
                      {line.kind === 'event_ticket' && line.event_ticket_option_id && (() => {
                        const o = ticketOption(line.event_ticket_option_id);
                        if (!o) return null;
                        const people = line.attendees ?? [];
                        const days = line.event_days ?? [];
                        const setLine = (fn: (l: LineDraft) => Partial<LineDraft>) =>
                          setCLines(ls => ls.map((l, j) => j === i ? { ...l, ...fn(l) } : l));
                        // 561: FOC on a Standard ticket stays for everyone on its line.
                        const setPeople = (next: TicketPerson[]) => setLine(() => ({ attendees: next, quantity: Math.max(1, next.length),
                          foc_quantity: o.kind === 'standard' && (line.foc_quantity ?? 0) > 0 ? Math.max(1, next.length) : Math.min(line.foc_quantity ?? 0, next.length) }));
                        const chooseDays = o.days_count < o.days.length;
                        // Adding people beyond a day's capacity only warns. A saved person
                        // already counts on the days their line already covered.
                        const savedDays = originalDrafts.find(x => x.invoice_item_id && x.invoice_item_id === line.invoice_item_id)?.event_days ?? [];
                        const addingOn = (day: string) => people.filter(a => !a.guest_id || !savedDays.includes(day)).length;
                        // 561: on a Standard ticket each person has days of their own; an upgraded person is counted already.
                        const standard = o.kind === 'standard';
                        const savedPeople = savedDraftOf(line)?.attendees ?? [];
                        const standardOn = (day: string) => people.filter(a => (a.days ?? []).includes(day)
                          && !savedPeople.find(x => x.guest_id && x.guest_id === a.guest_id)?.days?.includes(day)).length;
                        const comingOn = standard ? standardOn : addingOn;
                        const full = o.kind === 'upgrade' ? [] : o.days.filter(d => days.includes(d.day) && d.capacity != null
                          && (!standard || standardOn(d.day) > 0) && d.registered + comingOn(d.day) > d.capacity);
                        // 560: the people the whole invoice adds to this event. One taken off makes room for one put on.
                        // 561: a Standard ticket takes no VIP place.
                        const atEvent = (ls: LineDraft[]) => ls.filter(x => x.kind === 'event_ticket' && ticketKind(x) !== 'standard'
                          && ticketOption(x.event_ticket_option_id)?.event_id === o.event_id)
                          .reduce((n, x) => n + (x.attendees ?? []).length, 0);
                        return (
                          <div className="invoice-choice-group" style={{ marginLeft: 28, marginTop: 6, marginBottom: 6 }}>
                            {chooseDays ? (
                              <div style={{ marginBottom: 6 }}>
                                <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 4 }}>
                                  Day{o.days_count === 1 ? '' : 's'} — choose {o.days_count} ({days.length}/{o.days_count})
                                </div>
                                <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                                  {o.days.map(d => (
                                    <label key={d.day} style={{ display: 'flex', alignItems: 'center', gap: 5, fontSize: 12.5, whiteSpace: 'nowrap' }}>
                                      <input type="checkbox" style={{ width: 'auto' }} checked={days.includes(d.day)}
                                        onChange={e => setLine(l => ({ event_days: e.target.checked
                                          ? [...(l.event_days ?? []).filter(x => x !== d.day), d.day].sort()
                                          : (l.event_days ?? []).filter(x => x !== d.day) }))} />
                                      {shortDay(d.day)}
                                      {d.capacity != null && <span style={{ color: 'var(--text-muted)', fontSize: 11 }}>({d.registered}/{d.capacity})</span>}
                                    </label>
                                  ))}
                                </div>
                              </div>
                            ) : (
                              <EntryTicketNote kind={o.kind} days={o.days.map(d => shortDay(d.day)).join(' and ')} count={o.days.length}
                                canUpgrade={ticketOptions.some(x => x.event_id === o.event_id && x.kind === 'upgrade')} />
                            )}
                            {full.length > 0 && (
                              <div className="alert alert-warning" style={{ fontSize: 12, padding: '6px 9px', marginBottom: 6 }}>
                                Over capacity: {full.map(d => `${shortDay(d.day)} (${d.registered + comingOn(d.day)} of ${d.capacity})`).join(', ')}. You can still sell the ticket.
                              </div>
                            )}
                            {!standard && (
                            <TicketVipPlaces key={o.event_id} eventId={o.event_id} adding={atEvent(cLines) - atEvent(originalDrafts)} readAgain={cErr} />
                            )}
                            {o.kind === 'upgrade' ? (
                              <UpgradeGuests key={`${o.event_id}-${cCustomer}`} eventId={o.event_id} customerId={cCustomer || null} people={people} onChange={setPeople}
                                elsewhere={cLines.flatMap((x, m) => m === i ? [] : (x.attendees ?? []).flatMap(a => a.upgrade_of ? [a.upgrade_of] : []))} readAgain={cErr} />
                            ) : (<>
                            <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 4 }}>
                              {people.length} {people.length === 1 ? 'person' : 'people'} — name every person
                              {o.early_bird && o.early_bird_until && line.unit_price === undefined && (
                                <span style={{ fontWeight: 400, color: 'var(--success)', marginLeft: 6 }}>
                                  early-bird price until {shortDay(o.early_bird_until)}
                                </span>
                              )}
                            </div>
                            {people.map((a, k) => (
                              <React.Fragment key={a.guest_id ?? `new-${k}`}>
                              <div style={{ display: 'flex', gap: 6, marginBottom: 4, alignItems: 'center' }}>
                                <span style={{ width: 18, fontSize: 11.5, color: 'var(--text-muted)' }}>{k + 1}.</span>
                                <input type="text" placeholder="Name" value={a.name} style={{ flex: 2, minWidth: 0 }} disabled={!!a.upgraded_by}
                                  aria-label={`Ticket person ${k + 1} name`}
                                  onChange={e => setPeople(people.map((x, m) => m === k ? { ...x, name: e.target.value } : x))} />
                                <input type="text" placeholder={standard ? 'Phone' : 'Phone (optional)'} value={a.phone ?? ''} style={{ flex: 1, minWidth: 0 }} disabled={!!a.upgraded_by}
                                  aria-label={`Ticket person ${k + 1} phone`}
                                  onChange={e => setPeople(people.map((x, m) => m === k ? { ...x, phone: e.target.value } : x))} />
                                <button className="btn btn-secondary btn-sm btn-icon" title="Remove this person"
                                  disabled={people.length === 1 || !!a.upgraded_by}
                                  onClick={() => setPeople(people.filter((_, m) => m !== k))}><X size={13} /></button>
                              </div>
                              {standard && <PersonDays person={a} label={`Ticket person ${k + 1}`} days={o.days.map(d => d.day)} dayName={shortDay}
                                onChange={ds => setPeople(people.map((x, m) => m === k ? { ...x, days: ds } : x))} />}
                              </React.Fragment>
                            ))}
                            {/* 561: the next person on a Standard ticket starts with the days of the one before. */}
                            <button className="btn btn-secondary btn-sm" style={{ marginTop: 2 }}
                              onClick={() => setPeople([...people, { name: '', ...(standard && people[people.length - 1]?.days ? { days: people[people.length - 1].days } : {}) }])}>+ Add person</button>
                            </>)}
                          </div>
                        );
                      })()}
                      {line.kind === 'premium_bundle' && line.premium_bundle_id && (() => {
                        const need = bundleGrants(line.premium_bundle_id);
                        if (need <= 0) {
                          return (
                            <div className="invoice-choice-group" style={{ marginLeft: 28, marginTop: 4, fontSize: 11.5, color: 'var(--text-muted)' }}>
                              This bundle grants no reward vouchers.
                            </div>
                          );
                        }
                        const opts = bundleVoucherOpts[line.premium_bundle_id] ?? [];
                        const basket = line.bundle_voucher_selection ?? {};
                        const chosen = Object.values(basket).reduce((a, c) => a + (c || 0), 0);
                        const setBasket = (fn: (b: Record<string, number>) => Record<string, number>) =>
                          setCLines(ls => ls.map((l, j) => j === i ? { ...l, bundle_voucher_selection: fn(l.bundle_voucher_selection ?? {}) } : l));
                        return (
                          <div className="invoice-choice-group" style={{ marginLeft: 28, marginTop: 6, marginBottom: 6 }}>
                            <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 4 }}>
                              Choose {need} reward voucher(s) — {chosen}/{need} selected
                            </div>
                            <div style={{ maxHeight: 200, overflowY: 'auto', border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)' }}>
                              {opts.length === 0 && <div style={{ padding: 10, fontSize: 12, color: 'var(--text-muted)' }}>No eligible vouchers available at this store.</div>}
                              {opts.map((v: any) => {
                                const cur = basket[v.voucher_id] ?? 0;
                                const cap = v.available_qty == null ? need : Math.min(need, v.available_qty);
                                return (
                                  <div key={v.voucher_id} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, padding: '6px 9px', borderBottom: '1px solid var(--border)' }}>
                                    <div style={{ fontSize: 12.5 }}>{v.name}
                                      <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>{v.available_qty == null ? 'unlimited' : `${v.available_qty} in stock`}</div>
                                    </div>
                                    <div className="invoice-choice-stepper" style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                                      <button className="btn btn-secondary btn-sm" disabled={cur <= 0}
                                        onClick={() => setBasket(bk => ({ ...bk, [v.voucher_id]: Math.max(0, (bk[v.voucher_id] ?? 0) - 10) }))}>−10</button>
                                      <span style={{ minWidth: 30, textAlign: 'center', fontSize: 13 }}>{cur}</span>
                                      <button className="btn btn-secondary btn-sm" disabled={chosen >= need || cur >= cap}
                                        onClick={() => setBasket(bk => ({ ...bk, [v.voucher_id]: Math.min(cap, (bk[v.voucher_id] ?? 0) + 10) }))}>+10</button>
                                    </div>
                                  </div>
                                );
                              })}
                            </div>
                            <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 4 }}>
                              Mix any eligible vouchers up to the required quantity. Stock is checked before the invoice is created.
                            </div>
                          </div>
                        );
                      })()}
                      {line.kind === 'promotion' && line.promotion_id && includedFor(line.promotion_id).length > 0 && (
                        <div className="invoice-choice-group" style={{ marginLeft: 28, marginTop: 6, marginBottom: 6, border: '1px solid var(--border)',
                                      borderRadius: 'var(--radius-sm)', overflow: 'hidden' }}>
                          <div style={{ padding: '6px 10px', background: 'var(--bg)', fontSize: 12, fontWeight: 700 }}>
                            Included in this bundle ({includedFor(line.promotion_id).length})
                          </div>
                          {includedFor(line.promotion_id).map(it => (
                            <div key={it.id} style={{ display: 'flex', justifyContent: 'space-between',
                                                      padding: '5px 10px', fontSize: 12.5, borderTop: '1px solid var(--border)' }}>
                              <span>
                                {it.kind === 'voucher' ? '🎟 ' : it.kind === 'therapy' ? '✨ ' : it.kind === 'credit_package' ? '💳 ' : '📦 '}
                                {it.label}
                              </span>
                              <span style={{ color: 'var(--text-muted)' }}>
                                × {it.qty * line.quantity}
                              </span>
                            </div>
                          ))}
                          <div style={{ padding: '5px 10px', fontSize: 11, color: 'var(--text-muted)', borderTop: '1px solid var(--border)' }}>
                            Always included — no choice needed. The bundle price already covers these.
                          </div>
                        </div>
                      )}
                      {line.kind === 'promotion' && line.promotion_id && groupsFor(line.promotion_id).map(g => {
                        const need = g.choose_qty * line.quantity;
                        const got = selSum(line, g.id);
                        const done = got === need;
                        const isProd = g.item_kind === 'product';
                        const baseline = isProd ? groupBaseline(g.id, effMember) : null;
                        // Which column holds the option's id depends on the
                        // group's kind. This was product-or-voucher only, so a
                        // therapy, credit-package or promotion group showed an
                        // empty picker with nothing to choose.
                        const optionIdOf = (o: any): string | null =>
                          g.item_kind === 'voucher' ? o.voucher_id
                          : g.item_kind === 'therapy' ? o.therapy_package_id
                          : g.item_kind === 'credit_package' ? o.credit_package_id
                          : g.item_kind === 'promotion' ? o.child_promotion_id
                          : o.product_id;
                        const optionItemIds = optionsFor(g.id)
                          .map(optionIdOf)
                          .filter((x): x is string => !!x)
                          .filter(x => !isProd || isService(products.find(p => p.id === x)) || stockQty(cStore, x) > 0);
                        const pickedIds = Object.entries(line.selections[g.id] ?? {}).filter(([, q]) => (q || 0) > 0).map(([id]) => id);
                        const extraIds = pickedIds.filter(id => !optionItemIds.includes(id));
                        const displayIds = [...optionItemIds, ...extraIds];
                        const itemName = (id: string) =>
                          g.item_kind === 'voucher' ? (vouchers.find(v => v.id === id)?.name ?? '—')
                          : g.item_kind === 'therapy' ? (therapyPackages.find((t: any) => t.id === id)?.name ?? '—')
                          : g.item_kind === 'credit_package' ? (creditPkgs.find((c: any) => c.id === id)?.name ?? '—')
                          : g.item_kind === 'promotion' ? (promotions.find(pr => pr.id === id)?.name ?? '—')
                          : (products.find(p => p.id === id)?.name ?? '—');
                        // Display value inside a promotion choice picker. Products use
                        // the mode-aware store price; the voucher branch shows its
                        // Member/Non-Member store price (no legacy selling_price).
                        // Shown for information. Only a product group can add a
                        // top-up; every other kind is covered by the promotion's
                        // own price, so these figures never change what is charged.
                        const itemPrice = (id: string): number | null =>
                          g.item_kind === 'voucher' ? voucherPrice(id)
                          : g.item_kind === 'promotion' ? promoPrice(id)
                          : isProd ? priceFor(activeStore, id)
                          : null;
                        // The quantity can now be TYPED, not only stepped, since a group
                        // may call for 60 or more. The cap lives here rather than on the
                        // "+" button alone, so a typed figure cannot exceed what the
                        // group needs — the invoice would be rejected otherwise.
                        const setQty = (itemId: string, q: number) => setCLines(ls => ls.map((l, j) => {
                          if (j !== i) return l;
                          const current = l.selections[g.id] ?? {};
                          const wanted = Math.max(0, Math.floor(Number.isFinite(q) ? q : 0));
                          const others = Object.entries(current)
                            .filter(([k]) => k !== itemId)
                            .reduce((a, [, v]) => a + (Number(v) || 0), 0);
                          const room = Math.max(0, (g.choose_qty * l.quantity) - others);
                          return { ...l, selections: { ...l.selections,
                            [g.id]: { ...current, [itemId]: Math.min(wanted, room) } } };
                        }));
                        return (
                          <div key={g.id} className="invoice-choice-group" style={{ marginLeft: 118, border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', overflow: 'hidden' }}>
                            <div className="invoice-choice-header" style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '8px 12px', background: 'var(--surface-2)' }}>
                              <strong className="invoice-choice-name" style={{ flex: 1, fontSize: 12.5 }}>{g.label}</strong>
                              {isProd && baseline != null && <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>base {money(baseline)}</span>}
                              <span className={`badge ${done ? 'badge-success' : 'badge-danger'}`}>{got} / {need} chosen</span>
                            </div>
                            <div>
                              {displayIds.map(id => {
                                const pr = itemPrice(id);
                                const isListed = optionItemIds.includes(id);
                                const topup = isProd && !isListed && baseline != null && pr != null && pr > baseline ? pr - baseline : 0;
                                const val = line.selections[g.id]?.[id] ?? 0;
                                return (
                                  <div key={id} className="invoice-choice-row" style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '7px 12px', borderTop: '1px solid var(--border)' }}>
                                    <span className="invoice-choice-name" style={{ flex: 1, fontSize: 12.5, fontWeight: val > 0 ? 600 : 400 }}>{itemName(id)}</span>
                                    <span style={{ fontSize: 11.5, color: 'var(--text-muted)', minWidth: 62, textAlign: 'right' }}>{pr != null ? money(pr) : '—'}</span>
                                    <span style={{ fontSize: 11, minWidth: 74, textAlign: 'right', color: topup > 0 ? 'var(--danger)' : 'var(--text-muted)' }}>
                                      {topup > 0 ? `+${money(topup)} top-up` : isProd ? (isListed ? 'included' : 'no top-up') : ''}
                                    </span>
                                    <div className="invoice-choice-stepper" style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                                      <button className="btn btn-secondary btn-sm btn-icon" style={{ width: 26, height: 26, padding: 0 }} aria-label={`Remove ${itemName(id)}`} onClick={() => setQty(id, val - 1)} disabled={val <= 0}>−</button>
                                      <input aria-label={`${itemName(id)} quantity`} type="number" min={0} max={need} value={val === 0 ? '' : val}
                                        placeholder="0"
                                        onChange={e => setQty(id, e.target.value === '' ? 0 : +e.target.value)}
                                        onFocus={e => e.currentTarget.select()}
                                        style={{ width: 54, textAlign: 'center', fontSize: 13, fontWeight: 600,
                                                 padding: '2px 4px', height: 26 }} />
                                      <button className="btn btn-secondary btn-sm btn-icon" style={{ width: 26, height: 26, padding: 0 }} aria-label={`Add ${itemName(id)}`} onClick={() => setQty(id, val + 1)} disabled={done}>+</button>
                                    </div>
                                  </div>
                                );
                              })}
                              {isProd && (
                                <div className="invoice-choice-other" style={{ display: 'flex', gap: 8, alignItems: 'center', padding: '8px 12px', borderTop: '1px solid var(--border)', background: 'var(--surface-2)' }}>
                                  <span style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>Other product:</span>
                                  <select value="" onChange={e => { if (e.target.value) setQty(e.target.value, (line.selections[g.id]?.[e.target.value] ?? 0) + 1); }} style={{ flex: 1, fontSize: 12.5 }} disabled={done}>
                                    <option value="">— pick any product (top-up applies above base) —</option>
                                    {storeProducts.filter(p => !displayIds.includes(p.id)).map(p => {
                                      const lm = effMember;
                                      const pr = priceFor(activeStore, p.id, lm);
                                      const tu = baseline != null && pr != null && pr > baseline ? pr - baseline : 0;
                                      return <option key={p.id} value={p.id}>{p.name} — {pr != null ? money(pr) : '—'}{tu > 0 ? ` (+${money(tu)} top-up)` : ''}</option>;
                                    })}
                                  </select>
                                </div>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </React.Fragment>
                    );
                  })}
                </div>
                <button className="btn btn-secondary btn-sm" style={{ marginTop: 8 }} onClick={() => setCLines(ls => [...ls, { kind: 'product', product_id: '', voucher_id: '', promotion_id: '', quantity: 1, line_voucher_id: '', selections: {} }])}><Plus size={13} /> Add Item</button>
              </div>
            )}

            {cStore && (discountVouchers.length > 0 || !!cDiscountVoucher) && (
              <div className="form-group">
                <label htmlFor="invoice-discount-voucher">Discount Voucher (optional — one per invoice{hasPromoLine ? '; not available on bundle invoices' : ''})</label>
                <select id="invoice-discount-voucher" value={cDiscountVoucher} onChange={e => setCDiscountVoucher(e.target.value)} disabled={hasPromoLine}>
                  <option value="">— None —</option>
                  {/* A saved voucher no longer offered stays chosen, named, rather
                      than showing as "None" while it is still sent. */}
                  {cDiscountVoucher && !eligibleWholeVouchers.some(v => v.id === cDiscountVoucher) && (
                    <option value={cDiscountVoucher}>{printedVoucher(cDiscountVoucher) || 'Saved voucher'} (historical)</option>
                  )}
                  {eligibleWholeVouchers.map(v => (
                    <option key={v.id} value={v.id}>{discountVoucherLabel(v)}</option>
                  ))}
                </select>
                <span style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 4, display: 'block' }}>Applied to the invoice subtotal. The exact amount is confirmed on the created invoice.</span>
              </div>
            )}

            <div className="form-grid-2">
              <div className="form-group"><label>Manual Discount (S$)</label>
                <input type="number" min={0} step={0.01} value={cDiscount || ''} onChange={e => setCDiscount(+e.target.value)} placeholder="0.00" />
                <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                  Applies to everything on the invoice — products, third-party items, vouchers,
                  promotions and therapy — capped at the subtotal.
                </div>
                {(cDiscount || 0) > 0 && (() => {
                  const required = !editingInvoiceId || Number(cDiscount) !== Number(discountBeforeEdit);
                  return (
                    <div style={{ marginTop: 8 }}>
                      <label htmlFor="manual-discount-reason">Manual discount reason{required && <span aria-hidden="true"> *</span>}</label>
                      <input id="manual-discount-reason" ref={discountReasonRef} value={cDiscountReason} maxLength={300}
                        onChange={e => { setCDiscountReason(e.target.value); if (discountReasonErr) setDiscountReasonErr(null); }}
                        placeholder="Internal — why this discount was given"
                        aria-required={required} aria-invalid={!!discountReasonErr}
                        aria-describedby={discountReasonErr ? 'manual-discount-reason-error' : 'manual-discount-reason-help'} />
                      {discountReasonErr
                        ? <div id="manual-discount-reason-error" role="alert" style={{ fontSize: 12, color: 'var(--danger)', marginTop: 3 }}>{discountReasonErr}</div>
                        : <div id="manual-discount-reason-help" style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                            {required
                              ? 'Kept on the invoice record for staff. Never printed or sent to the customer.'
                              : cDiscountReason.trim()
                                ? 'Kept on the invoice record for staff. Never printed or sent to the customer.'
                                : 'No reason was recorded when this discount was given. One is only needed if the amount changes.'}
                          </div>}
                    </div>
                  );
                })()}
              </div>
              <div style={{ display: 'flex', flexDirection: 'column', justifyContent: 'flex-end' }}>
                {/* The invoice's own subtotal (what is charged, top-ups included), then
                    its discounts in the order the server applies them. */}
                <div data-testid="invoice-preview-subtotal" style={{ textAlign: 'right', fontSize: 13, color: 'var(--text-secondary)' }}>Subtotal: <strong>{money(createSubtotal)}</strong></div>
                {focValuePreview > 0 && <div style={{ textAlign: 'right', fontSize: 12, color: 'var(--success)' }}>FOC given: {money(focValuePreview)}</div>}
                {topupPreview > 0 && <div style={{ textAlign: 'right', fontSize: 12, color: 'var(--text-muted)' }}>incl. top-up {money(topupPreview)}</div>}
                {lineDiscountPreview > 0 && <div data-testid="invoice-preview-line-discounts" style={{ textAlign: 'right', fontSize: 12, color: 'var(--text-muted)' }}>− line discounts {money(lineDiscountPreview)}</div>}
                {totalsPreview.manual > 0 && <div style={{ textAlign: 'right', fontSize: 12, color: 'var(--text-muted)' }}>− manual discount {money(fromCents(totalsPreview.manual))}</div>}
                {cDiscountVoucher && <div style={{ textAlign: 'right', fontSize: 12, color: 'var(--text-muted)' }}>− voucher discount {money(voucherDiscountPreview)}</div>}
                <div data-testid="invoice-preview-total" style={{ textAlign: 'right', fontSize: 16, fontWeight: 700, marginTop: 2 }}>Total: {money(previewTotal)}</div>
              </div>
            </div>
            </ExchangeLines>)}
          </fieldset>
          {/* The summary sits under the locked form, beside the footer it replaces. */}
          {correctionPreview && (
            <CorrectionPreview preview={correctionPreview} saving={cSaving || previewing} notice={correctionNotice}
              onBack={() => { setCorrectionPreview(null); setCorrectionNotice(null); }}
              onConfirm={() => { void handleCreate(); }} />
          )}
          </div>
        </Modal>
      )}

      {/* The user, 17 Nov 2026: a correction's audited notice and its required
          reason, asked for when Save the correction is pressed. Over the form,
          so Escape, ✕ and Back close only this window, back to the summary,
          keeping the reason typed. */}
      {createOpen && reasonOpen && editingInvoiceId && correctionPreview && (
        <Modal title="Audited invoice correction" maxWidth={460} onClose={() => setReasonOpen(false)}
          footer={<>
            <button type="button" className="btn btn-secondary" onClick={() => setReasonOpen(false)} disabled={cSaving}>Back</button>
            <button type="button" className="btn btn-primary" onClick={() => void handleCreate({ reasonGiven: true })} disabled={cSaving}>
              {cSaving ? 'Saving…' : 'Save correction'}
            </button>
          </>}>
          <div data-testid="correction-reason-window">
            <div className="alert alert-warning" style={{ marginBottom: 12 }}>
              <span>⚠</span>
              <div>
                Unchanged lines keep their saved prices and FOC reasons. The balance uses payments less refunds.
                Correcting a cancelled or refunded invoice preserves its status.
              </div>
            </div>
            <label style={{ display: 'block' }}>Reason for the correction *
              <input ref={reasonInputRef} value={editReason} aria-invalid={!!reasonErr}
                onChange={e => { setEditReason(e.target.value); setReasonErr(null); }}
                onKeyDown={e => { if (e.key === 'Enter' && !cSaving) { e.preventDefault(); void handleCreate({ reasonGiven: true }); } }}
                placeholder="e.g. Wrong quantity keyed at the till" />
            </label>
            {reasonErr
              ? <p role="alert" style={{ color: 'var(--danger)', fontSize: 12.5, margin: '6px 0 0' }}>{reasonErr}</p>
              : <p style={{ color: 'var(--text-muted)', fontSize: 12, margin: '6px 0 0' }}>It is kept in the invoice’s revision history.</p>}
          </div>
        </Modal>
      )}

      {/* Invoice detail + payment modal */}
      {detail && (
        <Modal title={`Invoice ${detail.invoice_no}`} wide onClose={() => setDetail(null)} confirmClose={payEntered}
          footer={
            detail.status === 'paid'
              ? <>{copyButtons}
                  {/* Staff get Correct Invoice here too (377), beside Request refund / cancel (409). */}
                  {canCorrectInvoice && (
                    <button className="btn btn-secondary" onClick={openEdit} disabled={!docReady}
                      title={docWaitTitle ?? 'Correct this invoice with a reason and revision history'}>
                      <FileText size={14} /> Correct Invoice</button>
                  )}
                  {handOverButton}
                  {refundCancelButton}</>
              : detail.status === 'cancelled' || detail.status === 'refunded'
              ? <>{copyButtons}{isOwnerOrManager(profile?.role) && !isLateFeeInvoice && <button className="btn btn-secondary" onClick={openEdit} disabled={!docReady} title={docWaitTitle}>Correct Invoice</button>}{recordRefundDueButton}{refundCancelButton}</>
              : (detail.status === 'unpaid' || detail.status === 'draft') && Number(detail.paid_amount) === 0
                  && !(detail as any).is_topup && !(detail as any).is_exchange && detailPayments.length === 0
                  // 457: never settled; a once-settled one (its FOC taken off) gets Correct Invoice below.
                  && !detail.locked_at
              ? <>{copyButtons}
                  {!isLateFeeInvoice && <button className="btn btn-secondary" onClick={openEdit} disabled={!docReady} title={docWaitTitle}><FileText size={14} /> Edit Invoice</button>}
                  {handOverButton}
                  {refundCancelButton}
                  {settleButton}</>
              : detail.status === 'completed_foc'
              // CREATE-14: a completed FOC is undone with the guided Cancel
              // (Owners and Managers confirm it; staff request it). It returns
              // the stock and closes what the FOC gave.
              // 457 (the Owner, 22 Oct 2026): Owners and Managers correct it
              // as a paid invoice, with a reason and the revision history
              // (staff never: staffMayCorrect is only asked for paid and
              // part-paid invoices, and the server refuses them).
              ? <>{copyButtons}
                  {canCorrectInvoice && (
                    <button className="btn btn-secondary" onClick={openEdit} disabled={!docReady}
                      title={docWaitTitle ?? 'Correct this invoice with a reason and revision history'}>
                      <FileText size={14} /> Correct Invoice</button>
                  )}
                  {handOverButton}
                  {refundCancelButton}</>
              : <>{copyButtons}
                  {canCorrectInvoice && needsAuditedCorrection &&
                    <button className="btn btn-secondary" onClick={openEdit} disabled={!docReady}
                      title={docWaitTitle ?? 'Correct this invoice with a reason and revision history'}>
                      <FileText size={14} /> Correct Invoice</button>}
                  {handOverButton}
                  {refundCancelButton}
                  {settleButton}</>
          }>
          <div className="form-grid">
            {detailReloadError && (
              <div className="alert alert-warning invoice-refresh-error" role="alert" data-testid="invoice-detail-reload-error">
                <div>{detailReloadError}</div>
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => void reloadStaleDetail()}><RefreshCw size={13} /> Reload</button>
              </div>
            )}
            {detailStale && (
              <div className="alert alert-warning invoice-refresh-error" role="alert" data-testid="invoice-detail-stale">
                <div><strong>This invoice was changed by another user or tab</strong> since it was opened. What you have entered here is kept; reload to see the current figures before recording anything.</div>
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => void reloadStaleDetail()}><RefreshCw size={13} /> Reload invoice</button>
              </div>
            )}
            {detailUpdatedNote && (
              <div className="alert alert-info" role="status" data-testid="invoice-detail-updated" style={{ marginBottom: 0 }}>{detailUpdatedNote}</div>
            )}
            {/* Correction lives in the footer now, once, beside Refund / Cancel.
                An ordinary unpaid invoice offers Edit Invoice there instead. */}
            {requestBanner && (
              <div className={`alert ${requestBanner.kind === 'waiting' ? 'alert-info' : 'alert-warning'}`} role="status"
                data-testid="invoice-request-banner" style={{ marginBottom: 0 }}>
                <div>{requestBanner.text}</div>
              </div>
            )}
            <div data-testid="invoice-detail-date"><strong>Invoice date: {displayInvoiceDate(detail)}</strong>
            </div>
            {Number((detail as any).manual_discount ?? 0) > 0 && (
              <p data-testid="invoice-detail-discount-reason" style={{ fontSize: 12.5, margin: 0 }}>
                Manual discount {money(Number((detail as any).manual_discount))} · internal reason:{' '}
                {String((detail as any).manual_discount_reason ?? '').trim()
                  ? <strong>{(detail as any).manual_discount_reason}</strong>
                  : <em>none recorded (given before reasons were required)</em>}
              </p>
            )}
            {instalmentText(detail as any, methods) && <p>{instalmentText(detail as any, methods)}</p>}
            {/* 456: the note the copies print, as they print it. */}
            {printedNote(detail) && (
              <div data-testid="invoice-detail-print-note" style={{ fontSize: 12.5 }}>
                <strong>Note printed on the invoice</strong>
                <div style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{printedNote(detail)}</div>
              </div>
            )}
            <InvoiceFinancePanel invoiceId={detail.id} canManage={isOwnerOrManager(profile?.role)} role={profile?.role} payments={detailPayments} methods={methods} stores={stores}
              paymentLabel={(paymentId, fallback) => paymentLabel(detailPayments.find(x => x.id === paymentId) ?? { id: paymentId }, fallback)}
              usedValue={detailUsedValue}
              requestedMode={financeRequest?.mode ?? null} requestedPaymentId={financeRequest?.paymentId ?? null}
              onRequestHandled={() => setFinanceRequest(null)}
              onActiveChange={active => { financeActiveRef.current = active; }}
              onChanged={async () => {
                // The action is recorded. From here a failure is a display
                // failure: said beside the invoice, never as a failed action.
                const id = detail.id;
                noteLocalChangeRef.current([id]);
                try { await refreshDetail(id); setDetailReloadError(null); }
                catch (e: any) {
                  setDetailReloadError(`The change was saved. This invoice could not be reloaded just now${e?.message ? ` (${e.message})` : ''} — reload to see its updated figures. Do not repeat the action.`);
                }
                void refreshList({ afterSave: 'The change was saved', changed: [id] });
              }} />
            {isOwnerOrManager(profile?.role) && <DocumentLinksPanel key={detail.id} docKind="invoice" docId={detail.id} reloadKey={linksKey} />}
            {focErr && <div className="alert alert-danger" style={{ fontSize: 12.5 }}>{focErr}</div>}
            {detailExchange?.found && (
              <div style={{ border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: '10px 12px', background: 'var(--surface-2)', fontSize: 12.5 }}>
                <div style={{ fontWeight: 700, marginBottom: 4 }}>Exchange Invoice — {detailExchange.exchange_no}</div>
                <div style={{ color: 'var(--text-muted)' }}>Original invoice: <b>{detailExchange.original_invoice_no}</b>{detailExchange.reason ? <> · Reason: {detailExchange.reason}</> : null}</div>
                {/* 456 (item 6, the exchange half): the exchange's own note, as its copies print it. */}
                {exchangeNote(detailExchange) && (
                  <div data-testid="invoice-detail-exchange-note" style={{ color: 'var(--text-muted)', whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>
                    Note: {exchangeNote(detailExchange)}</div>
                )}
                <div style={{ marginTop: 6 }}>
                  <div style={{ fontWeight: 600 }}>Returned</div>
                  {(detailExchange.returned_items ?? []).map((r: any, i: number) => (
                    <div key={i} style={{ display: 'flex', justifyContent: 'space-between' }}><span>{r.product} × {r.quantity}</span><span>{money(Number(r.line_total))}</span></div>
                  ))}
                  <div style={{ fontWeight: 600, marginTop: 4 }}>Replacement</div>
                  {(detailExchange.replacement_items ?? []).map((r: any, i: number) => (
                    <div key={i} style={{ display: 'flex', justifyContent: 'space-between' }}><span>{r.product} × {r.quantity}</span><span>{money(Number(r.line_total))}</span></div>
                  ))}
                  <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 4, color: 'var(--success)' }}><span>Exchange credit</span><span>− {money(Number(detailExchange.exchange_credit_applied ?? 0))}</span></div>
                  {Number(detailExchange.nonrefundable ?? 0) > 0 && <div style={{ display: 'flex', justifyContent: 'space-between', color: 'var(--text-muted)' }}><span>Non-refundable difference</span><span>{money(Number(detailExchange.nonrefundable))}</span></div>}
                  {Number(detailExchange.foc_waived ?? 0) > 0 && <div style={{ display: 'flex', justifyContent: 'space-between', color: 'var(--success)' }}><span>FOC (waived top-up)</span><span>− {money(Number(detailExchange.foc_waived))}</span></div>}
                  {/* 568: a manual discount given on the exchange. */}
                  {Number((detail as any).manual_discount ?? 0) > 0 && <div style={{ display: 'flex', justifyContent: 'space-between', color: 'var(--success)' }}><span>Manual discount</span><span>− {money(Number((detail as any).manual_discount))}</span></div>}
                  <div style={{ display: 'flex', justifyContent: 'space-between', fontWeight: 700, marginTop: 2 }}><span>Net top-up paid</span><span>{money(Number(detailExchange.net_topup ?? 0))}</span></div>
                </div>
                <div style={{ color: 'var(--text-muted)', marginTop: 6 }}>Processed by {detailExchange.processed_by ?? '—'} · {detailExchange.processing_store ?? ''}</div>
              </div>
            )}
            {/* Summary */}
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <div>
                <div style={{ fontSize: 12.5, color: 'var(--text-muted)' }}>{stores.find(s => s.id === detail.store_id)?.name ?? (txt(detailNames?.store_name) || '—')} · {custName(detail.customer_id)}
                  {(() => {
                    const phone = phoneOf(detail.customer_id);
                    return phone ? <> · <span data-testid="invoice-detail-customer-phone">{phone}</span></> : null;
                  })()}</div>
                <div style={{ marginTop: 4 }}><StatusBadge s={detail.status} /></div>
              </div>
              <div style={{ textAlign: 'right' }}>
                {(() => {
                  // 13 Nov 2026 (walletCreditLines.mjs): as on every copy,
                  // wallet credit is a line under Discount and Total is what it
                  // left to pay; Paid counts money only. Payments Recorded below
                  // keeps every payment, wallet included: staff correct them there.
                  const w = walletCopy();
                  if (!w) return <>
                    <div style={{ fontSize: 20, fontWeight: 700, fontFamily: 'var(--font-display)' }}>{money(detail.total_amount)}</div>
                    <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>Paid {money(detail.paid_amount)}</div>
                  </>;
                  const labels = exchangeCopyLabels(detailExchange);
                  const row = (label: string, value: string, muted: boolean) => (
                    <div style={{ display: 'flex', justifyContent: 'space-between', gap: 16, fontSize: 12, color: muted ? 'var(--text-muted)' : undefined }}>
                      <span>{label}</span><span>{value}</span>
                    </div>);
                  return (
                    <div data-testid="invoice-wallet-totals" style={{ display: 'grid', gap: 2, minWidth: 230 }}>
                      {row('Subtotal', money(Number(detail.subtotal ?? 0)), true)}
                      {copyDiscountRows(detailExchange, detail).map(([k, v]) => <React.Fragment key={k}>{row(k, v, true)}</React.Fragment>)}
                      {w.lines.map(l => (
                        <React.Fragment key={l.label}>
                          <div data-testid="invoice-wallet-line">{row(l.label, `−${money(l.amount)}`, false)}</div>
                          {l.returned.map((n, k) => <div key={k} data-testid="invoice-wallet-note" style={{ fontSize: 11, color: 'var(--text-muted)' }}>{n}</div>)}
                        </React.Fragment>
                      ))}
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline', gap: 16, borderTop: '1px solid var(--border)', paddingTop: 2 }}>
                        <span style={{ fontSize: 12.5, fontWeight: 600 }}>{labels.totalLabel}</span>
                        <span data-testid="invoice-wallet-total" style={{ fontSize: 20, fontWeight: 700, fontFamily: 'var(--font-display)' }}>{money(w.totalLeft)}</span>
                      </div>
                      <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>Paid {money(w.moneyPaid)}</div>
                    </div>);
                })()}
                {Number(detail.foc_total ?? 0) > 0 && (
                  <div style={{ fontSize: 12, color: 'var(--success)', fontWeight: 600 }}>
                    {detail.is_full_foc ? 'Fully FOC' : 'Incl. FOC'} {money(Number(detail.foc_total))}
                  </div>
                )}
              </div>
            </div>

            {/* Affiliate selector — only while the invoice is unpaid and unlocked. */}
            {(detail.status === 'unpaid' || detail.status === 'draft') && Number(detail.paid_amount) === 0
              && !(detail as any).is_topup && !(detail as any).is_exchange && detailPayments.length === 0 && (
              <div style={{ border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: '10px 12px' }}>
                <div style={{ fontSize: 12.5, fontWeight: 700, marginBottom: 6 }}>Affiliate</div>
                {/* 528 (the user, 19 Nov 2026): only an Owner or Manager changes the
                    affiliate on an invoice already made (set_invoice_affiliate refuses
                    anyone else); Staff see it read only. */}
                {mayChangeInvoiceAffiliate(profile?.role) ? (
                <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
                  <SearchSelect style={{ maxWidth: 300, flex: 1 }}
                    placeholder="Search affiliate name, phone or email…"
                    value={(detail as any).affiliate_id ?? ((detail as any).affiliate_selection_explicit ? 'none' : effAffiliate?.affiliate_id ?? '')}
                    disabled={affiliateBusy}
                    onChange={v => changeInvoiceAffiliate(v === '' || v === 'none' ? null : v)}
                    options={[{ value: 'none', label: 'None — no affiliate for this invoice' }, ...affiliateOptions.map((a: any) => ({
                      value: a.affiliate_id,
                      label: a.full_name,
                      sublabel: [a.phone, a.email].filter(Boolean).join(' · ') || undefined,
                      search: `${a.full_name} ${a.phone ?? ''} ${a.email ?? ''}`,
                    }))]} />
                  {affiliateBusy && <span style={{ fontSize: 12, color: 'var(--text-muted)' }}>Saving…</span>}
                </div>
                ) : (
                  <div data-invoice-affiliate-readonly style={{ fontSize: 13 }}>
                    {effAffiliate?.has_affiliate && effAffiliate.source === 'invoice' ? effAffiliate.full_name : 'None chosen for this invoice'}
                  </div>
                )}
                {affiliateErr && <div style={{ fontSize: 12, color: 'var(--danger)', marginTop: 4 }}>{affiliateErr}</div>}
                {effAffiliate?.has_affiliate ? (
                  <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 5 }}>
                    {effAffiliate.source === 'invoice'
                      ? <>Chosen for this invoice: <strong>{effAffiliate.full_name}</strong> earns Tier 1.</>
                      : <>From this customer's referrer: <strong>{effAffiliate.full_name}</strong> earns Tier 1{effAffiliate.tier2_name ? <> and {effAffiliate.tier2_name} earns Tier 2</> : null}.</>}
                    {effAffiliate.is_registered_affiliate === false && (
                      <span style={{ color: 'var(--danger)' }}> This person is not a registered affiliate, so no commission will be paid.</span>
                    )}
                    {effAffiliate.is_registered_affiliate && effAffiliate.is_active_affiliate === false && (
                      <span style={{ color: 'var(--danger)' }}> Their affiliate account is not active, so commission will be blocked.</span>
                    )}
                  </div>
                ) : (detail as any).affiliate_selection_explicit && !(detail as any).affiliate_id ? (
                  // 572: "None" is a choice of its own: without it the customer's referrer would earn.
                  <div data-invoice-affiliate-none style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 5 }}>
                    None chosen: no affiliate earns on this invoice, not the customer's referrer either.
                  </div>
                ) : (
                  <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 5 }}>
                    This customer has no referrer, so no affiliate is credited unless {mayChangeInvoiceAffiliate(profile?.role) ? 'you choose one' : 'an Owner or Manager chooses one'}.
                  </div>
                )}
                <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 4 }}>
                  {mayChangeInvoiceAffiliate(profile?.role)
                    ? 'Choose a different affiliate to credit this sale instead. This can be changed until the invoice is paid.'
                    : INVOICE_AFFILIATE_LOCKED_HINT}
                </div>
              </div>
            )}

            {/* 538 (M12, 25 Nov 2026): the Owner corrects this invoice's kept commission rates and line kinds. */}
            {isOwner(profile?.role) && <div><CommissionBasisCorrection invoiceId={detail.id} role={profile?.role} onSaved={() => { void refreshDetail(detail.id).catch(() => undefined); }} /></div>}

            {revisions.length > 0 && (
              <div style={{ background: 'var(--surface-2)', borderRadius: 'var(--radius-sm)', padding: 10 }}>
                <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 6 }}>
                  Corrections ({revisions.length})
                </div>
                {revisions.map(r => (
                  <div key={r.revision_no} style={{ fontSize: 12, marginBottom: 4 }}>
                    <strong>#{r.revision_no}</strong>{' '}
                    {displayDateTime(r.edited_at)} — {r.edited_by_name ?? 'Unknown'}
                    <div style={{ color: 'var(--text-muted)' }}>
                      Was S${Number(r.old_total ?? 0).toFixed(2)} ({String(r.from_status ?? '').replace(/_/g,' ')})
                      {r.edit_reason ? ` · ${r.edit_reason}` : ''}
                    </div>
                  </div>
                ))}
              </div>
            )}
            {sendErr && <div className="alert alert-danger"><span>⚠</span><div>{sendErr}</div></div>}
            {sendNote && <div className="alert alert-info" data-testid="invoice-send-note"><span>ℹ</span><div>{sendNote}
              {/* AFTER-M3: the share sheet from a tap of its own, or the mail link again. */}
              {emailRetry?.invoiceId === detail.id && emailRetry.shareAgain && (
                <div style={{ marginTop: 6 }}><button type="button" className="btn btn-primary btn-sm" onClick={() => void shareEmailAgain()}>
                  <Mail size={13} /> Share the PDF</button></div>
              )}
              {emailRetry?.invoiceId === detail.id && emailRetry.mailto && (
                <div style={{ marginTop: 6 }}><a href={emailRetry.mailto}>Open the email again</a></div>
              )}
            </div></div>}
            {creditNote && <div className="alert alert-info" role="status" data-testid="credit-balance-unread"><span>ℹ</span><div>{creditNote}</div></div>}

            {/* 572: not on the invoice of an exchange, whose items left the store with it; one that has a warehouse can be set back. */}
            {isOwnerOrManager(profile?.role) && ['draft','unpaid','partially_paid'].includes(detail.status)
              && (!(detail as any).is_exchange || (detail as any).fulfil_warehouse_id) && (
              <div>
                <div style={{ fontSize: 12.5, fontWeight: 700, marginBottom: 4 }}>Fulfil from</div>
                <select value={(detail as any).fulfil_warehouse_id ?? ''} disabled={fulfilBusy} style={{ maxWidth: 280 }}
                  onChange={e => setFulfilment(e.target.value === '' ? null : e.target.value)}>
                  <option value="">This store's stock</option>
                  {warehouses.map(w => <option key={w.id} value={w.id}>{w.name} (warehouse)</option>)}
                </select>
                <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 4 }}>
                  Choosing a warehouse takes the goods out of warehouse stock instead of this store's.
                  What it sent and came back in good condition, and what a promotion contains, comes from the store.
                  The invoice still belongs to the store for pricing, commission and reporting.
                  Owner/Manager only.
                </div>
                {fulfilErr && <div className="alert alert-danger" style={{ marginTop: 6, marginBottom: 0 }}><span>⚠</span><div>{fulfilErr}</div></div>}
              </div>
            )}

            {detailRevisions.length > 0 && (
              <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>
                <b>Edit history:</b> {detailRevisions.map(r =>
                  `#${r.revision_no} ${displayDateTime(r.edited_at)}${r.edit_reason ? ` — ${r.edit_reason}` : ''}`
                ).join(' · ')}
              </div>
            )}
            {/* The event this invoice is a sale of (370). */}
            {(detailEvent?.event || canTagEvents) && (
              <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap', fontSize: 12.5 }}>
                <strong>Event:</strong>
                {detailEvent?.event
                  ? <span className="badge badge-primary">🎉 {detailEvent.event.event_name}</span>
                  : <span style={{ color: 'var(--text-muted)' }}>{detailEvent?.marked_not_event ? 'Marked as not an event sale' : 'Not an event sale'}</span>}
                {detailEvent?.event && (
                  <span style={{ color: 'var(--text-muted)', fontSize: 11.5 }}>
                    {detailEvent.event.source === 'event_day' ? '(dated on an event day at an event store)'
                      : detailEvent.event.source === 'ticket' ? '(holds a ticket)' : '(marked by staff)'}
                  </span>
                )}
                {canTagEvents && !['cancelled', 'refunded'].includes(String(detail.status)) && (
                  <select aria-label="Event sale" disabled={eventTagBusy} style={{ maxWidth: 260, fontSize: 12 }}
                    value="" onFocus={() => void loadEventsForTag()}
                    onChange={e => { if (e.target.value) void changeInvoiceEvent(e.target.value); }}>
                    <option value="">Change…</option>
                    {(detailEvent?.event?.override || detailEvent?.marked_not_event) && <option value="auto">Undo: let the date, store and tickets decide</option>}
                    <option value="none">Not an event sale</option>
                    {eventOptionsForTag.filter(e => e.id !== detailEvent?.event?.event_id).map(e => (
                      <option key={e.id} value={e.id}>Sale of {e.name}</option>
                    ))}
                  </select>
                )}
                {eventTagErr && <span style={{ color: 'var(--danger)', fontSize: 11.5 }}>{eventTagErr}</span>}
              </div>
            )}
            {isLateFeeInvoice && (
              <div className="alert alert-info" style={{ marginBottom: 0 }}><span>ℹ️</span><div>
                This invoice is a rental's late fee, charged and paid at its Return on the Special page. The late fee
                itself cannot be changed afterwards. A wrong payment method, amount or date is corrected on the payment
                below (Correct amount / date); to give money back, refund or cancel this invoice.
              </div></div>
            )}
            {/* Items */}
            <div>
              <label>Items</label>
              <table style={{ marginTop: 4 }}>
                <thead><tr><th>Product</th><th style={{ textAlign: 'right' }}>Qty</th><th style={{ textAlign: 'right' }}>Price</th><th style={{ textAlign: 'right' }}>Total</th></tr></thead>
                <tbody>
                  {detailItems.map(it => {
                    const isPromo = it.line_kind === 'promotion';
                    const fixed = isPromo ? detailPromoItems.filter(p => p.promotion_id === (it as any).promotion_id) : [];
                    const chosen = isPromo ? detailSelections.filter(s => s.invoice_item_id === it.id) : [];
                    // Therapy and credit packages fell through to "—", so a
                    // promotion containing therapy showed a row with no name
                    // once the invoice existed, even though the creation form
                    // named it correctly. Checked by id as well as item_type,
                    // since a chosen option carries the id without the type.
                    const subLabel = (x: any): string =>
                      `${x.product_id ? '📦' : x.voucher_id ? '🎟' : x.child_promotion_id ? '🧩' : x.therapy_package_id ? '🧖' : x.credit_package_id ? '💳' : '💆'} ${contentName(x)}`;
                    return (
                      <React.Fragment key={it.id}>
                        <tr>
                          <td>{it.line_kind === 'voucher' ? `🎟 ${itemName(it)}` : isPromo ? `🧩 ${itemName(it)}` : (it.line_kind === 'credit_package' || it.line_kind === 'premium_bundle') ? `💳 ${itemName(it)}` : it.line_kind === 'rental' ? `Rental: ${itemName(it)}` : itemName(it)}
                            {lineDiscountDetail(it)}
                            {priceOverrideDetail(it)}
                            {(() => { const tk = ticketDetail(it); return tk ? (
                              <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                                {tk.days && <div>Day{((it as any).event_days ?? []).length === 1 ? '' : 's'}: {tk.days}</div>}
                                {tk.people && <div>For: {tk.people}</div>}
                              </div>) : null; })()}
                            {isPromo && Number((it as any).topup_amount ?? 0) > 0 ? <div style={{ fontSize: 11, color: 'var(--danger)' }}>+ top-up {money(Number((it as any).topup_amount))}</div> : null}
                            {/* One discount per line: a line with a discount is not offered FOC. */}
                            {/* CREATE-19 (a): not for Inventory Managers, whom the database refuses. */}
                            {/* 457: nor on a once-settled (locked) invoice, which the database refuses
                                ("Invoice is locked"): its FOC changes through Correct Invoice. */}
                            {Number(it.foc_quantity ?? 0) === 0 && !lineHasDiscount(it) && entryKindOf(it) !== 'upgrade' && it.line_kind !== 'late_fee' && detail.status !== 'paid' && detail.status !== 'completed_foc'
                              && detail.status !== 'cancelled' && detail.status !== 'refunded' && Number(detail.paid_amount) === 0 && !detail.locked_at && canGiveFoc(profile?.role) && (
                              // 507: a credit package, premium bundle, voucher or therapy line is
                              // made FOC by an Owner or Manager only; Staff are told so instead.
                              canGiveFocOn(profile?.role, it.line_kind) ? (
                              <div style={{ fontSize: 11 }}>
                                <button className="btn btn-secondary btn-sm" style={{ padding: '1px 7px', fontSize: 10.5 }}
                                  onClick={() => { setFocLine(it); setFocQty(it.quantity); setFocReasonId(''); setFocNote(''); setFocErr(null); }}>
                                  Make FOC
                                </button>
                              </div>
                              ) : (
                              <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>{FOC_OWNER_ONLY_KINDS.includes(String(it.line_kind)) ? APPROVAL_MESSAGES.focOwnerOnly : 'FOC on this line: Owner or Manager only'}</div>
                              )
                            )}
                            {Number(it.foc_quantity ?? 0) > 0 && (
                              <div style={{ fontSize: 11, color: 'var(--success)', fontWeight: 600 }}>
                                {it.is_foc ? 'FOC' : `FOC ${it.foc_quantity} of ${it.quantity}`} — free {money(Number(it.foc_amount ?? 0))}
                                {it.foc_reason ? <span style={{ fontWeight: 400, color: 'var(--text-muted)' }}> · {it.foc_reason}</span> : null}
                                {detail.status !== 'paid' && detail.status !== 'completed_foc' && detail.status !== 'cancelled' && detail.status !== 'refunded' && Number(detail.paid_amount) === 0
                                  && !detail.locked_at && canGiveFoc(profile?.role) && (
                                  <button className="btn btn-secondary btn-sm" style={{ marginLeft: 6, padding: '1px 7px', fontSize: 10.5 }}
                                    disabled={focBusy} onClick={() => { setFocErr(null); setRemoveFocReason(''); setRemoveFocLine(it); }}>Remove FOC</button>
                                )}
                              </div>
                            )}
                          </td>
                          <td style={{ textAlign: 'right' }}>{it.quantity}</td>
                          <td style={{ textAlign: 'right' }}>{money(it.unit_price)}</td>
                          <td style={{ textAlign: 'right', fontWeight: 600 }}>{money(it.line_total)}</td>
                        </tr>
                        {fixed.map(f => (
                          <tr key={`f-${f.id}`}>
                            <td colSpan={4} style={{ paddingLeft: 26, fontSize: 12, color: 'var(--text-muted)', borderTop: 'none' }}>
                              └ {subLabel(f)} × {f.quantity * it.quantity} <span style={{ fontSize: 10.5 }}>(included)</span>
                            </td>
                          </tr>
                        ))}
                        {chosen.map(s => (
                          <tr key={`s-${s.id}`}>
                            <td colSpan={4} style={{ paddingLeft: 26, fontSize: 12, color: 'var(--text-muted)', borderTop: 'none' }}>
                              └ {subLabel(s)} × {s.quantity} <span style={{ fontSize: 10.5 }}>(chosen)</span>
                            </td>
                          </tr>
                        ))}
                      </React.Fragment>
                    );
                  })}
                </tbody>
              </table>
            </div>

            {/* Existing payments */}
            {detailServiceStaff.length > 0 && (
              <div>
                <label>Served by</label>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 4 }}>
                  {servedBy().map(p => <span key={p.id} className="badge badge-primary">{p.name}</span>)}
                </div>
              </div>
            )}

            {detailPayments.length > 0 && (
              <div>
                <label>Payments Recorded</label>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 4, marginTop: 4 }}>
                  {detailPayments.map(p => (
                    <div key={p.id} className="invoice-payment-record">
                      <span className="invoice-payment-record-label">{paymentLabel(p) || '—'} · {displayDay((p as any).effective_at || p.created_at)}
                        {(p as any).entry_kind === 'correction_reversal' ? ' · Reversal' : (p as any).entry_kind === 'correction_replacement' ? ' · Replacement' : ''}</span>
                      <span className="invoice-payment-record-actions">
                        <span style={{ fontWeight: 600 }}>{money(Number(p.amount) * ((p as any).entry_kind === 'correction_reversal' ? -1 : 1))}</span>
                        {/* Payment correction belongs with the payment it corrects.
                            It still opens the audited reversal-and-replacement
                            workflow, with its required reason and role check. */}
                        {canManageInvoice && (p as any).entry_kind !== 'correction_reversal'
                          && !detailPayments.some(r => (r as any).corrects_payment_id === p.id && (r as any).entry_kind === 'correction_reversal') && (
                          <button className="btn btn-secondary btn-sm"
                            onClick={() => setFinanceRequest({ mode: 'payment', paymentId: p.id })}
                            title="Correct this payment's amount or date, keeping the original receipt">
                            Correct amount / date</button>
                        )}
                      </span>
                    </div>
                  ))}
                </div>
                <p style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 6 }}>
                  Correcting a payment records a reversal and a replacement. The original receipt stays in this history.
                </p>
              </div>
            )}

            {/* 399: what the customer collected and what is still to collect,
                and every hand-over, "Nothing taken" and return. */}
            {goodsNote && <div role="status" className="alert alert-info" data-testid="invoice-goods-note" style={{ marginBottom: 0 }}><span>ℹ</span><div>{goodsNote}</div></div>}
            {(detailGoodsErr || (detailGoods && (detailGoods.open || detailGoods.history.length > 0 || detailGoods.specials.length > 0))) && (
              <InvoiceGoodsPanel goods={detailGoods} error={detailGoodsErr}
                onRecordReturn={isOwnerOrManager(profile?.role) ? () => setGoodsModal('return') : undefined} />
            )}

            {/* Payment entry (only if not fully paid). CREATE-19 (b): not on a
                completed FOC invoice, nor on a fully FOC one at S$0, which have
                no Record Payment. */}
            {detail.status !== 'paid' && detail.status !== 'cancelled' && detail.status !== 'refunded'
              && detail.status !== 'completed_foc' && !(detail.is_full_foc && Number(detail.total_amount) <= 0) && (() => {
              // Wallet Credit can never pay for a Credit Package or Premium Bundle.
              // If the invoice contains ANY such line, wallet methods are hidden
              // for the WHOLE invoice — the database enforces the same rule, so
              // this only spares the user a rejected attempt.
              const hasCreditLine = detailItems.some(it => it.line_kind === 'credit_package' || it.line_kind === 'premium_bundle');
              // 443: the wallet methods, from what the server says each can
              // pay of this invoice (payAvail, read for this invoice and its
              // customer now only), else from the customer's balance as before.
              const availNow = payAvail?.invoice_id === detail.id && payAvail?.customer_id === detail.customer_id ? payAvail : null;
              const walletOptions = walletMethodOptions({ methods: methods as any, availability: availNow,
                balances: !payWallet?.customer_id || payWallet.customer_id === detail.customer_id ? payWallet : null, money });
              // The payment's other rows count: what they already put on
              // Credit Package credit is not offered again (CREDIT-SPLIT-7).
              const packageFirstNote = (methodId: string, row: number) =>
                creditPackageFirstNote({ methodId, methods: methods as any, availability: availNow, money,
                  otherLines: payLines.filter((_, j) => j !== row) });
              const walletSources = walletBySource(payWallet);
              return (
              <div>
                {payErr && <div className="alert alert-danger"><span>⚠</span><div>{payErr}</div></div>}
                <label>Record Payment <span style={{ fontWeight: 400, color: 'var(--text-muted)' }}>— split across methods if needed</span></label>
                {hasCreditLine && (
                  <div className="alert alert-info" style={{ margin: '6px 0' }}>
                    <span>💳</span>
                    <div>Wallet Credit cannot be used to purchase a Credit Package or Premium Bundle.</div>
                  </div>
                )}
                {/* 476 (the Owner, 27 Oct 2026, answer E): who receives a
                    package's credit when it is not the invoice's customer. */}
                {creditReceiverNotes(payReceivers, detail).map(note => (
                  <div key={note} role="note" className="alert alert-info" data-testid="credit-receiver-note" style={{ margin: '6px 0' }}>
                    <span>ℹ</span>
                    <div>{note}</div>
                  </div>
                ))}
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8, marginTop: 6 }}>
                  {payLines.map((pl, i) => (
                    <React.Fragment key={i}>
                    <div className="invoice-payment-row" ref={el => { payLineRows.current[i] = el; }} style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                      <InvoiceSearchSelect value={pl.payment_method_id} placeholder="Select payment method"
                        onChange={id => { setPayLines(ls => ls.map((l, j) => j === i ? { ...l, payment_method_id: id } : l)); showPayQr(i, id, false); }}
                        options={[
                          // An arrangement, offered beside the methods because
                          // that is where a person looks for it — but it is
                          // never sent as a payment method.
                          { value: INSTALMENT_METHOD, label: 'Instalment' },
                          ...methods.filter((m: any) => !m.is_wallet_credit).map((m: any) => ({ value: m.id, label: m.name })),
                          // 443: each wallet method with what it can pay of
                          // THIS invoice, Credit Package first (the server's
                          // order); none on an invoice that sells credit.
                          ...(hasCreditLine ? [] : walletOptions)]} />
                      <input type="number" min={0} step={0.01} value={pl.amount || ''}
                        placeholder="Amount" style={{ width: 110 }}
                        onChange={e => setPayLines(ls => ls.map((l, j) => j === i ? { ...l, amount: +e.target.value } : l))} />
                      {pl.payment_method_id !== INSTALMENT_METHOD &&
                        <PaymentQrLineAction qr={storeQrFor(pl.payment_method_id)} buttonRef={payQrButtonRef(i, false)}
                          onShow={() => showPayQr(i, pl.payment_method_id, false)} />}
                      <button className="btn btn-secondary btn-sm btn-icon" onClick={() => setPayLines(ls => ls.filter((_, j) => j !== i))} disabled={payLines.length === 1}><X size={13} /></button>
                    </div>
                    {/* 443 (CREDIT-SPLIT-6): Credit Package credit is used first by default. */}
                    {packageFirstNote(pl.payment_method_id, i) && (
                      <p role="note" style={{ margin: '-4px 0 0', fontSize: 11.5, color: 'var(--text-muted)' }}>
                        {packageFirstNote(pl.payment_method_id, i)}
                      </p>
                    )}
                    {pl.payment_method_id === INSTALMENT_METHOD && (
                      <InstalmentPortionFields
                        value={pl.instalment ?? emptyPortion}
                        onChange={v => setPayLines(ls => ls.map((l, j) => j === i ? { ...l, instalment: v } : l))}
                        methods={methods}
                        receivedNow={pl.amount || 0}
                        onReceivedNow={n => setPayLines(ls => ls.map((l, j) => j === i ? { ...l, amount: n } : l))}
                        error={payLineErrors[i] ?? null}
                        onMethodPicked={id => showPayQr(i, id, true)}
                        methodAside={<PaymentQrLineAction qr={storeQrFor(pl.instalment?.method_id)} buttonRef={payQrButtonRef(i, true)}
                          onShow={() => showPayQr(i, pl.instalment?.method_id ?? '', true)} />} />
                    )}
                    </React.Fragment>
                  ))}
                </div>
                <button className="btn btn-secondary btn-sm" style={{ marginTop: 8 }} onClick={() => setPayLines(ls => [...ls, { payment_method_id: '', amount: 0 }])}><Plus size={13} /> Split Payment</button>
                <div className="form-group" style={{ marginTop: 12, maxWidth: 220 }}>
                  <label>Date received</label>
                  <input type="date" value={payDate} max={singaporeToday()}
                    onChange={e => setPayDate(e.target.value)} />
                  <small>Sales are reported on this date. Defaults to today; set it back if the money arrived earlier.</small>
                </div>
                {/* The instalment checkbox that used to sit here imposed ONE
                    arrangement on the whole invoice, so a part-cash,
                    part-instalment settlement could not be recorded. Instalment
                    is now a choice on the payment line it belongs to. */}
                {payOutcome && <div role="status" className="alert alert-info" style={{ marginTop: 10 }}><span>ℹ️</span><div>{payOutcome}</div></div>}
                {payBlockedReason && payLines.some(p => p.amount > 0 || p.payment_method_id) &&
                  <p role="status" style={{ marginTop: 8, fontSize: 12, color: 'var(--text-muted)' }}>{payBlockedReason}</p>}
                {!hasCreditLine && payWallet && Number(payWallet.available_total ?? 0) > 0 && (
                  <div style={{ marginTop: 10, fontSize: 11.5, color: 'var(--text-muted)' }} data-testid="wallet-summary">
                    {/* 443 (CREDIT-SPLIT-3, 4, 8): the wallet by where the
                        credit came from; before 443, by kind as it was. */}
                    Wallet: <strong>{money(Number(payWallet.available_total))}</strong> held —
                    {' '}{walletSources
                      ? walletSources.map(g => `${g.name} ${money(g.total)} (${g.parts.map(([n, v]) => `${n} ${money(v)}`).join(', ')})`).join(' · ')
                      : (['paid','bonus','legacy','promotional','exchange'] as const)
                          .filter(k => Number(payWallet.categories?.[k] ?? 0) > 0)
                          .map(k => `${k} ${money(Number(payWallet.categories[k]))}`).join(' · ')}
                    <div>Each wallet method pays only from its own credit, and only for what that credit may buy: the amount beside it is what it can pay of this invoice. Credit Package credit is listed first. Credit-funded value earns no commission.</div>
                  </div>
                )}

                <div style={{ marginTop: 12, padding: 12, background: 'var(--surface-2)', borderRadius: 'var(--radius-sm)', fontSize: 13 }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between' }}><span>Balance due</span><strong>{money(Number(detailFinancial?.outstanding ?? 0))}</strong></div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 4 }}><span>This payment</span><strong>{money(payTotal)}</strong></div>
                  {payTotal >= Number(detailFinancial?.outstanding ?? 0) - 0.001 && payTotal > 0 && (
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6, marginTop: 8, color: 'var(--success)', fontWeight: 600 }}>
                      <CheckCircle2 size={15} /> This completes the invoice — {Number(detailGoods?.collected_total ?? 0) > 0
                        ? 'the goods not yet collected will be deducted.' : 'stock will be deducted.'}
                    </div>
                  )}
                </div>
                {/* 399: a part payment asks what the customer took now. */}
                {askGoods && detailGoods && (
                  <HandoverQuestion goods={detailGoods} answer={handoverAnswer} pick={handoverPick}
                    onAnswer={setHandoverAnswer} onPick={setHandoverPick} disabled={payBusy} />
                )}
                {!askGoods && detailGoods?.fulfil_from_warehouse && detailGoods.to_collect_total > 0
                  && payTotal > 0 && payTotal < Number(detailFinancial?.outstanding ?? 0) - 0.005 && (
                  <p style={{ marginTop: 8, fontSize: 12, color: 'var(--text-muted)' }}>
                    This invoice is fulfilled from a warehouse. When it is paid in full, the warehouse sends what it has not sent yet.
                    What it sent and came back in good condition, and what a promotion contains, comes from the store.
                  </p>
                )}
              </div>
              );
            })()}
          </div>
        </Modal>
      )}

      {/* 399: Hand over items, and Record items returned (Owner/Manager). */}
      {detail && detailGoods && detailGoods.invoice_id === detail.id && goodsModal === 'handover' && (
        <HandoverModal goods={detailGoods} onClose={() => setGoodsModal(null)} onDone={msg => void goodsDone(msg)} />
      )}
      {detail && detailGoods && detailGoods.invoice_id === detail.id && goodsModal === 'return' && (
        <ReturnItemsModal goods={detailGoods} onClose={() => setGoodsModal(null)} onDone={msg => void goodsDone(msg)} />
      )}

      {therapyNote && (
        <div role="status" className="alert alert-info" data-testid="correction-therapy-note" style={{ margin: '12px 0' }}>
          <div>{therapyNote}</div>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => setTherapyNote(null)}>Dismiss</button>
        </div>
      )}

      {/* Refund / cancel request modal */}
      {createdPending && (
        <div role="alert" className="alert alert-warning" style={{ margin: '12px 0' }}>
          <span>⚠</span>
          <div>
            {createdPending.message}
            <div style={{ marginTop: 8, display: 'flex', gap: 8 }}>
              <button className="btn btn-secondary btn-sm" onClick={async () => {
                const { data, error } = await supabase.from('invoices').select('*').eq('id', createdPending.id).single();
                if (error || !data) return;
                setCreatedPending(null);
                await openDetail(data as Invoice);
              }}>Open the invoice</button>
              <button className="btn btn-secondary btn-sm" onClick={() => setCreatedPending(null)}>Dismiss</button>
            </div>
          </div>
        </div>
      )}

      {detail && guidedOpen && (
        <InvoiceGuidedAction
          invoiceId={detail.id}
          canApprove={isOwnerOrManager(profile?.role)}
          role={profile?.role} viewerId={profile?.id}
          paymentLabel={(paymentId, fallback) => paymentLabel(detailPayments.find(x => x.id === paymentId) ?? { id: paymentId }, fallback)}
          onClose={() => setGuidedOpen(false)}
          onDone={async () => {
            // The open invoice first, so the figures behind the dialog are the
            // ones the action just produced; then the list behind it.
            const id = detail.id;
            noteLocalChangeRef.current([id]);
            // The list behind the dialog does not wait on the invoice re-read:
            // if that fails the dialog says so and offers its own retry, and
            // the list must still show what the action did.
            void refreshList({ afterSave: 'The action was recorded', changed: [id] });
            await refreshDetail(id);
          }} />
      )}

      {payQrView && detail && (
        <PaymentQrPopup qr={payQrView.qr} image={payQrView.image} amount={payQrView.amount}
          reference={detail.invoice_no} onClose={() => setPayQr(null)}
          returnFocusTo={() => payQrReturnFocus(payQrView.line, payQrView.instalment)} />
      )}
      {/* CREATE-19 (f): Confirm FOC asks first. */}
      {confirmFocOpen && detail && (
        <Modal title="Confirm FOC invoice" maxWidth={420} onClose={() => setConfirmFocOpen(false)}
          footer={<>
            <button className="btn btn-secondary" onClick={() => setConfirmFocOpen(false)}>Cancel</button>
            <button className="btn btn-primary" onClick={() => void handleConfirmFoc()} disabled={focBusy}>
              <Sparkles size={15} /> {focBusy ? 'Confirming…' : 'Confirm FOC'}</button>
          </>}>
          <p style={{ margin: 0 }} data-testid="confirm-foc-question">
            This closes {detail.invoice_no} as free of charge and takes the stock. To undo it later, use Refund / Cancel.
          </p>
        </Modal>
      )}
      {/* CREATE-19 (f): Remove FOC, with an optional reason kept with the change. */}
      {removeFocLine && (
        <Modal title="Remove FOC" maxWidth={420} onClose={() => setRemoveFocLine(null)}
          footer={<>
            <button className="btn btn-secondary" onClick={() => setRemoveFocLine(null)}>Cancel</button>
            <button className="btn btn-primary" onClick={() => void handleRemoveLineFoc(removeFocLine.id, removeFocReason)} disabled={focBusy}>
              {focBusy ? 'Removing…' : 'Remove FOC'}</button>
          </>}>
          <div className="form-grid">
            {focErr && <div className="alert alert-danger" style={{ fontSize: 12.5 }}>{focErr}</div>}
            <p style={{ margin: 0 }}>The line is charged again at its price.</p>
            <label>Reason (optional)
              <input value={removeFocReason} maxLength={300} onChange={e => setRemoveFocReason(e.target.value)}
                placeholder="Why the FOC is taken off" /></label>
          </div>
        </Modal>
      )}
      {/* 417 (CREATE-14; the Owner, Q4 = A): a short reason, kept in the history. */}
      {deleteFor && (
        <Modal title={`Delete invoice ${deleteFor.invoice_no}`} maxWidth={420} confirmClose={!!deleteReason.trim()} onClose={closeDelete}
          footer={<>
            <button className="btn btn-secondary" onClick={closeDelete}>Cancel</button>
            <button className="btn btn-danger" onClick={() => void handleDelete()} disabled={deleteBusy || deleteCheck !== 'ok' || !deleteReason.trim()}
              title={deleteCheck === 'checking' ? 'Checking this invoice…' : undefined}>
              <Trash2 size={13} /> {deleteBusy ? 'Deleting…' : 'Delete invoice'}</button>
          </>}>
          <div className="form-grid">
            {deleteErr && <div className="alert alert-danger" role="alert" style={{ fontSize: 12.5 }}>{deleteErr}</div>}
            <p style={{ margin: 0 }}>Only a draft or unpaid invoice can be deleted. Anything else is undone with Refund / Cancel.</p>
            <label>Reason for deleting *
              <input value={deleteReason} maxLength={300} autoFocus aria-required
                onChange={e => { setDeleteReason(e.target.value); if (deleteErr && deleteCheck === 'ok') setDeleteErr(null); }}
                placeholder="e.g. Made twice by mistake" /></label>
            <small style={{ color: 'var(--text-muted)' }}>Kept in the invoice history.</small>
          </div>
        </Modal>
      )}
      {focLine && (
        <Modal title="Make line FOC" maxWidth={420} onClose={() => setFocLine(null)}
          footer={<>
            <button className="btn btn-secondary" onClick={() => setFocLine(null)}>Cancel</button>
            <button className="btn btn-primary" onClick={handleApplyLineFoc} disabled={focBusy || lineHasDiscount(focLine)}>
              {focBusy ? 'Applying…' : 'Apply FOC'}
            </button>
          </>}>
          <div className="form-grid">
            {focErr && <div className="alert alert-danger" style={{ fontSize: 12.5 }}>{focErr}</div>}
            {lineHasDiscount(focLine) && (
              <div className="alert alert-warning" role="alert" style={{ fontSize: 12.5 }}>
                This line already has a discount. A line has FOC or one discount, never both: correct the
                invoice to change its discount to FOC.
              </div>
            )}
            <div style={{ fontSize: 12.5, color: 'var(--text-muted)' }}>
              The full quantity still leaves inventory and any entitlement is still created — only the charge is waived.
            </div>
            <div>
              <label>Free quantity (of {focLine.quantity})</label>
              <select value={String(focQty)} onChange={e => setFocQty(+e.target.value)}>
                {Array.from({ length: Math.min(Math.max(0, Math.floor(focLine.quantity || 0)), 100) }, (_, k) => k + 1)
                  .filter(q => q === focLine.quantity || entryKindOf(focLine) !== 'standard').map(q => (
                  <option key={q} value={q}>{q === focLine.quantity ? `All ${q} (full FOC)` : `${q} free`}</option>
                ))}
              </select>
              {entryKindOf(focLine) === 'standard' && focLine.quantity > 1 && (
                <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 4 }} data-foc-whole-line>
                  A Standard ticket is free for everyone on its line. Someone who pays goes on a line of their own first, with Edit Invoice.
                </div>
              )}
            </div>
            <div>
              <label>Reason <span style={{ color: 'var(--danger)' }}>*</span></label>
              <select value={focReasonId} onChange={e => setFocReasonId(e.target.value)}>
                <option value="">— Select a reason —</option>
                {focReasons.map(r => <option key={r.id} value={r.id}>{r.label}{r.requires_note ? ' (note required)' : ''}</option>)}
              </select>
            </div>
            <div>
              <label htmlFor="foc-note">Note (internal, not printed)</label>
              <input id="foc-note" value={focNote} onChange={e => setFocNote(e.target.value)} placeholder="Optional unless the reason requires it" />
            </div>
          </div>
        </Modal>
      )}

    </div>
  );
};

export default InvoicesPage;
