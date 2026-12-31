import React, { useEffect, useState, useCallback, useRef } from 'react';
import { supabase } from '../lib/supabase';
import { useAuth } from '../context/AuthContext';
import { Store, UnlimitedTherapyPackage, PurchasedTherapyEntitlement, isOwnerOrManager } from '../types';
import { Modal, DateModal, ReasonModal } from '../components/ui';
import { useChangedSinceOpened } from '../hooks/useChangedSinceOpened';
import { RefreshCw, Plus, Sparkles, Search, CalendarClock, Play, Ban, Gift, Pencil } from 'lucide-react';
import StorePriceEditor from '../components/StorePriceEditor';
import { SearchSelect } from '../components/SearchSelect';
import { CustomerTherapySummary } from '../components/therapy/CustomerTherapySummary';
import { VoucherClaimPanel } from '../components/therapy/VoucherClaimPanel';
import { BenefitChoicePanel } from '../components/therapy/BenefitChoicePanel';
import { PurchasedClaimPanel } from '../components/therapy/PurchasedClaimPanel';
import { CoverageLine, coveredFrom, serviceLimit, shortLimit } from '../components/therapy/coverage';
import { HolidayAdmin } from '../components/therapy/HolidayAdmin';
import { RecalculationPreview } from '../components/therapy/TherapyDiagnostics';
import { CreditSpendingRules } from '../components/therapy/CreditSpendingRules';
import { creditCategoryWords } from '../lib/therapy/creditCategories.mjs';
import '../components/therapy/therapy.css';
import { purchasedStatusOn } from '../lib/therapy/status';
import { calendarDate } from '../lib/calendarDates';
import { canSetOwnCommissionRates, COMMISSION_RATE_NOTES, ownRatesError, ownRateText, ownRateValue } from '../lib/permissions/commissions';

const money = (n: number) => `S$${Number(n ?? 0).toFixed(2)}`;
// A Singapore day as dd/mm/yyyy, whatever the device's time zone: a date-only
// value is that day (read as a Date, it showed the day before west of UTC).
const d = (s?: string | null) => {
  const day = calendarDate(s, 'Asia/Singapore');
  return day ? day.split('-').reverse().join('/') : '—';
};
const sgToday = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Singapore' });
// 422: the lists never send a deleted customer's name or phone (rule 9).
const customerLabel = (e: { customer_name?: string | null }) => e.customer_name ?? 'Deleted customer';

const PSTATUS: Record<string, { cls: string; label: string }> = {
  pending_activation: { cls: 'badge-accent', label: 'Pending Activation' },
  scheduled: { cls: 'badge-primary', label: 'Scheduled' },
  active: { cls: 'badge-success', label: 'Active' },
  expired: { cls: 'badge-muted', label: 'Expired' },
  cancelled: { cls: 'badge-danger', label: 'Cancelled' },
  refunded: { cls: 'badge-danger', label: 'Refunded' },
};

// Where a reward's vouchers stand, in the words staff use (Vouchers to hand
// over). Every row there is a voucher allowance: 'active' means nothing is
// left to hand over (all collected, or the rest withdrawn by a refund). A
// reward whose sale was refunded, cancelled or deleted (blocked_reason, which
// the row shows in red) can never be handed over: "Sale closed", not "To hand
// over", even while the server still keeps it waiting. "Handed over" only when
// nothing was withdrawn: a reward with 2 handed over and 8 withdrawn by a
// refund reads "Sale closed" (or "Withdrawn" where the sale is still open). A
// reward whose rest was withdrawn while its sale stays open (an Owner or Manager
// ended the package after some were handed over) is still waiting on the
// server, with nothing left: "Withdrawn" too, not "To hand over".
const voucherStatus = (e: { status?: string | null; status_now?: string | null;
                            remaining?: number | null; deadline_passed?: boolean | null;
                            revoked_qty?: number | null; blocked_reason?: string | null }) => {
  const s = String(e.status_now ?? e.status ?? '');
  if (s === 'cancelled') return { cls: 'badge-muted', label: 'Cancelled' };
  if (s === 'active') {
    if (Number(e.revoked_qty ?? 0) <= 0) return { cls: 'badge-success', label: 'Handed over' };
    return e.blocked_reason ? { cls: 'badge-muted', label: 'Sale closed' } : { cls: 'badge-muted', label: 'Withdrawn' };
  }
  if (e.blocked_reason) return { cls: 'badge-muted', label: 'Sale closed' };
  if (s === 'pending_activation') {
    if (Number(e.remaining ?? 0) <= 0 && Number(e.revoked_qty ?? 0) > 0) return { cls: 'badge-muted', label: 'Withdrawn' };
    return e.deadline_passed && Number(e.remaining ?? 0) > 0
      ? { cls: 'badge-danger', label: 'Deadline passed' }
      : { cls: 'badge-accent', label: 'To hand over' };
  }
  if (s === 'expired') return { cls: 'badge-muted', label: 'Expired' };
  return { cls: 'badge-muted', label: s.replace(/_/g, ' ') };
};

// 422: the Purchased list and the Vouchers to hand over list are read a page
// at a time from the server (therapy_list_page), searched and filtered there,
// with the figures worked out there: names, what was handed over and is left,
// days left, the sale. 502: the second list holds the vouchers still owed from
// a Credit Package, a Premium Bundle or a therapy package taken as vouchers;
// the old same-day spending reward is history and is never listed.
type ListTab = 'purchased' | 'vouchers';
const LIST_PAGE = 50;
const LIST_STATUSES: Record<ListTab, [string, string][]> = {
  purchased: [['all', 'All'], ['open', 'Not ended'], ['pending_activation', 'Not claimed'], ['scheduled', 'Scheduled'],
              ['active', 'Active'], ['expired', 'Expired'], ['closed', 'Cancelled or refunded']],
  // A to-do list: what is still owed comes first. A reward fully handed over
  // drops off it on the next read; Handed over and All but cancelled show it.
  vouchers: [['pending_activation', 'To hand over'], ['active', 'Handed over'], ['open', 'All but cancelled'],
             ['cancelled', 'Cancelled'], ['all', 'All']],
};
type ListQuery = { search: string; applied: string; status: string; page: number };
type ListState = { rows: any[]; total: number; loading: boolean; error: string | null };
const emptyList: ListState = { rows: [], total: 0, loading: false, error: null };

// What a credit package's credit buys, in words (credit_spendable_categories; 544: "special
// products", "consignment products").
const categoryLabel = (c: string) => creditCategoryWords(c);

const TherapyPage: React.FC = () => {
  const { profile } = useAuth();
  const canManage = isOwnerOrManager(profile?.role);
  // Spending rules are the Owner's alone. Managers and Staff still open the
  // panel, read-only, because they are asked what a balance covers.
  const isOwner = profile?.role === 'owner';
  // 535 (M12, 24 Nov 2026): a package's or bundle's own commission rates are
  // the Owner's. A Manager edits the rest, and their save sends them back as read.
  const canSetRates = canSetOwnCommissionRates(profile?.role);
  const [rulesFor, setRulesFor] = useState<{ id: string; name: string } | null>(null);
  // A voucher reward can be taken a few at a time, so it stays reachable for as
  // long as anything is left on it — not only on the day it is first claimed.
  const [claimVouchersFor, setClaimVouchersFor] = useState<string | null>(null);
  const [benefitFor, setBenefitFor] = useState<string | null>(null);
  // Claim: choose and start, or choose and collect, in one window.
  const [claimFor, setClaimFor] = useState<PurchasedTherapyEntitlement | null>(null);
  const [tab, setTab] = useState<'purchased' | 'vouchers' | 'packages' | 'holidays' | 'credit' | 'bundles'>('purchased');
  const [err, setErr] = useState<string | null>(null);

  const [lists, setLists] = useState<Record<ListTab, ListState>>({ purchased: emptyList, vouchers: emptyList });
  const [queries, setQueries] = useState<Record<ListTab, ListQuery>>({
    purchased: { search: '', applied: '', status: 'all', page: 0 },
    vouchers: { search: '', applied: '', status: 'pending_activation', page: 0 },
  });
  const queriesRef = useRef(queries);
  queriesRef.current = queries;
  // A late answer for an older search is dropped, per list.
  const listToken = useRef<Record<ListTab, number>>({ purchased: 0, vouchers: 0 });
  const [packages, setPackages] = useState<UnlimitedTherapyPackage[]>([]);
  const [stores, setStores] = useState<Store[]>([]);
  const [busy, setBusy] = useState<string | null>(null);

  // package modal
  const [pkgModal, setPkgModal] = useState<UnlimitedTherapyPackage | null | 'new'>(null);
  const [pkgName, setPkgName] = useState(''); const [pkgSku, setPkgSku] = useState(''); const [pkgMonths, setPkgMonths] = useState(12);
  // A package grants either unlimited months or a quantity of vouchers.
  const [pkgKind, setPkgKind] = useState<'unlimited' | 'voucher' | 'choice'>('unlimited');
  // A choice package draws from a LIST of vouchers, because the customer picks.
  const [pkgVoucherIds, setPkgVoucherIds] = useState<string[]>([]);
  const [pkgServiceIds, setPkgServiceIds] = useState<string[]>([]);
  // The lists are saved back whole, so Save waits for them: saving before they
  // load would unlink every service. The token drops a late answer that
  // belongs to a package opened earlier.
  const [pkgListsLoading, setPkgListsLoading] = useState(false);
  // Vouchers a package still lists but that are no longer active: shown so
  // they can be unticked, or the package could never be saved again.
  const [pkgInactiveVouchers, setPkgInactiveVouchers] = useState<{ id: string; name: string }[]>([]);
  const pkgLoadToken = React.useRef(0);
  const [therapyServices, setTherapyServices] = useState<any[]>([]);
  // What each package lists, for the Packages table: services it covers, and
  // for a choice package the vouchers the customer may take instead.
  const [pkgLinks, setPkgLinks] = useState<{ services: Record<string, string[]>; vouchers: Record<string, string[]> }>({ services: {}, vouchers: {} });
  const [pkgVoucherQty, setPkgVoucherQty] = useState(10);
  const [pkgVoucherId, setPkgVoucherId] = useState('');
  const [pkgDesc, setPkgDesc] = useState(''); const [pkgActive, setPkgActive] = useState(true);
  const [priceFor, setPriceFor] = useState<{ id: string; name: string } | null>(null);
  const [reschedEnt, setReschedEnt] = useState<PurchasedTherapyEntitlement | null>(null);
  const [reschedDate, setReschedDate] = useState<string | null>(null);   // step 1 result -> step 2 asks reason
  // THERAPY-9: "Cancel package (no money back)" closes a package; money goes
  // back only through the invoice's Refund / Cancel.
  const [cancelEnt, setCancelEnt] = useState<any | null>(null);
  const [cancelReason, setCancelReason] = useState('');

  const [creditPkgs, setCreditPkgs] = useState<any[]>([]);
  const [bundles, setBundles] = useState<any[]>([]);
  const emptyBundle = { id: null as string | null, name: '', sku: '', grants_reward: false, customer_payment_amount: '',
    paid_credit_amount: '', bonus_credit_amount: '', free_voucher_qty: '',
    reward_qualifying_amount: '', is_active: true, effective_from: '', effective_to: '',
    commission_classification: 'third_party', tier1_rate: '', tier2_rate: '', staff_commission_rate: '',
    store_ids: [] as string[], voucher_ids: [] as string[] };
  const [bundleForm, setBundleForm] = useState<typeof emptyBundle | null>(null);
  const [bundleBusy, setBundleBusy] = useState(false);
  const [bundleErr, setBundleErr] = useState<string | null>(null);
  const saveBundle = async () => {
    if (!bundleForm) return;
    // 535 (M12): an own rate outside 0 to 100 is refused here, in the server's words.
    const rateErr = ownRatesError(bundleForm);
    if (rateErr) { setBundleErr(rateErr); return; }
    setBundleBusy(true); setBundleErr(null);
    const { data, error } = await supabase.rpc('upsert_premium_bundle', {
      p_id: bundleForm.id, p_name: bundleForm.name,
      p_customer_payment_amount: Number(bundleForm.customer_payment_amount || 0),
      p_paid_credit_amount: Number(bundleForm.paid_credit_amount || 0),
      p_bonus_credit_amount: Number(bundleForm.bonus_credit_amount || 0),
      p_free_voucher_qty: bundleForm.free_voucher_qty === '' ? null : Number(bundleForm.free_voucher_qty),
      p_reward_qualifying_amount: bundleForm.reward_qualifying_amount === '' ? null : Number(bundleForm.reward_qualifying_amount),
      p_is_active: bundleForm.is_active,
      p_effective_from: bundleForm.effective_from || null,
      p_effective_to: bundleForm.effective_to || null,
      p_commission_classification: bundleForm.commission_classification,
      p_staff_commission_enabled: true,
      // 535 (M12): Tier 1 and 2 as in the form (as read, for a Manager); the staff rate is not
      // shown and goes back exactly as read, so no save changes it.
      p_staff_commission_rate: ownRateValue(bundleForm.staff_commission_rate),
      p_tier1_rate: ownRateValue(bundleForm.tier1_rate),
      p_tier2_rate: ownRateValue(bundleForm.tier2_rate),
      p_notes: null,
      p_store_ids: bundleForm.store_ids.length ? bundleForm.store_ids : null,
      p_voucher_ids: bundleForm.voucher_ids.length ? bundleForm.voucher_ids : null,
    });
    if (error) { setBundleBusy(false); setBundleErr(error.message); return; }
    if (data) {
      // It exists from here on: if its SKU is refused, Save changes this one instead of making another.
      setBundleForm(f => (f && f.id === bundleForm.id && f.name === bundleForm.name ? { ...f, id: data as string } : f));
      const { error: sErr } = await supabase.rpc('set_catalogue_sku',
        { p_kind: 'premium_bundle', p_id: data, p_sku: bundleForm.sku || null });
      if (sErr) { setBundleBusy(false); setBundleErr(sErr.message); return; }
      const { error: rErr } = await supabase.rpc('set_catalogue_reward',
        { p_kind: 'premium_bundle', p_id: data, p_grants: bundleForm.grants_reward });
      if (rErr) { setBundleBusy(false); setBundleErr(rErr.message); return; }
    }
    setBundleBusy(false); setBundleForm(null); load();
  };
  const [allVouchers, setAllVouchers] = useState<any[]>([]);
  const emptyPkg = { id: null as string | null, name: '', sku: '', customer_price: '', paid_credit_amount: '',
    is_active: true, effective_from: '', effective_to: '', commission_classification: 'third_party',
    staff_commission_enabled: true, tier1_rate: '', tier2_rate: '', staff_commission_rate: '',
    // reward_qualifying_amount and voucher_ids are no longer shown: a Credit
    // Package sold from 10 Nov 2026 gives credit only. They are sent back as
    // they were read, so a save changes nothing about them (sales already made
    // keep their own snapshot, and the vouchers they still owe).
    reward_qualifying_amount: '',
    store_ids: [] as string[], voucher_ids: [] as string[],
    // The allow_* flags are no longer shown (the Owner, 9 Oct 2026, Q15 A):
    // the till follows the package's spending rules (Rules), never these. They
    // are sent back as they were read, so a save changes nothing about them.
    allow_product: false, allow_voucher: true, allow_promotion: false, allow_therapy: false,
    allow_rental: false, allow_event: false, allow_special_product: false,
    bonus_enabled: false, bonus_mode: 'fixed' as 'fixed' | 'percentage', bonus_value: '' };
  const [pkgForm, setPkgForm] = useState<typeof emptyPkg | null>(null);
  // What the package's credit really buys at the till, read-only on the form.
  const [pkgRules, setPkgRules] = useState<{ paid: string[]; bonus: string[]; source?: string } | null>(null);
  const [pkgRulesErr, setPkgRulesErr] = useState<string | null>(null);
  const [pkgBusy, setPkgBusy] = useState(false);
  const [pkgErr, setPkgErr] = useState<string | null>(null);
  const saveCreditPkg = async () => {
    if (!pkgForm) return;
    // A blank "Effective from" works as on a Premium Bundle (upsert_premium_bundle):
    // a new package starts today (Singapore date), and an edited one keeps the date
    // it has. upsert_credit_package saves the blank as it is, which the column refuses.
    const effectiveFrom = pkgForm.effective_from
      || (pkgForm.id ? (creditPkgs.find(p => p.id === pkgForm.id)?.effective_from ?? '') : sgToday());
    if (!effectiveFrom) { setPkgErr('Enter the "Effective from" date.'); return; }
    // 535 (M12): an own rate outside 0 to 100 is refused here, in the server's words.
    const rateErr = ownRatesError(pkgForm);
    if (rateErr) { setPkgErr(rateErr); return; }
    setPkgBusy(true); setPkgErr(null);
    const { data, error } = await supabase.rpc('upsert_credit_package', {
      p_id: pkgForm.id, p_name: pkgForm.name,
      p_customer_price: Number(pkgForm.customer_price || 0),
      p_paid_credit_amount: Number(pkgForm.paid_credit_amount || 0),
      p_is_active: pkgForm.is_active,
      p_effective_from: effectiveFrom,
      p_effective_to: pkgForm.effective_to || null,
      p_commission_classification: pkgForm.commission_classification,
      p_staff_commission_enabled: pkgForm.staff_commission_enabled,
      // 535 (M12): Tier 1 and 2 as in the form (as read, for a Manager); the staff rate is not
      // shown and goes back exactly as read, so no save changes it.
      p_staff_commission_rate: ownRateValue(pkgForm.staff_commission_rate),
      p_tier1_rate: ownRateValue(pkgForm.tier1_rate),
      p_tier2_rate: ownRateValue(pkgForm.tier2_rate),
      p_reward_qualifying_amount: pkgForm.reward_qualifying_amount === '' ? null : Number(pkgForm.reward_qualifying_amount),
      p_notes: null,
      p_store_ids: pkgForm.store_ids.length ? pkgForm.store_ids : null,
      p_voucher_ids: pkgForm.voucher_ids.length ? pkgForm.voucher_ids : null,
      p_allow_product: pkgForm.allow_product,
      p_allow_voucher: pkgForm.allow_voucher,
      p_allow_promotion: pkgForm.allow_promotion,
      p_allow_therapy: pkgForm.allow_therapy,
      p_allow_rental: pkgForm.allow_rental,
      p_allow_event: pkgForm.allow_event,
      p_allow_special_product: pkgForm.allow_special_product,
      p_bonus_enabled: pkgForm.bonus_enabled,
      p_bonus_mode: pkgForm.bonus_mode,
      p_bonus_value: pkgForm.bonus_value === '' ? 0 : Number(pkgForm.bonus_value),
    });
    if (error) { setPkgBusy(false); setPkgErr(error.message); return; }
    if (data) {
      // As on a bundle above: Save changes this one from here on, with the date it has.
      setPkgForm(f => (f && f.id === pkgForm.id && f.name === pkgForm.name ? { ...f, id: data as string, effective_from: effectiveFrom } : f));
      const { error: sErr } = await supabase.rpc('set_catalogue_sku',
        { p_kind: 'credit_package', p_id: data, p_sku: pkgForm.sku || null });
      if (sErr) { setPkgBusy(false); setPkgErr(sErr.message); return; }
      // A Credit Package gives credit only (10 Nov 2026). The column's default
      // would switch the reward on for a new package, so every save switches it
      // off; sales already made keep the reward vouchers they came with.
      const { error: rErr } = await supabase.rpc('set_catalogue_reward',
        { p_kind: 'credit_package', p_id: data, p_grants: false });
      if (rErr) { setPkgBusy(false); setPkgErr(rErr.message); return; }
    }
    setPkgBusy(false); setPkgForm(null); load();
  };
  const bundleChanged = useChangedSinceOpened(!!bundleForm, bundleForm);
  const creditPkgChanged = useChangedSinceOpened(!!pkgForm, pkgForm);
  // A package's voucher and service lists are read after it opens.
  const therapyPkgChanged = useChangedSinceOpened(!!pkgModal && !pkgListsLoading,
    [pkgName, pkgSku, pkgMonths, pkgDesc, pkgActive, pkgKind, pkgVoucherQty, pkgVoucherId, pkgVoucherIds, pkgServiceIds]);

  // The catalogues the tabs and windows need, read at once (THERAPY-19).
  const loadCatalogues = useCallback(async () => {
    const [pk, st, cp, pb, vc, ts, pls, plv] = await Promise.all([
      supabase.from('unlimited_therapy_packages').select('*').is('deleted_at', null).order('duration_months'),
      supabase.from('stores').select('*').is('deleted_at', null).eq('is_active', true).order('name'),
      supabase.from('credit_packages').select('*').is('deleted_at', null).order('customer_price'),
      supabase.from('premium_bundles').select('*').is('deleted_at', null).order('customer_payment_amount', { ascending: false }),
      supabase.from('vouchers').select('id,name,code,voucher_kind,reward_eligible').is('deleted_at', null).eq('is_active', true).order('name'),
      // service_code, not code — asking for the wrong column made PostgREST
      // return 400 and left the eligible-services picker permanently empty.
      // Archived services are loaded too: a unit sold while one was offered still
      // covers it, and its name has to resolve. The picker leaves them out.
      supabase.from('therapy_services')
        .select('id,name,service_code,is_active,deleted_at,frequency_kind,frequency_max_per_period,frequency_interval_hours')
        .order('name'),
      supabase.from('therapy_package_services').select('package_id,service_id'),
      supabase.from('therapy_package_vouchers').select('package_id,voucher_id'),
    ]);
    const failed = [pk, st, cp, pb, vc, ts].find(r => r.error);
    if (failed?.error) setErr(failed.error.message);
    setPackages((pk.data as UnlimitedTherapyPackage[]) ?? []);
    setStores((st.data as Store[]) ?? []);
    setCreditPkgs((cp.data as any[]) ?? []);
    setBundles((pb.data as any[]) ?? []);
    setAllVouchers((vc.data as any[]) ?? []);
    setTherapyServices((ts.data as any[]) ?? []);
    const group = (rows: any[] | null, key: string) => {
      const out: Record<string, string[]> = {};
      for (const r of rows ?? []) (out[r.package_id] ??= []).push(r[key]);
      return out;
    };
    setPkgLinks({ services: group(pls.data as any[], 'service_id'), vouchers: group(plv.data as any[], 'voucher_id') });
  }, []);

  // One page of the Purchased or Vouchers to hand over list, from the server
  // (THERAPY-19). Each row carries its customer's name and phone, so no
  // customer list is read. The list's name is sent as p_tab ('vouchers', 502).
  const loadList = useCallback(async (which: ListTab) => {
    const q = queriesRef.current[which];
    const token = ++listToken.current[which];
    setLists(cur => ({ ...cur, [which]: { ...cur[which], loading: true, error: null } }));
    const { data, error } = await supabase.rpc('therapy_list_page', {
      p_tab: which, p_search: q.applied.trim() || null, p_status: q.status,
      p_limit: LIST_PAGE, p_offset: q.page * LIST_PAGE,
    });
    if (token !== listToken.current[which]) return;
    if (error) {
      setLists(cur => ({ ...cur, [which]: { ...cur[which], loading: false, error: error.message } }));
      return;
    }
    const res = (data as any) ?? {};
    const rows = Array.isArray(res.rows) ? res.rows : [];
    const total = Number(res.total ?? 0);
    setLists(cur => ({ ...cur, [which]: { rows, total, loading: false, error: null } }));
    // A page past the end (a claim or Cancel package took the last row of the
    // last page): step back to the last page there is. The change of page
    // reads the list again.
    if (rows.length === 0 && total > 0 && q.page > 0) {
      const last = Math.max(0, Math.ceil(total / LIST_PAGE) - 1);
      if (last !== q.page) setQueries(cur => ({ ...cur, [which]: { ...cur[which], page: last } }));
    }
  }, []);

  // Refresh: the catalogues and both lists, names included.
  const load = useCallback(async () => {
    setErr(null);
    await Promise.all([loadCatalogues(), loadList('purchased'), loadList('vouchers')]);
  }, [loadCatalogues, loadList]);
  useEffect(() => { void loadCatalogues(); }, [loadCatalogues]);
  // Read again when what is asked for changes: the applied search, the status
  // filter or the page. Typing in the search box does not read; Search does.
  const { applied: pApplied, status: pStatus, page: pPage } = queries.purchased;
  const { applied: vApplied, status: vStatus, page: vPage } = queries.vouchers;
  useEffect(() => { void loadList('purchased'); }, [loadList, pApplied, pStatus, pPage]);
  useEffect(() => { void loadList('vouchers'); }, [loadList, vApplied, vStatus, vPage]);

  // The credit package form shows the package's real spending rules (Q15 A).
  const pkgFormKey = pkgForm ? (pkgForm.id ?? 'new') : null;
  useEffect(() => {
    if (!pkgFormKey) return;
    let live = true;
    setPkgRules(null); setPkgRulesErr(null);
    void supabase.rpc('credit_package_effective_rules', { p_package_id: pkgFormKey === 'new' ? null : pkgFormKey })
      .then(({ data, error }) => {
        if (!live) return;
        if (error) { setPkgRulesErr(error.message); return; }
        const r = (data as any) ?? {};
        setPkgRules({ paid: Array.isArray(r.paid) ? r.paid : [], bonus: Array.isArray(r.bonus) ? r.bonus : [], source: r.source });
      });
    return () => { live = false; };
  }, [pkgFormKey]);

  const setQuery = (which: ListTab, patch: Partial<ListQuery>) =>
    setQueries(cur => ({ ...cur, [which]: { ...cur[which], ...patch } }));

  const doReschedule = (e: PurchasedTherapyEntitlement) => { setReschedEnt(e); setReschedDate(null); };
  const submitReschedule = async (e: PurchasedTherapyEntitlement, newDate: string, reason: string) => {
    setBusy(e.id);
    const { error } = await supabase.rpc('reschedule_purchased_therapy', { p_entitlement_id: e.id, p_new_date: newDate, p_reason: reason });
    setBusy(null);
    setReschedEnt(null); setReschedDate(null);
    if (error) { setErr(error.message); return; }
    void loadList('purchased');
  };
  const doCancel = (e: any) => { setCancelEnt(e); setCancelReason(''); };
  const submitCancel = async () => {
    if (!cancelEnt || !cancelReason.trim()) return;
    const e = cancelEnt;
    setBusy(e.id);
    // refund_purchased_therapy closes the package as refunded. It moves no
    // money, so it leaves commission alone (422: commission follows the money).
    const { error } = await supabase.rpc('refund_purchased_therapy', { p_entitlement_id: e.id, p_reason: cancelReason.trim() });
    setBusy(null);
    setCancelEnt(null);
    if (error) { setErr(error.message); return; }
    // The Vouchers to hand over list too: closing a package also cancels the
    // voucher allowance it gave, which shows there.
    void loadList('purchased'); void loadList('vouchers');
  };
  const openPkg = (p: UnlimitedTherapyPackage | 'new') => {
    setErr(null);
    setPkgSku(p === 'new' ? '' : ((p as any).sku ?? ''));
    setPkgKind(p === 'new' ? 'unlimited' : (((p as any).entitlement_kind ?? 'unlimited') as any));
    setPkgVoucherQty(p === 'new' ? 10 : Number((p as any).voucher_qty ?? 10));
    setPkgVoucherId(p === 'new' ? '' : ((p as any).voucher_id ?? ''));
    // Read fresh rather than from the table's copy: the lists are what is
    // saved back, so they must be exactly what the package holds now.
    setPkgVoucherIds([]); setPkgServiceIds([]); setPkgInactiveVouchers([]);
    const token = ++pkgLoadToken.current;
    setPkgListsLoading(false);
    if (p !== 'new' && (p as any).entitlement_kind !== 'voucher') {
      setPkgListsLoading(true);
      void (async () => {
        const [pv, ps] = await Promise.all([
          supabase.from('therapy_package_vouchers').select('voucher_id').eq('package_id', p.id),
          supabase.from('therapy_package_services').select('service_id').eq('package_id', p.id),
        ]);
        if (token !== pkgLoadToken.current) return;
        if (pv.error || ps.error) {
          setErr(`This package's vouchers and services could not be loaded (${(pv.error ?? ps.error)?.message}). Close and open it again before saving.`);
          return;   // stays "loading": Save remains off rather than saving empty lists
        }
        const linked = ((pv.data as any[]) ?? []).map(x => x.voucher_id as string);
        const missing = linked.filter(id => !allVouchers.some((v: any) => v.id === id));
        if (missing.length) {
          const { data: iv } = await supabase.from('vouchers').select('id,name').in('id', missing);
          if (token !== pkgLoadToken.current) return;
          setPkgInactiveVouchers(((iv as any[]) ?? []).map(v => ({ id: v.id, name: v.name })));
        }
        setPkgVoucherIds(linked);
        setPkgServiceIds(((ps.data as any[]) ?? []).map(x => x.service_id));
        setPkgListsLoading(false);
      })();
    }
    setPkgModal(p);
    if (p === 'new') { setPkgName(''); setPkgMonths(12); setPkgDesc(''); setPkgActive(true); }
    else { setPkgName(p.name); setPkgMonths(p.duration_months); setPkgDesc(p.description ?? ''); setPkgActive(p.is_active); }
  };
  const savePkg = async () => {
    setBusy('pkg'); setErr(null);
    // One call for every kind: the SKU, the voucher list and the services are
    // saved with the package or not at all. (A SKU typed on a new unlimited or
    // voucher package used to be dropped, because it was saved separately and
    // only when editing.)
    const { error } = await supabase.rpc('save_therapy_package', {
      p_id: pkgModal === 'new' ? null : (pkgModal as UnlimitedTherapyPackage).id,
      p_name: pkgName, p_sku: pkgSku || null, p_description: pkgDesc || null,
      p_is_active: pkgActive, p_kind: pkgKind,
      p_duration_months: pkgKind === 'voucher' ? null : pkgMonths,
      p_voucher_qty: pkgKind === 'unlimited' ? null : pkgVoucherQty,
      p_voucher_id: pkgKind === 'voucher' ? (pkgVoucherId || null) : null,
      p_voucher_ids: pkgKind === 'choice' ? pkgVoucherIds : null,
      p_service_ids: pkgKind !== 'voucher' && pkgServiceIds.length ? pkgServiceIds : null,
    });
    setBusy(null);
    if (error) { setErr(error.message); return; }
    setPkgModal(null); await load();
  };

  // Which therapy services a package's unlimited period covers. Archived
  // services are left out unless the package already lists one.
  const servicesPicker = (
    <div className="form-group" style={{ marginBottom: 0 }}>
      <label>Therapy services covered</label>
      <div className="therapy-choice-picker">
        {therapyServices.filter((sv: any) => !sv.deleted_at || pkgServiceIds.includes(sv.id)).map((sv: any) => {
          const lim = shortLimit(serviceLimit(sv));
          return (
            <label key={sv.id} className={pkgServiceIds.includes(sv.id) ? 'chosen' : ''}>
              <input type="checkbox" checked={pkgServiceIds.includes(sv.id)}
                onChange={() => setPkgServiceIds(ids =>
                  ids.includes(sv.id) ? ids.filter(x => x !== sv.id) : [...ids, sv.id])} />
              {sv.name}
              {lim && <span className="therapy-remaining-hint"> · {lim}</span>}
              {sv.deleted_at && <span className="therapy-remaining-hint"> · archived</span>}
              {!sv.deleted_at && !sv.is_active && <span className="therapy-remaining-hint"> · inactive</span>}
            </label>
          );
        })}
        {therapyServices.length === 0 && <span className="therapy-remaining-hint">No therapy services yet — add them on Therapy Services.</span>}
      </div>
      <div className="therapy-choice-hint">
        The customer may take any of these as often as they like while the package runs; each
        service's own limit still applies. Shown to staff on the purchase and the customer's
        page — no visit is recorded, so nothing is blocked. Each sale keeps the list it was sold with.
      </div>
    </div>
  );

  // The search box, status filter and pages of one list (THERAPY-19).
  const listControls = (which: ListTab, placeholder: string) => {
    const q = queries[which];
    const l = lists[which];
    const pages = Math.max(1, Math.ceil(l.total / LIST_PAGE));
    return (
      <div className="therapy-filters">
        <div className="therapy-search">
          <Search size={15} className="therapy-search-icon" aria-hidden="true" />
          <input type="search" aria-label={`Search ${which === 'purchased' ? 'purchased packages' : 'vouchers to hand over'}`}
            value={q.search} placeholder={placeholder}
            onChange={e => setQuery(which, { search: e.target.value })}
            onKeyDown={e => { if (e.key === 'Enter') setQuery(which, { applied: q.search, page: 0 }); }} />
        </div>
        <button className="btn btn-secondary btn-sm" onClick={() => setQuery(which, { applied: q.search, page: 0 })}>
          <Search size={13} aria-hidden="true" /> Search
        </button>
        <select aria-label="Show" value={q.status} style={{ width: 'auto' }}
          onChange={e => setQuery(which, { status: e.target.value, page: 0 })}>
          {LIST_STATUSES[which].map(([v, label]) => <option key={v} value={v}>{label}</option>)}
        </select>
        <span className="therapy-remaining-hint" aria-live="polite">
          {l.loading ? 'Loading…' : `${l.total} found`}
        </span>
        {pages > 1 && (
          <span className="therapy-filter-group">
            <button className="btn btn-secondary btn-sm" disabled={q.page === 0}
              onClick={() => setQuery(which, { page: Math.max(0, q.page - 1) })}>Previous</button>
            <span className="therapy-remaining-hint">Page {q.page + 1} of {pages}</span>
            <button className="btn btn-secondary btn-sm" disabled={q.page + 1 >= pages}
              onClick={() => setQuery(which, { page: q.page + 1 })}>Next</button>
          </span>
        )}
      </div>
    );
  };
  // A row of either list carries its own name and phone (therapy_list_page).
  const purchasedRows = lists.purchased.rows.map(r => ({ ...r, unit: r }));
  const voucherRows = lists.vouchers.rows;

  return (
    <div>
      <div className="page-header">
        <div><h2>Therapy</h2><p>Therapy packages are sold on an invoice. Start unlimited therapy here with Claim, and hand over the vouchers a customer is still owed under Vouchers to hand over.</p></div>
        <button className="btn btn-secondary" onClick={() => void load()}><RefreshCw size={16} /> Refresh</button>
      </div>
      {err && <div className="alert alert-danger"><span>⚠</span><div>{err}</div></div>}

      {/* THERAPY-11: the tabs wrap onto a second line on a phone. The first two
          are for everyone who can open Therapy; the rest are for Owners and
          Managers. */}
      <div className="therapy-tabs therapy-tabs-wrap" role="tablist">
        {([['purchased', 'Purchased'], ['vouchers', 'Vouchers to hand over'], ...(canManage ? [['holidays', 'Holidays'], ['credit', 'Credit Packages'], ['bundles', 'Premium Bundles'], ['packages', 'Packages']] : [])] as [typeof tab, string][]).map(([v, l]) => (
          <button key={v} role="tab" aria-selected={tab === v} className={`therapy-tab${tab === v ? ' active' : ''}`}
            onClick={() => setTab(v)}>
            {l}
          </button>
        ))}
      </div>

      {tab === 'purchased' && (
        <>
          {/* What customers actually hold, from the issued records. The
              Purchased packages list below is still here — it answers a
              different question, "what was sold", and both are needed. */}
          <div className="card" style={{ padding: 16, marginBottom: 16 }}>
            <h3 style={{ fontSize: 14.5, marginBottom: 4 }}>Customer therapy holdings</h3>
            <p style={{ fontSize: 11.5, color: 'var(--text-muted)', marginBottom: 10 }}>
              Vouchers and unlimited therapy per customer, from purchases, promotions, premium
              bundles and credit packages. Expand a customer to see where each came from.
            </p>
            <CustomerTherapySummary />
          </div>

          <h3 style={{ fontSize: 14.5, margin: '18px 0 8px' }}>Purchased packages</h3>
          <p style={{ fontSize: 11.5, color: 'var(--text-muted)', marginBottom: 8 }}>
            Unlimited therapy packages sold on an invoice — what was sold, rather than what is left.
          </p>
          {listControls('purchased', 'Customer, phone, no., package or invoice')}
          <div className="card">
            {lists.purchased.error ? <div className="alert alert-danger" role="alert" style={{ margin: 12 }}><span>⚠</span><div>The list could not be loaded: {lists.purchased.error}</div></div>
            : lists.purchased.loading && purchasedRows.length === 0 ? <div style={{ textAlign: 'center', padding: 40 }}><RefreshCw size={20} className="spin" style={{ opacity: 0.4 }} /></div>
            : purchasedRows.length === 0 ? <div className="empty-state" style={{ padding: 40 }}><Sparkles size={30} style={{ opacity: 0.3 }} /><p style={{ marginTop: 10 }}>{queries.purchased.applied || queries.purchased.status !== 'all' ? 'Nothing matches.' : 'No purchased therapy yet. Sell an Unlimited Therapy package on an invoice.'}</p></div>
            : (
              <div className="table-wrap">
                <table>
                  <thead><tr><th>No.</th><th>Customer</th><th>Package / unit</th><th>Invoice</th><th>Benefit</th><th>Deadline</th><th>Activation</th><th>Expiry</th><th>Status</th><th></th></tr></thead>
                  <tbody>
                    {purchasedRows.map(e => {
                      // 410: the status by its dates, as the server's checks read it:
                      // a start date already reached has started, even before the
                      // nightly refresh has stored it.
                      const now = purchasedStatusOn(e, sgToday());
                      const stt = PSTATUS[now] ?? { cls: 'badge-muted', label: now };
                      const u = (e as any).unit as any | null;
                      // THERAPY-20: a package whose sale was refunded, cancelled or
                      // deleted is not claimed, chosen or moved; it is closed.
                      const closedReason: string | null = u?.invoice_closed_reason ?? null;
                      // Therapy actions only belong on a unit that took therapy.
                      const isTherapy = !u || u.benefit_choice === 'unlimited';
                      const notStarted = now === 'pending_activation' || now === 'scheduled';
                      const canAct = isTherapy && notStarted;
                      // Once a start date is set, moving it is a new Claim, which works
                      // the expiry out again; Reschedule would change only the date shown.
                      const canReschedule = canAct && !e.activation_date && !closedReason;
                      // Claim covers what Choose benefit, Activate and Claim
                      // vouchers used to do separately. A scheduled unit can be
                      // claimed again to start it now or move its start, as
                      // Activate could.
                      const open = !['cancelled', 'refunded', 'expired', 'active'].includes(now);
                      const canClaim = open && !closedReason && (!u
                        ? true
                        : now === 'scheduled' ? (u.benefit_choice === 'unlimited' || u.choice_pending)
                        : u.choice_pending ? !u.choice_deadline_passed
                        : u.benefit_choice === 'unlimited' ? true
                        : u.benefit_choice === 'voucher' ? (u.voucher_remaining ?? 0) > 0 && !u.choice_deadline_passed
                        : false);
                      // THERAPY-9: closing a package moves no money. Owners and
                      // Managers; and any package not started on a closed sale.
                      const canCancel = canManage && (canAct || (!!closedReason && notStarted));
                      const covers = coveredFrom((e as any).eligible_service_ids, therapyServices);
                      return (
                        <tr key={e.id}>
                          <td style={{ fontWeight: 600 }}>{e.entitlement_no}</td>
                          <td><div>{customerLabel(e)}</div><div style={{ fontSize: 11, color: 'var(--text-muted)' }}>{e.customer_phone ?? ''}</div></td>
                          <td>{e.package_name}
                            <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                              {u && u.unit_count > 1 ? `Unit ${u.unit_index} of ${u.unit_count} · ` : ''}
                              {money(e.price_snapshot)}
                            </div>
                            {u?.benefit_choice !== 'voucher' && <CoverageLine services={covers} />}</td>
                          <td style={{ fontSize: 12 }}>{u?.invoice_no ?? '—'}
                            <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>{d(e.purchase_date)}</div></td>
                          <td style={{ fontSize: 12 }}>
                            {/* Pending is a state, not a fault — neutral styling. */}
                            {!u ? '—'
                              : u.choice_pending
                                ? <span className="badge badge-muted benefit-badge">Choice pending</span>
                                : u.benefit_choice === 'voucher'
                                  ? <><span className="badge badge-accent benefit-badge">Vouchers</span>
                                      <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                                        {u.voucher_remaining ?? 0} of {u.voucher_entitled ?? 0} left
                                      </div></>
                                  : <><span className="badge badge-primary benefit-badge">Unlimited therapy</span>
                                      <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                                        {e.duration_months} mo
                                        {/* THERAPY-15: today counts; a unit not started yet counts from its start. */}
                                        {u.days_remaining != null
                                          ? (now === 'scheduled' ? ` · ${u.days_remaining} days from start` : ` · ${u.days_remaining} days left`)
                                          : ''}
                                      </div></>}
                          </td>
                          <td style={{ fontSize: 12 }}>{d(e.activation_deadline)}</td>
                          <td style={{ fontSize: 12 }}>{d(e.activation_date ?? e.scheduled_date)}</td>
                          <td style={{ fontSize: 12 }}>{d(e.expiry_date)}</td>
                          <td><span className={`badge ${stt.cls}`}>{stt.label}</span>
                            {closedReason && notStarted && (
                              <div className="therapy-cell-sub" style={{ color: 'var(--danger)' }} data-closed-sale="">
                                {closedReason}. {canManage ? 'Close this package with Cancel package.' : 'Ask an Owner or Manager to close this package.'}
                              </div>)}</td>
                          <td>
                            <div style={{ display: 'flex', gap: 4, flexWrap: 'wrap' }}>
                              {canClaim && (
                                <button className="btn btn-primary btn-sm" disabled={busy === e.id} onClick={() => setClaimFor(e)}>
                                  <Play size={12} /> Claim
                                </button>)}
                              {/* Viewing a made choice, and switching it (Owner or Manager), stay where they were. */}
                              {u && u.offers_choice && !u.choice_pending && !closedReason && (
                                <button className="btn btn-secondary btn-sm" onClick={() => setBenefitFor(e.id)}>Benefit</button>)}
                              {canReschedule && <button className="btn btn-secondary btn-sm" disabled={busy === e.id} onClick={() => doReschedule(e)} title="Reschedule"><CalendarClock size={12} /></button>}
                              {canCancel && <button className="btn btn-danger btn-sm" disabled={busy === e.id} onClick={() => doCancel(e)}
                                title="Closes the package. No money is paid back here."><Ban size={12} /> Cancel package (no money back)</button>}
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}

      {tab === 'vouchers' && (
        <>
          {listControls('vouchers', 'Customer, phone, no., package or invoice')}
          <div className="card">
            <div style={{ padding: '10px 12px', borderBottom: '1px solid var(--border)', fontSize: 12.5, color: 'var(--text-muted)' }}>
              Vouchers a customer is still owed: a Premium Bundle's free vouchers not chosen at the till, a therapy
              package taken as vouchers, and the free vouchers some older Credit Package sales came with. Press
              Vouchers to hand some or all of them over. Whatever is left can be collected until the date shown.
            </div>
            {lists.vouchers.error ? <div className="alert alert-danger" role="alert" style={{ margin: 12 }}><span>⚠</span><div>The list could not be loaded: {lists.vouchers.error}</div></div>
            : lists.vouchers.loading && voucherRows.length === 0 ? <div style={{ textAlign: 'center', padding: 40 }}><RefreshCw size={20} className="spin" style={{ opacity: 0.4 }} /></div>
            : voucherRows.length === 0 ? <div className="empty-state" style={{ padding: 40 }}><Gift size={30} style={{ opacity: 0.3 }} /><p style={{ marginTop: 10 }}>{queries.vouchers.applied || queries.vouchers.status !== 'pending_activation' ? 'Nothing matches.' : 'No vouchers are waiting to be handed over.'}</p></div>
            : (
              <div className="table-wrap">
                <table>
                  <thead><tr><th>No.</th><th>Customer</th><th>From</th><th>Vouchers</th><th>Collect by</th><th>Status</th><th></th></tr></thead>
                  <tbody>
                    {voucherRows.map(e => {
                      const isVoucher = e.entitlement_kind === 'voucher';
                      const cancelled = (e.status_now ?? e.status) === 'cancelled';
                      const left = Number(e.remaining ?? 0);
                      const passed = !cancelled && left > 0 && !!e.deadline_passed;
                      const st = voucherStatus(e);
                      return (
                        <tr key={e.id}>
                          <td style={{ fontWeight: 600 }}>{e.entitlement_no}</td>
                          <td>{customerLabel(e)}</td>
                          <td>{e.package_name}
                            {e.source_invoice_no && <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>{e.source_invoice_no}</div>}</td>
                          {/* THERAPY-5: handed over and left come from the server, which counts
                              vouchers handed over before hand-over documents existed too. A
                              cancelled reward says so once, in Status. */}
                          <td style={{ fontSize: 12 }}>{!isVoucher || cancelled ? '—'
                            : <span>{left} of {e.voucher_qty ?? 0} left
                                {Number(e.claimed_qty ?? 0) > 0 && <span style={{ display: 'block', fontSize: 11, color: 'var(--text-muted)' }}>{e.claimed_qty} handed over</span>}
                                {Number(e.revoked_qty ?? 0) > 0 && <span style={{ display: 'block', fontSize: 11, color: 'var(--text-muted)' }}>{e.revoked_qty} withdrawn</span>}
                              </span>}
                            {e.blocked_reason && !cancelled && <div className="therapy-cell-sub" style={{ color: 'var(--danger)' }}>{e.blocked_reason}</div>}
                            {/* 422: no sale and no voucher list, so an Owner or Manager hands it over. */}
                            {e.owner_or_manager_only && !cancelled && !e.blocked_reason && left > 0 && !passed && (
                              <div className="therapy-cell-sub" data-owner-or-manager="">An Owner or Manager hands these over.</div>)}</td>
                          <td style={{ fontSize: 12 }}>{d(e.activation_deadline)}{passed && <span style={{ color: 'var(--danger)', fontSize: 11 }}> · passed</span>}</td>
                          <td><span className={`badge ${st.cls}`}>{st.label}</span></td>
                          {/* Only where vouchers can still be handed over: some are left, the
                              collect-by date has not passed, and the sale is not closed. The
                              server refuses every other row, so the window could only refuse:
                              a reward handed over in full or with the rest withdrawn, one past
                              its collect-by date, and one on a refunded, cancelled or deleted sale. */}
                          <td>{isVoucher && !cancelled && left > 0 && !passed && !e.blocked_reason && (
                            <button className="btn btn-secondary btn-sm" onClick={() => setClaimVouchersFor(e.id)}>
                              <Play size={12} /> Vouchers</button>)}</td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}

      {tab === 'packages' && canManage && (
        <>
          <div style={{ marginBottom: 12 }}><button className="btn btn-primary" onClick={() => openPkg('new')}><Plus size={16} /> New Package</button></div>
          <div className="card">
            {packages.length === 0 ? <div className="empty-state" style={{ padding: 40 }}><p>No packages yet.</p></div> : (
              // THERAPY-11: the table scrolls inside its own frame on a phone.
              <div className="table-wrap">
              <table>
                <thead><tr><th>Name</th><th>SKU</th><th>Grants</th><th>Duration</th><th>Description</th><th>Active</th><th></th></tr></thead>
                <tbody>
                  {packages.map(p => (
                    <tr key={p.id}>
                      <td style={{ fontWeight: 600 }}>{p.name}</td>
                      <td style={{ fontSize: 12, color: 'var(--text-muted)' }}>{(p as any).sku ?? '—'}</td>
                      <td style={{ fontSize: 12 }}>
                        {(p as any).entitlement_kind === 'voucher'
                          ? <span className="badge badge-accent">{(p as any).voucher_qty} voucher(s)</span>
                          : (p as any).entitlement_kind === 'choice'
                            // A choice package was shown as plain "Unlimited".
                            ? <span className="badge badge-primary">Unlimited or {(p as any).voucher_qty} voucher(s)</span>
                            : <span className="badge badge-primary">Unlimited</span>}
                        {(p as any).entitlement_kind !== 'voucher' && (
                          (pkgLinks.services[p.id] ?? []).length
                            ? <CoverageLine services={coveredFrom(pkgLinks.services[p.id], therapyServices)} style={{ marginTop: 3 }} />
                            : <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>No therapy services linked</div>)}
                        {(p as any).entitlement_kind === 'choice' && (pkgLinks.vouchers[p.id] ?? []).length > 0 && (
                          <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                            Vouchers from {(pkgLinks.vouchers[p.id] ?? []).map(id => allVouchers.find((v: any) => v.id === id)?.name ?? 'an inactive voucher').join(', ')}
                          </div>)}
                      </td>
                      <td>{(p as any).entitlement_kind === 'voucher' ? '—' : `${p.duration_months} months`}</td>
                      <td style={{ fontSize: 12, color: 'var(--text-muted)' }}>{p.description ?? '—'}</td>
                      <td>{p.is_active ? <span className="badge badge-success">Active</span> : <span className="badge badge-muted">Inactive</span>}</td>
                      <td>
                        <div style={{ display: 'flex', gap: 4 }}>
                          <button className="btn btn-secondary btn-sm" onClick={() => setPriceFor({ id: p.id, name: p.name })}>Store Prices</button>
                          <button className="btn btn-secondary btn-sm btn-icon" onClick={() => openPkg(p)}><Pencil size={13} /></button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              </div>
            )}
          </div>
        </>
      )}

      {tab === 'bundles' && canManage && (
        <>
          <div style={{ marginBottom: 12, display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
            <div style={{ fontSize: 12.5, color: 'var(--text-muted)', maxWidth: 640 }}>
              A Premium Bundle is its own catalogue, separate from Promotions. The customer pays once and receives Paid Credit, Bonus Credit and a quantity of free reward vouchers issued immediately at payment. Bundle rewards are vouchers only — there is no Therapy-month choice. Commission uses the third-party rate on external money only.
            </div>
            <button className="btn btn-primary" onClick={() => { setBundleForm({ ...emptyBundle }); setBundleErr(null); }}><Plus size={16} /> New Bundle</button>
          </div>
          <div className="card">
            {bundles.length === 0 ? <div className="empty-state" style={{ padding: 40 }}><p>No premium bundles yet.</p></div> : (
              <div className="table-wrap">
                <table>
                  <thead><tr><th>Name</th><th>SKU</th><th>Reward</th><th style={{ textAlign: 'right' }}>Pays</th><th style={{ textAlign: 'right' }}>Paid Credit</th><th style={{ textAlign: 'right' }}>Bonus</th><th style={{ textAlign: 'right' }}>Vouchers</th><th>Commission</th><th style={{ textAlign: 'right' }}>Tier 1 / 2</th><th>Active</th><th></th></tr></thead>
                  <tbody>
                    {bundles.map(b => (
                      <tr key={b.id}>
                        <td style={{ fontWeight: 600 }}>{b.name}</td>
                        <td style={{ fontSize: 12, color: 'var(--text-muted)' }}>{b.sku ?? '—'}</td>
                        <td>{b.grants_reward ? <span className="badge badge-accent">{b.free_voucher_qty} vouchers</span> : <span className="badge badge-muted">None</span>}</td>
                        <td style={{ textAlign: 'right' }}>{money(b.customer_payment_amount)}</td>
                        <td style={{ textAlign: 'right' }}>{money(b.paid_credit_amount)}</td>
                        <td style={{ textAlign: 'right' }}>{money(b.bonus_credit_amount)}</td>
                        <td style={{ textAlign: 'right', fontWeight: 600 }}>{b.free_voucher_qty}</td>
                        <td style={{ fontSize: 12 }}>Third-party</td>
                        <td style={{ textAlign: 'right', fontSize: 12 }}>{b.tier1_rate ?? 'default'} / {b.tier2_rate ?? 'default'}</td>
                        <td>{b.is_active ? <span className="badge badge-success">Active</span> : <span className="badge badge-muted">Inactive</span>}</td>
                        <td><button className="btn btn-secondary btn-sm btn-icon" onClick={async () => {
                          const { data: st4 } = await supabase.from('premium_bundle_stores').select('store_id').eq('bundle_id', b.id);
                          const { data: vs2 } = await supabase.from('premium_bundle_vouchers').select('voucher_id').eq('bundle_id', b.id);
                          setBundleErr(null);
                          setBundleForm({ id: b.id, name: b.name ?? '', sku: b.sku ?? '', grants_reward: !!b.grants_reward,
                            customer_payment_amount: String(b.customer_payment_amount ?? ''),
                            paid_credit_amount: String(b.paid_credit_amount ?? ''),
                            bonus_credit_amount: String(b.bonus_credit_amount ?? ''),
                            free_voucher_qty: String(b.free_voucher_qty ?? ''),
                            reward_qualifying_amount: b.reward_qualifying_amount != null ? String(b.reward_qualifying_amount) : '',
                            is_active: b.is_active, effective_from: b.effective_from ?? '', effective_to: b.effective_to ?? '',
                            commission_classification: 'third_party',
                            tier1_rate: b.tier1_rate != null ? String(b.tier1_rate) : '',
                            tier2_rate: b.tier2_rate != null ? String(b.tier2_rate) : '',
                            staff_commission_rate: ownRateText(b.staff_commission_rate),
                            store_ids: ((st4 as any[]) ?? []).map(x => x.store_id),
                            voucher_ids: ((vs2 as any[]) ?? []).map(x => x.voucher_id) });
                        }}><Pencil size={13} /></button></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}

      {bundleForm && (
        <Modal title={bundleForm.id ? 'Edit Premium Bundle' : 'New Premium Bundle'} maxWidth={560} onClose={() => setBundleForm(null)} confirmClose={bundleChanged}
          footer={<><button className="btn btn-secondary" onClick={() => setBundleForm(null)}>Cancel</button>
            <button className="btn btn-primary" onClick={saveBundle} disabled={bundleBusy}>{bundleBusy ? 'Saving…' : 'Save'}</button></>}>
          <div className="form-grid">
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>Bundle name *</label>
              <input value={bundleForm.name} onChange={e => setBundleForm(f => f && ({ ...f, name: e.target.value }))} placeholder="Bundle A" autoFocus />
            </div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>SKU</label>
              <input value={bundleForm.sku} onChange={e => setBundleForm(f => f && ({ ...f, sku: e.target.value }))} placeholder="e.g. PB-15000" />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Customer pays (S$) *</label>
                <input type="number" min={0} step={0.01} value={bundleForm.customer_payment_amount} onChange={e => setBundleForm(f => f && ({ ...f, customer_payment_amount: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Paid Credit (S$)</label>
                <input type="number" min={0} step={0.01} value={bundleForm.paid_credit_amount} onChange={e => setBundleForm(f => f && ({ ...f, paid_credit_amount: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Bonus Credit (S$)</label>
                <input type="number" min={0} step={0.01} value={bundleForm.bonus_credit_amount} onChange={e => setBundleForm(f => f && ({ ...f, bonus_credit_amount: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Free vouchers</label>
                <input type="number" min={0} value={bundleForm.free_voucher_qty} onChange={e => setBundleForm(f => f && ({ ...f, free_voucher_qty: e.target.value }))} placeholder="auto from payment" />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Reward threshold (S$)</label>
                <input type="number" min={0} step={0.01} value={bundleForm.reward_qualifying_amount} onChange={e => setBundleForm(f => f && ({ ...f, reward_qualifying_amount: e.target.value }))} placeholder="994" />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Commission classification</label>
                {/* Not a choice any more. Migration 243 made the third-party
                    rate mandatory for package and bundle sales and constrained
                    the column, so a dropdown here would offer something the
                    database refuses to store. */}
                <div className="therapy-fixed-field">
                  Third-party rate — fixed for all package and bundle sales.
                </div>
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Tier 1 rate (%)</label>
                <input type="number" min={0} max={100} step={0.1} value={bundleForm.tier1_rate} disabled={!canSetRates} onChange={e => setBundleForm(f => f && ({ ...f, tier1_rate: e.target.value }))} placeholder="default" />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Tier 2 rate (%)</label>
                <input type="number" min={0} max={100} step={0.1} value={bundleForm.tier2_rate} disabled={!canSetRates} onChange={e => setBundleForm(f => f && ({ ...f, tier2_rate: e.target.value }))} placeholder="default" />
                {!canSetRates && <div data-note="own-rates-owner-only" style={{ fontSize: 12, color: 'var(--text-muted)', marginTop: 4 }}>{COMMISSION_RATE_NOTES.ownRatesReadOnly}</div>}
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Effective from</label>
                <input type="date" value={bundleForm.effective_from} onChange={e => setBundleForm(f => f && ({ ...f, effective_from: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Effective to</label>
                <input type="date" value={bundleForm.effective_to} onChange={e => setBundleForm(f => f && ({ ...f, effective_to: e.target.value }))} />
              </div>
            </div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>Available at stores</label>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                {stores.map(s3 => (
                  <label key={s3.id} style={{ display: 'flex', gap: 5, alignItems: 'center', fontSize: 12.5 }}>
                    <input type="checkbox" style={{ width: 'auto' }} checked={bundleForm.store_ids.includes(s3.id)}
                      onChange={e => setBundleForm(f => f && ({ ...f, store_ids: e.target.checked ? [...f.store_ids, s3.id] : f.store_ids.filter(x => x !== s3.id) }))} />
                    {s3.name}
                  </label>
                ))}
              </div>
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>Leave all unticked to allow every store.</div>
            </div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>Eligible voucher choices *</label>
              <div style={{ maxHeight: 150, overflowY: 'auto', border: '1px solid var(--border)', borderRadius: 'var(--radius-sm)', padding: 8 }}>
                {allVouchers.map(v => (
                  <label key={v.id} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 12.5, padding: '2px 0' }}>
                    <input type="checkbox" style={{ width: 'auto' }} checked={bundleForm.voucher_ids.includes(v.id)}
                      onChange={e => setBundleForm(f => f && ({ ...f, voucher_ids: e.target.checked ? [...f.voucher_ids, v.id] : f.voucher_ids.filter(x => x !== v.id) }))} />
                    {v.name}
                  </label>
                ))}
              </div>
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>The customer may mix any of these up to the free quantity.</div>
            </div>
            <div>
              <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13 }}>
                <input type="checkbox" checked={bundleForm.grants_reward} style={{ width: 'auto' }}
                  onChange={e => setBundleForm(f => f && ({ ...f, grants_reward: e.target.checked }))} /> Also grant free reward vouchers
              </label>
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                Off by default: the customer receives the Paid and Bonus Credit only, and no voucher selection is needed at the till.
              </div>
            </div>
            <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13 }}>
              <input type="checkbox" checked={bundleForm.is_active} style={{ width: 'auto' }} onChange={e => setBundleForm(f => f && ({ ...f, is_active: e.target.checked }))} /> Active
            </label>
            {bundleErr && <div className="alert alert-danger" style={{ marginBottom: 0 }}><span>⚠</span><div>{bundleErr}</div></div>}
          </div>
        </Modal>
      )}

      {tab === 'credit' && canManage && (
        <>
          <div style={{ marginBottom: 12, display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
            <div style={{ fontSize: 12.5, color: 'var(--text-muted)', maxWidth: 640 }}>
              A customer pays for a Credit Package and receives Paid Credit, and Bonus Credit when the package
              gives it. What the credit buys at the till is set in each package's <strong>Rules</strong>, which
              only the Owner changes. The package line itself can never be paid with Redeem Products. Some older
              sales also came with free vouchers; any still owed are handed over under Vouchers to hand over.
            </div>
            <button className="btn btn-primary" onClick={() => { setPkgForm({ ...emptyPkg }); setPkgErr(null); }}><Plus size={16} /> New Package</button>
          </div>
          <div className="card">
            {creditPkgs.length === 0 ? <div className="empty-state" style={{ padding: 40 }}><p>No credit packages yet.</p></div> : (
              <div className="table-wrap">
                <table>
                  <thead><tr><th>Name</th><th>SKU</th><th style={{ textAlign: 'right' }}>Price</th><th style={{ textAlign: 'right' }}>Credit</th><th>Commission</th><th style={{ textAlign: 'right' }}>Tier 1 / 2</th><th>Effective</th><th>Active</th><th></th></tr></thead>
                  <tbody>
                    {creditPkgs.map(p2 => (
                      <tr key={p2.id}>
                        <td style={{ fontWeight: 600 }}>{p2.name}</td>
                        <td style={{ fontSize: 12, color: 'var(--text-muted)' }}>{p2.sku ?? '—'}</td>
                        <td style={{ textAlign: 'right' }}>{money(p2.customer_price)}</td>
                        <td style={{ textAlign: 'right' }}>{money(p2.paid_credit_amount)}</td>
                        <td style={{ fontSize: 12 }}>Third-party</td>
                        <td style={{ textAlign: 'right', fontSize: 12 }}>{p2.tier1_rate ?? 'default'} / {p2.tier2_rate ?? 'default'}</td>
                        <td style={{ fontSize: 12 }}>{d(p2.effective_from)}{p2.effective_to ? ` → ${d(p2.effective_to)}` : ''}</td>
                        <td>{p2.is_active ? <span className="badge badge-success">Active</span> : <span className="badge badge-muted">Inactive</span>}</td>
                        <td><button className="btn btn-secondary btn-sm" title="What this package's credit may buy"
                          onClick={() => setRulesFor({ id: p2.id, name: p2.name ?? 'Credit package' })}>Rules</button>
                        <button className="btn btn-secondary btn-sm btn-icon" onClick={async () => {
                          const { data: st3 } = await supabase.from('credit_package_stores').select('store_id').eq('package_id', p2.id);
                          // The voucher list and the reward threshold are not shown any more;
                          // they are read only so that Save sends them back as they are.
                          const { data: vs } = await supabase.from('credit_package_vouchers').select('voucher_id').eq('package_id', p2.id);
                          setPkgErr(null);
                          setPkgForm({ id: p2.id, name: p2.name ?? '', sku: p2.sku ?? '',
      allow_product: !!p2.allow_product, allow_voucher: !!p2.allow_voucher,
      allow_promotion: !!p2.allow_promotion, allow_therapy: !!p2.allow_therapy,
      allow_rental: !!p2.allow_rental, allow_event: !!p2.allow_event,
      allow_special_product: !!p2.allow_special_product,
      bonus_enabled: !!p2.bonus_enabled, bonus_mode: p2.bonus_mode ?? 'fixed',
      bonus_value: p2.bonus_value != null ? String(p2.bonus_value) : '', customer_price: String(p2.customer_price ?? ''),
                            paid_credit_amount: String(p2.paid_credit_amount ?? ''), is_active: p2.is_active,
                            effective_from: p2.effective_from ?? '', effective_to: p2.effective_to ?? '',
                            commission_classification: 'third_party',
                            staff_commission_enabled: p2.staff_commission_enabled ?? true,
                            tier1_rate: p2.tier1_rate != null ? String(p2.tier1_rate) : '',
                            tier2_rate: p2.tier2_rate != null ? String(p2.tier2_rate) : '',
                            staff_commission_rate: ownRateText(p2.staff_commission_rate),
                            reward_qualifying_amount: p2.reward_qualifying_amount != null ? String(p2.reward_qualifying_amount) : '',
                            store_ids: ((st3 as any[]) ?? []).map(x => x.store_id),
                            voucher_ids: ((vs as any[]) ?? []).map(x => x.voucher_id) });
                        }}><Pencil size={13} /></button></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}

      {pkgForm && (
        <Modal title={pkgForm.id ? 'Edit Credit Package' : 'New Credit Package'} maxWidth={540} onClose={() => setPkgForm(null)} confirmClose={creditPkgChanged}
          footer={<><button className="btn btn-secondary" onClick={() => setPkgForm(null)}>Cancel</button>
            <button className="btn btn-primary" onClick={saveCreditPkg} disabled={pkgBusy}>{pkgBusy ? 'Saving…' : 'Save'}</button></>}>
          <div className="form-grid">
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>Package name *</label>
              <input value={pkgForm.name} onChange={e => setPkgForm(f => f && ({ ...f, name: e.target.value }))} placeholder="$1,000 Credit Package" autoFocus />
            </div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>SKU</label>
              <input value={pkgForm.sku} onChange={e => setPkgForm(f => f && ({ ...f, sku: e.target.value }))} placeholder="e.g. CP-1000" />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Customer price (S$) *</label>
                <input type="number" min={0} step={0.01} value={pkgForm.customer_price} onChange={e => setPkgForm(f => f && ({ ...f, customer_price: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Paid Credit received (S$) *</label>
                <input type="number" min={0} step={0.01} value={pkgForm.paid_credit_amount} onChange={e => setPkgForm(f => f && ({ ...f, paid_credit_amount: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Commission classification</label>
                {/* Not a choice any more. Migration 243 made the third-party
                    rate mandatory for package and bundle sales and constrained
                    the column, so a dropdown here would offer something the
                    database refuses to store. */}
                <div className="therapy-fixed-field">
                  Third-party rate — fixed for all package and bundle sales.
                </div>
              </div>
            </div>

            {/* ---- What this package's credit buys: the till's rules, read-only ----
                The Owner, 9 Oct 2026 (Q15 A): the till is right. The tick boxes
                that were here never decided anything; the package's spending
                rules do, and only the Owner changes them, with Rules. */}
            <div className="form-group" style={{ marginBottom: 0 }} data-credit-rules="">
              <label>What this package's credit buys</label>
              {pkgRulesErr ? (
                <div className="alert alert-danger" role="alert" style={{ marginBottom: 0 }}>
                  <span>⚠</span><div>The rules could not be loaded: {pkgRulesErr}</div>
                </div>
              ) : !pkgRules ? (
                <div className="therapy-remaining-hint">Loading the rules…</div>
              ) : (
                <div className="therapy-definition-current" style={{ marginTop: 0 }}>
                  <div><strong>Paid Credit:</strong> {pkgRules.paid.length ? pkgRules.paid.map(categoryLabel).join(', ') : <em>nothing</em>}</div>
                  <div><strong>Bonus Credit:</strong> {pkgRules.bonus.length ? pkgRules.bonus.map(categoryLabel).join(', ') : <em>nothing</em>}</div>
                  <div className="therapy-remaining-hint" style={{ marginTop: 4 }}>
                    {pkgRules.source === 'configured' ? 'Set for this package.' : 'The standard rule, used by every package with no rule of its own.'}
                  </div>
                </div>
              )}
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 5 }}>
                The till follows these rules. {isOwner
                  ? (pkgForm.id ? 'To change them, close this form and press Rules beside this package.'
                                : 'Save the package first, then press Rules beside it to change them.')
                  : 'Only the Owner changes them, with Rules beside each package.'}
                {' '}Credit can never buy another Credit Package or a Premium Bundle.
              </div>
            </div>

            {/* ---- Bonus Credit ---- */}
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                <input type="checkbox" style={{ width: 'auto' }} checked={pkgForm.bonus_enabled}
                  onChange={e => setPkgForm(f => f && ({ ...f, bonus_enabled: e.target.checked }))} />
                Also issue Bonus Credit
              </label>
              {pkgForm.bonus_enabled && (
                <div style={{ display: 'flex', gap: 8, marginTop: 6, alignItems: 'flex-end', flexWrap: 'wrap' }}>
                  <div style={{ flex: '0 0 150px' }}>
                    <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>Bonus type</div>
                    <select value={pkgForm.bonus_mode}
                      onChange={e => setPkgForm(f => f && ({ ...f, bonus_mode: e.target.value as 'fixed' | 'percentage' }))}>
                      <option value="fixed">Fixed amount</option>
                      <option value="percentage">Percentage of price</option>
                    </select>
                  </div>
                  <div style={{ flex: '0 0 140px' }}>
                    <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                      {pkgForm.bonus_mode === 'percentage' ? 'Percentage (%)' : 'Amount (S$)'}
                    </div>
                    <input type="number" min={0} step={0.01} value={pkgForm.bonus_value}
                      onChange={e => setPkgForm(f => f && ({ ...f, bonus_value: e.target.value }))} />
                  </div>
                  <div style={{ fontSize: 12.5, paddingBottom: 6 }}>
                    Bonus issued: <strong>S${(() => {
                      const price = Number(pkgForm.customer_price || 0);
                      const val = Number(pkgForm.bonus_value || 0);
                      return (pkgForm.bonus_mode === 'percentage' ? price * val / 100 : val).toFixed(2);
                    })()}</strong>
                  </div>
                </div>
              )}
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 5 }}>
                A percentage is taken from the <strong>customer price</strong>, not the credit issued.
                Bonus Credit is paid with its own Redeem Products method (Redeem Products — Credit Package Bonus), chosen at the till; what it buys is shown above.
              </div>
            </div>

            {/* ---- What the customer will actually receive ---- */}
            <div style={{ background: 'var(--bg)', borderRadius: 'var(--radius-sm)', padding: 10, fontSize: 12.5 }}>
              <div style={{ fontWeight: 700, marginBottom: 4 }}>This package issues</div>
              {(() => {
                const price = Number(pkgForm.customer_price || 0);
                const paid = Number(pkgForm.paid_credit_amount || 0);
                const bonus = !pkgForm.bonus_enabled ? 0
                  : (pkgForm.bonus_mode === 'percentage'
                      ? price * Number(pkgForm.bonus_value || 0) / 100
                      : Number(pkgForm.bonus_value || 0));
                const spendable = (cats?: string[]) => !pkgRules ? <em>see the rules above</em>
                  : cats && cats.length ? cats.map(categoryLabel).join(', ') : <em>nothing</em>;
                return (<>
                  <div>Paid Credit <strong>S${paid.toFixed(2)}</strong>, spendable on {spendable(pkgRules?.paid)}</div>
                  <div>Bonus Credit <strong>S${bonus.toFixed(2)}</strong>, spendable on {spendable(pkgRules?.bonus)}</div>
                  <div style={{ color: 'var(--text-muted)', marginTop: 4 }}>
                    The full credit and bonus are issued even if the package is discounted or made FOC.
                    Commission is earned only on money actually paid.
                  </div>
                </>);
              })()}
            </div>

            <div className="form-grid-2">
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Tier 1 rate (%)</label>
                <input type="number" min={0} max={100} step={0.1} value={pkgForm.tier1_rate} disabled={!canSetRates} onChange={e => setPkgForm(f => f && ({ ...f, tier1_rate: e.target.value }))} placeholder="default" />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Tier 2 rate (%)</label>
                <input type="number" min={0} max={100} step={0.1} value={pkgForm.tier2_rate} disabled={!canSetRates} onChange={e => setPkgForm(f => f && ({ ...f, tier2_rate: e.target.value }))} placeholder="default" />
                {!canSetRates && <div data-note="own-rates-owner-only" style={{ fontSize: 12, color: 'var(--text-muted)', marginTop: 4 }}>{COMMISSION_RATE_NOTES.ownRatesReadOnly}</div>}
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Effective from</label>
                <input type="date" value={pkgForm.effective_from} onChange={e => setPkgForm(f => f && ({ ...f, effective_from: e.target.value }))} />
              </div>
              <div className="form-group" style={{ marginBottom: 0 }}>
                <label>Effective to</label>
                <input type="date" value={pkgForm.effective_to} onChange={e => setPkgForm(f => f && ({ ...f, effective_to: e.target.value }))} />
              </div>
            </div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>Available at stores</label>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                {stores.map(s2 => (
                  <label key={s2.id} style={{ display: 'flex', gap: 5, alignItems: 'center', fontSize: 12.5 }}>
                    <input type="checkbox" style={{ width: 'auto' }} checked={pkgForm.store_ids.includes(s2.id)}
                      onChange={e => setPkgForm(f => f && ({ ...f, store_ids: e.target.checked ? [...f.store_ids, s2.id] : f.store_ids.filter(x => x !== s2.id) }))} />
                    {s2.name}
                  </label>
                ))}
              </div>
              <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>Leave all unticked to allow every store.</div>
            </div>
            {/* No reward section (the user, 10 Nov 2026): new sales give credit only.
                The voucher list and the threshold stay in the database, and in this
                form's state, and Save sends them back as they were read. */}
            <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13 }}>
              <input type="checkbox" checked={pkgForm.is_active} style={{ width: 'auto' }} onChange={e => setPkgForm(f => f && ({ ...f, is_active: e.target.checked }))} /> Active
            </label>
            {pkgErr && <div className="alert alert-danger" style={{ marginBottom: 0 }}><span>⚠</span><div>{pkgErr}</div></div>}
          </div>
        </Modal>
      )}

      {tab === 'holidays' && canManage && (
        <>
          <p style={{ fontSize: 12.5, color: 'var(--text-muted)', maxWidth: 640, marginBottom: 12 }}>
            Public holidays and company closures make unlimited therapy last longer: each one that falls on a Monday
            to Saturday inside a running period adds one day to its end. Sundays add nothing, as the business is
            closed anyway. Check each year's dates against a source, then mark them as checked.
          </p>
          <div className="card" style={{ padding: 14, marginBottom: 12 }} data-holiday-calendars="">
            <h3 style={{ fontSize: 13.5, fontWeight: 700, marginBottom: 10 }}>Holiday calendars and company closures</h3>
            <HolidayAdmin canManage={canManage} />
          </div>
          <details className="card" style={{ padding: 14, marginBottom: 12 }}>
            <summary style={{ cursor: 'pointer', fontWeight: 700, fontSize: 13.5 }}>Expiry recalculation preview</summary>
            <div style={{ marginTop: 10 }}><RecalculationPreview canManage={canManage} /></div>
          </details>
        </>
      )}

      {pkgModal && (
        <Modal title={pkgModal === 'new' ? 'New Therapy Package' : 'Edit Package'} maxWidth={440} onClose={() => setPkgModal(null)} confirmClose={therapyPkgChanged}
          footer={<><button className="btn btn-secondary" onClick={() => setPkgModal(null)}>Cancel</button>
            <button className="btn btn-primary" onClick={savePkg} disabled={busy === 'pkg' || pkgListsLoading}>
              {pkgListsLoading ? 'Loading…' : 'Save'}</button></>}>
          <div className="form-grid">
            <div className="form-group" style={{ marginBottom: 0 }}><label>Name *</label><input value={pkgName} onChange={e => setPkgName(e.target.value)} placeholder="e.g. Unlimited Therapy – 1 Year" /></div>
            <div className="form-group" style={{ marginBottom: 0 }}><label>SKU</label><input value={pkgSku} onChange={e => setPkgSku(e.target.value)} placeholder="e.g. TH-12M" /></div>
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label>What the customer receives *</label>
              <select value={pkgKind} onChange={e => setPkgKind(e.target.value as 'unlimited' | 'voucher' | 'choice')}>
                <option value="unlimited">Unlimited therapy for a period</option>
                <option value="voucher">A quantity of vouchers</option>
                <option value="choice">Customer chooses: unlimited therapy or vouchers</option>
              </select>
            </div>
            {pkgKind === 'choice' ? (
              <>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Unlimited therapy duration (calendar months) *</label>
                  <input type="number" min={1} value={pkgMonths} onChange={e => setPkgMonths(+e.target.value)} />
                </div>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Vouchers granted instead *</label>
                  <input type="number" min={1} value={pkgVoucherQty}
                    onChange={e => setPkgVoucherQty(+e.target.value)} />
                </div>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Vouchers the customer may choose from *</label>
                  <div className="therapy-choice-picker">
                    {/* Session vouchers only: a discount voucher is not a therapy. */}
                    {allVouchers.filter((v: any) => (v.voucher_kind === 'normal' && v.reward_eligible !== false) || pkgVoucherIds.includes(v.id)).map((v: any) => (
                      <label key={v.id} className={pkgVoucherIds.includes(v.id) ? 'chosen' : ''}>
                        <input type="checkbox" checked={pkgVoucherIds.includes(v.id)}
                          onChange={() => setPkgVoucherIds(ids =>
                            ids.includes(v.id) ? ids.filter(x => x !== v.id) : [...ids, v.id])} />
                        {v.name}
                      </label>
                    ))}
                    {pkgInactiveVouchers.filter(v => pkgVoucherIds.includes(v.id)).map(v => (
                      <label key={v.id} className="chosen">
                        <input type="checkbox" checked
                          onChange={() => setPkgVoucherIds(ids => ids.filter(x => x !== v.id))} />
                        {v.name}<span className="therapy-remaining-hint"> · no longer active — untick to remove</span>
                      </label>
                    ))}
                  </div>
                  {pkgVoucherIds.length === 0 && (
                    <div className="therapy-choice-hint">Choose at least one.</div>
                  )}
                </div>
                {servicesPicker}
                <div className="therapy-choice-hint">
                  Each purchased unit provides one of these, never both. The customer chooses at
                  the till, or later with Claim on the Purchased tab.
                </div>
              </>
            ) : pkgKind === 'unlimited' ? (
              <>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Duration (calendar months) *</label>
                  <input type="number" min={1} value={pkgMonths} onChange={e => setPkgMonths(+e.target.value)} />
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    The customer claims it within a year of purchase, then has unlimited therapy for
                    this many calendar months.
                  </div>
                </div>
                {servicesPicker}
              </>
            ) : (
              <>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Voucher *</label>
                  <SearchSelect value={pkgVoucherId} onChange={setPkgVoucherId}
                    placeholder="Search voucher name or code…"
                    options={allVouchers.map((v: any) => ({
                      value: v.id, label: v.name, sublabel: v.code,
                      search: `${v.name} ${v.code ?? ''}`,
                    }))} />
                </div>
                <div className="form-group" style={{ marginBottom: 0 }}>
                  <label>Vouchers granted *</label>
                  <input type="number" min={1} value={pkgVoucherQty}
                    onChange={e => setPkgVoucherQty(+e.target.value)} />
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 3 }}>
                    Issued to the customer as soon as the invoice is paid — there is nothing to
                    activate, so no duration applies. What the vouchers cover is set on the voucher
                    (Therapy Services → What a voucher gives).
                  </div>
                </div>
              </>
            )}
            <div className="form-group" style={{ marginBottom: 0 }}><label>Description</label><input value={pkgDesc} onChange={e => setPkgDesc(e.target.value)} /></div>
            {err && <div className="alert alert-danger" style={{ marginBottom: 0 }} role="alert"><span>⚠</span><div>{err}</div></div>}
            <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13, cursor: 'pointer' }}>
              <input type="checkbox" checked={pkgActive} onChange={e => setPkgActive(e.target.checked)} style={{ width: 'auto' }} /> Active
            </label>
          </div>
        </Modal>
      )}

      {reschedEnt && reschedDate === null && (
        <DateModal title={`Reschedule — ${reschedEnt.entitlement_no}`} label="New scheduled date"
          initial={reschedEnt.scheduled_date ?? sgToday()} min={sgToday()} max={reschedEnt.activation_deadline}
          confirmLabel="Next" helpText={`Must be on or before the deadline ${d(reschedEnt.activation_deadline)}.`}
          onClose={() => setReschedEnt(null)} onSubmit={(dt) => setReschedDate(dt)} />
      )}
      {reschedEnt && reschedDate !== null && (
        <ReasonModal title="Reason for date change" label="Reason for the date change"
          confirmLabel="Save" onClose={() => { setReschedEnt(null); setReschedDate(null); }}
          onSubmit={(reason) => submitReschedule(reschedEnt, reschedDate, reason)} />
      )}
      {cancelEnt && (
        // THERAPY-9: closing a package moves no money. The invoice's Refund /
        // Cancel is where money goes back, so the window says so and links to it.
        <Modal title={`Cancel package — ${cancelEnt.entitlement_no}`} maxWidth={460} onClose={() => setCancelEnt(null)}
          confirmClose={!!cancelReason.trim()}
          footer={<>
            <button className="btn btn-secondary" onClick={() => setCancelEnt(null)}>Keep the package</button>
            <button className="btn btn-danger" disabled={!cancelReason.trim() || busy === cancelEnt.id}
              onClick={() => void submitCancel()}>Cancel package</button>
          </>}>
          <div className="form-grid" data-cancel-package="">
            <div className="alert alert-warning" style={{ marginBottom: 0 }}>
              <span>⚠</span>
              <div>
                <strong>No money is paid back here.</strong> This only closes the package, so it can no
                longer be claimed. The invoice stays as it is, and so does any commission on it:
                commission follows the money.
                {cancelEnt.invoice_id
                  ? <> To give money back, use Refund / Cancel on the invoice:{' '}
                      <a href={`/invoices?review=${cancelEnt.invoice_id}`}>open {cancelEnt.invoice_no ?? 'the invoice'}</a>.</>
                  : <> To give money back, use Refund / Cancel on the invoice.</>}
              </div>
            </div>
            {cancelEnt.invoice_closed_reason && (
              <div className="therapy-remaining-hint">{cancelEnt.invoice_closed_reason}, so this package should be closed.</div>
            )}
            <div className="form-group" style={{ marginBottom: 0 }}>
              <label htmlFor="cancel-package-reason">Why is this package being closed? *</label>
              <textarea id="cancel-package-reason" rows={3} value={cancelReason} autoFocus
                placeholder="For example: the sale was refunded on the invoice"
                onChange={e => setCancelReason(e.target.value)} />
            </div>
          </div>
        </Modal>
      )}
      {priceFor && (
        <StorePriceEditor kind="therapy" targetId={priceFor.id} targetName={priceFor.name}
          stores={stores} onClose={() => setPriceFor(null)} />
      )}
      {rulesFor && (
        <CreditSpendingRules packageId={rulesFor.id} packageName={rulesFor.name}
          canEdit={isOwner} onClose={() => setRulesFor(null)} />
      )}
      {claimFor && (
        <PurchasedClaimPanel purchasedId={claimFor.id}
          customerName={customerLabel(claimFor as any)} customerPhone={(claimFor as any).customer_phone ?? ''}
          // Anyone at the counter hands a purchase's vouchers over, as anyone
          // can on Vouchers to hand over (owner's decision, 25 Sep 2026).
          // Switching stays Owner/Manager.
          canCollectVouchers canSwitch={canManage}
          onDone={() => { void loadList('purchased'); void loadList('vouchers'); }}
          onSwitch={() => { const id = claimFor.id; setClaimFor(null); setBenefitFor(id); }}
          onClose={() => setClaimFor(null)} />
      )}
      {benefitFor && (
        <BenefitChoicePanel purchasedId={benefitFor} canSwitch={canManage}
          onDone={() => { void loadList('purchased'); void loadList('vouchers'); }}
          onClose={() => setBenefitFor(null)} />
      )}
      {claimVouchersFor && (
        <VoucherClaimPanel entitlementId={claimVouchersFor}
          // Any staff member of the reward's store hands its vouchers over:
          // purchased packages taken as vouchers, credit packages and premium
          // bundles alike (the Owner, 25 Sep and 9 Oct 2026, Q16 A). The server
          // checks the store and stops more going out than the reward allows.
          // A reward with no sale and no voucher list waits for an Owner or
          // Manager (the Owner, 9 Oct 2026).
          canClaim canManage={canManage}
          onClaimed={() => { void loadList('vouchers'); void loadList('purchased'); }}
          onClose={() => setClaimVouchersFor(null)} />
      )}
    </div>
  );
};

export default TherapyPage;
