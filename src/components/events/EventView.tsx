import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowLeft, CalendarDays, ClipboardCheck, ClipboardList, Clock, Globe, MonitorSmartphone, Pencil, QrCode, Receipt, RefreshCw, Store, Ticket,
  Trash2, Users,
} from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../context/AuthContext';
import { isManagerOrAbove, isOwnerOrManager } from '../../types';
import { Modal, ReasonModal } from '../ui';
import QRCodeCard from '../QRCodeCard';
import { GuestsTab } from './GuestsTab';
import { CheckInPanel } from './CheckInPanel';
import { SalesTab } from './SalesTab';
import { WebOrdersTab } from './WebOrdersTab';
import { WebsiteTab } from './WebsiteTab';
import { PlanningTab } from './PlanningTab';
import { VipPlacesLine, useVipPlaces } from './VipPlaces';
import { PaidEntryLine, useEventEntry } from './PaidEntry';
import { GuestSaved } from './GuestModal';
import {
  EventPlanning, EventRow, EventWebExtras, Guest, PlanningState, STATUS_BADGE, StaffOption, dayLoads, eventStatus, fmtDate,
  fmtDayList, fmtDayMonth, fmtHours, fmtWeekday, loadText, loadTone, money, normalizeGuest, normalizePlanning, normalizeWebExtras,
  overCapacityText,
} from './model';

// 436: 'website' is the event's own website (settings, keys, test mode).
// 436 round 7: 'planning' is what the guests answered (S2).
type Tab = 'guests' | 'checkin' | 'planning' | 'sales' | 'web' | 'website';

/**
 * 415: while Check-in is open and the page is in sight, the guest list is read
 * again this often, so a second door device sees who the first checked in.
 */
export const CHECK_IN_REFRESH_MS = 25_000;
/**
 * 436 round 7 (K13): the planning answers carry every answer, questions
 * included, so while Check-in is open they are read with the guest list at
 * most this often (on entering Check-in, after a save, after a Website tab
 * change and away from Check-in: at every guest-list read).
 */
export const PLANNING_REFRESH_MS = 120_000;

export const EventView: React.FC<{
  event: EventRow;
  today: string;
  canManage: boolean;
  staff: StaffOption[];
  currentUserId: string | null;
  currentUserName: string | null;
  onBack: () => void;
  onEdit: () => void;
  onDeleted: () => void;
  onChanged: () => void;
}> = ({ event, today, canManage, staff, currentUserId, currentUserName, onBack, onEdit, onDeleted, onChanged }) => {
  const { profile } = useAuth();
  // Website orders carry buyers' contacts and make invoices: Owners, Admins
  // and Managers only, as the server allows.
  const seesWebOrders = isManagerOrAbove(profile?.role);
  const [tab, setTab] = useState<Tab>('guests');
  const [guests, setGuests] = useState<Guest[] | null>(null);
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ tone: 'warning' | 'info'; text: string } | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [siteQr, setSiteQr] = useState(false);
  // 436: what the event's own website adds to each guest (VIP, To match,
  // gift, referral, VIP link). An event without a website, or a database
  // without 436, has none: the lists show as before. A read that fails (a
  // timeout, the network) keeps what was shown, and says so: the door must
  // not lose its VIP badges and gifts to one slow answer.
  const [extras, setExtras] = useState<EventWebExtras | null>(null);
  const [extrasErr, setExtrasErr] = useState<string | null>(null);
  const extrasSeq = useRef(0);
  const loadExtras = useCallback(async (): Promise<void> => {
    const mine = ++extrasSeq.current;
    const { data, error } = await supabase.rpc('event_web_guest_extras', { p_event_id: event.id });
    if (mine !== extrasSeq.current) return;
    if (!error) { setExtras(normalizeWebExtras(data)); setExtrasErr(null); return; }
    if (error.code === 'PGRST202' || error.code === '42883') { setExtras(null); setExtrasErr(null); return; }
    setExtrasErr(`Could not load the website details (VIP, To match, gifts); showing what was loaded before. ${error.message}`);
  }, [event.id]);
  // 560: the event's VIP places and their limit, read with the guest list.
  const vip = useVipPlaces(event.id);
  const { load: loadVip } = vip;
  // 561: an event with paid entry: its Standard, VIP and upgrade tickets, and the website's free sign-ups to look at.
  const entryRead = useEventEntry(event.id);
  const { entry, setting, err: entryErr, load: loadEntry } = entryRead;

  // 436 round 7: the guests' planning answers (food, allergies, timing, talks,
  // access, how heard, question), merged by guest id as the extras are. A
  // database without round 7 has none ('none'): the page is as before. A read
  // that fails keeps the badges shown, and says so; with nothing read yet the
  // export's answer columns say Not loaded ('error', K14).
  const [planning, setPlanning] = useState<EventPlanning | null>(null);
  const [planningState, setPlanningState] = useState<PlanningState>('loading');
  const [planningErr, setPlanningErr] = useState<string | null>(null);
  const planningSeq = useRef(0);
  const planningLoadedAt = useRef<number | null>(null);
  const planningHad = useRef(false);
  const tabNow = useRef<Tab>('guests');
  const loadPlanning = useCallback(async (): Promise<void> => {
    const mine = ++planningSeq.current;
    const { data, error } = await supabase.rpc('event_planning_list', { p_event_id: event.id });
    if (mine !== planningSeq.current) return;
    if (!error) {
      setPlanning(normalizePlanning(data)); setPlanningState('loaded'); setPlanningErr(null);
      planningHad.current = true; planningLoadedAt.current = Date.now();
      return;
    }
    if (error.code === 'PGRST202' || error.code === '42883') {
      setPlanning(null); setPlanningState('none'); setPlanningErr(null); planningHad.current = false;
      planningLoadedAt.current = Date.now();
      return;
    }
    setPlanningState(planningHad.current ? 'loaded' : 'error');
    setPlanningErr(planningHad.current
      ? `Could not load the guests' answers (food, allergies, timing); showing what was loaded before. ${error.message}`
      : `Could not load the guests' answers (food, allergies, timing). ${error.message}`);
  }, [event.id]);
  /** After a guest-list read: away from Check-in always; on it, once nothing is read yet or the last read is 2 minutes old. */
  const planningDue = () => tabNow.current !== 'checkin' || planningLoadedAt.current === null
    || Date.now() - planningLoadedAt.current >= PLANNING_REFRESH_MS;

  // Each load is numbered, so an older answer never replaces a newer one; and
  // a load that was on its way while a row changed here (a check-in) is read
  // again, so it cannot put back what the row showed before.
  const loadSeq = useRef(0);
  const changeSeq = useRef(0);
  const loadGuests = useCallback(async (): Promise<void> => {
    for (;;) {
      const mine = ++loadSeq.current;
      const changesBefore = changeSeq.current;
      setLoading(true);
      const { data, error } = await supabase.rpc('event_guest_list', { p_event_id: event.id });
      if (mine !== loadSeq.current) return;
      if (changeSeq.current !== changesBefore) continue;
      setLoading(false);
      if (error) { setErr(error.message); return; }
      setErr(null);
      setGuests((Array.isArray(data) ? data : []).map(normalizeGuest));
      void loadExtras();
      void loadVip();
      void loadEntry();
      if (planningDue()) void loadPlanning();
      return;
    }
  }, [event.id, loadExtras, loadVip, loadEntry, loadPlanning]);
  useEffect(() => { void loadGuests(); }, [loadGuests]);

  // 415: the door list follows the other door devices while Check-in is open:
  // every CHECK_IN_REFRESH_MS while the page is in sight, and when it comes back
  // into sight. Codes being typed are kept (they are held apart from the list).
  useEffect(() => {
    if (tab !== 'checkin') return;
    const visible = () => document.visibilityState !== 'hidden';
    const timer = window.setInterval(() => { if (visible()) void loadGuests(); }, CHECK_IN_REFRESH_MS);
    const onBack = () => { if (visible()) void loadGuests(); };
    window.addEventListener('focus', onBack);
    document.addEventListener('visibilitychange', onBack);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener('focus', onBack);
      document.removeEventListener('visibilitychange', onBack);
    };
  }, [tab, loadGuests]);

  // Entering Check-in reads the answers once (then at most every 2 minutes).
  useEffect(() => {
    tabNow.current = tab;
    if (tab === 'checkin') void loadPlanning();
  }, [tab, loadPlanning]);

  const loads = useMemo(() => dayLoads(event, guests), [event, guests]);
  const showsPlanning = planningState !== 'none'
    && (!!extras?.settings || Object.keys(planning?.guests ?? {}).length > 0);
  const status = eventStatus(event, today);
  // 3 Dec 2026 (the owner): the website this event is connected to, and its QR.
  // site_url is the Website tab's Sync URL address (event_web_settings_get), the
  // same site the VIP links use, so it follows the connection by itself.
  const siteUrl = (() => {
    const u = extras?.settings?.site_url?.trim();
    return u && /^https?:\/\/\S+$/i.test(u) ? u : null;
  })();
  const siteFile = `${event.name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'event'}-website-qr`;

  const onGuestSaved = async (r: GuestSaved) => {
    const done = `${r.name} is ${r.action ?? 'saved'}.`;
    // 415: a restored guest loses the days the event no longer has.
    const dropped = r.days_dropped?.length
      ? ` ${fmtDayList(r.days_dropped)} ${r.days_dropped.length === 1 ? 'is' : 'are'} no longer an event day, so ${r.days_dropped.length === 1 ? 'it was' : 'they were'} taken off.`
      : '';
    // 449: they had signed up again after being taken off: the days they asked for then come with them.
    const added = r.days_added?.length ? ` ${fmtDayList(r.days_added)} added, as they asked when they signed up again.` : '';
    setNotice(r.over_capacity.length || dropped
      ? { tone: 'warning', text: `${done}${added}${dropped}${r.over_capacity.length ? ` ${overCapacityText(r.over_capacity)}.` : ''}` }
      : { tone: 'info', text: `${done}${added}` });
    await loadGuests();
    onChanged();
  };

  const onGuestChange = (g: Guest) => {
    changeSeq.current += 1;
    setGuests(list => (list ?? []).map(x => (x.guest_id === g.guest_id ? g : x)));
  };

  // The window stays open until the event is deleted, showing why if it is not.
  const remove = async (reason: string): Promise<string | null> => {
    const { error } = await supabase.rpc('event_delete', { p_event_id: event.id, p_reason: reason });
    if (error) return error.message;
    onDeleted();
    return null;
  };

  return (
    <div>
      <button className="btn btn-secondary btn-sm events-back" onClick={onBack}><ArrowLeft size={14} /> All events</button>

      <div className="card events-head">
        <div className="events-head-top">
          <h2>{event.name} <span className={STATUS_BADGE[status].cls}>{STATUS_BADGE[status].label}</span></h2>
          <div className="events-head-actions">
            <button className="btn btn-secondary btn-sm" onClick={() => { void loadGuests(); onChanged(); }}>
              <RefreshCw size={13} className={loading ? 'spin' : ''} /> Refresh
            </button>
            {canManage && (
              <>
                <button className="btn btn-secondary btn-sm" onClick={onEdit}><Pencil size={13} /> Edit</button>
                <button className="btn btn-danger btn-sm" onClick={() => setDeleting(true)}><Trash2 size={13} /> Delete</button>
              </>
            )}
          </div>
        </div>
        <div className="events-line"><CalendarDays size={14} /><span>{fmtDayList(event.days.map(d => d.day))}</span></div>
        {fmtHours(event.daily_start, event.daily_end) && (
          <div className="events-line"><Clock size={14} /><span>Daily {fmtHours(event.daily_start, event.daily_end)}</span></div>
        )}
        <div className="events-line"><Store size={14} /><span>{event.stores.map(s => s.name).join(', ') || 'No store'}</span></div>
        {siteUrl && (
          <div className="events-line" data-event-site>
            <Globe size={14} />
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 10, flexWrap: 'wrap', minWidth: 0 }}>
              <a href={siteUrl} target="_blank" rel="noopener noreferrer" style={{ overflowWrap: 'anywhere' }}>
                {siteUrl.replace(/^https?:\/\//i, '')}
              </a>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => setSiteQr(true)} style={{ gap: 4 }}>
                <QrCode size={13} /> QR code
              </button>
            </span>
          </div>
        )}
        <div className="events-line">
          <Ticket size={14} />
          <div className="events-chips">
            {event.options.map(o => (
              <span key={o.id} className={`events-chip events-chip-price${o.is_active ? '' : ' events-chip-off'}`}
                title={o.is_active ? undefined : 'Off sale'}>
                {o.name}{entry && o.id === entry.vip_option_id ? ' (VIP)' : ''} {money(o.price)}
                {o.early_bird_price != null && event.early_bird_until
                  ? ` · early bird ${money(o.early_bird_price)} until ${fmtDayMonth(event.early_bird_until)}` : ''}
              </span>
            ))}
          </div>
        </div>
        <div className="events-line">
          <Users size={14} />
          <div className="events-chips">
            {loads.map(l => {
              const tone = loadTone(l);
              return (
                <span key={l.day} className={`events-chip${tone === 'over' ? ' events-chip-over' : tone === 'full' ? ' events-chip-full' : ''}`}>
                  {fmtWeekday(l.day)}: {loadText(l)}{tone === 'over' ? ' · over capacity' : tone === 'full' ? ' · full' : ''} · {l.attended} in
                </span>
              );
            })}
          </div>
        </div>
        <PaidEntryLine event={event} entry={entry} setting={setting} read={entryRead} hasWebsite={!!extras?.settings} ended={status === 'ended'}
          onSaved={text => { setNotice({ tone: 'info', text }); onChanged(); }} />
        <VipPlacesLine event={event} vip={vip} mayEdit={isOwnerOrManager(profile?.role)} ended={status === 'ended'} paidEntry={!!entry}
          onSaved={text => setNotice({ tone: 'info', text })} />
        {event.early_bird_until && event.early_bird_percent != null && (
          <div className="events-sub">
            Early bird: {event.early_bird_percent}% off per person on invoices dated on or before {fmtDate(event.early_bird_until)}.
          </div>
        )}
        {event.description && <div style={{ fontSize: 13 }}>{event.description}</div>}
        {event.notes && <div className="events-sub">Notes: {event.notes}</div>}
      </div>

      {err && <div className="alert alert-danger" role="alert"><span>⚠</span><div>{err}</div></div>}
      {extrasErr && <div className="alert alert-warning" role="alert" data-extras-error><span>⚠</span><div>{extrasErr}</div></div>}
      {entryErr && (
        <div className="alert alert-warning" role="alert" data-entry-error><span>⚠</span>
          <div>Could not load the event's paid entry (Standard tickets, upgrades, website sign-ups){entry ? '; showing what was loaded before' : ''}. {entryErr}</div></div>
      )}
      {planningErr && <div className="alert alert-warning" role="alert" data-planning-error><span>⚠</span><div>{planningErr}</div></div>}
      {notice && (
        <div className={`alert ${notice.tone === 'warning' ? 'alert-warning' : 'alert-info'}`} role="status">
          <span>{notice.tone === 'warning' ? '⚠' : '✓'}</span>
          <div style={{ flex: 1 }}>{notice.text}</div>
          <button className="btn btn-secondary btn-sm" onClick={() => setNotice(null)}>Dismiss</button>
        </div>
      )}

      <div className="events-tabs" role="tablist">
        <button role="tab" aria-selected={tab === 'guests'} className={`events-tab${tab === 'guests' ? ' active' : ''}`}
          onClick={() => setTab('guests')}><Users size={15} /> Guests</button>
        <button role="tab" aria-selected={tab === 'checkin'} className={`events-tab${tab === 'checkin' ? ' active' : ''}`}
          onClick={() => setTab('checkin')}><ClipboardCheck size={15} /> Check-in</button>
        {showsPlanning && (
          <button role="tab" aria-selected={tab === 'planning'} className={`events-tab${tab === 'planning' ? ' active' : ''}`}
            onClick={() => setTab('planning')}><ClipboardList size={15} /> Planning</button>
        )}
        <button role="tab" aria-selected={tab === 'sales'} className={`events-tab${tab === 'sales' ? ' active' : ''}`}
          onClick={() => setTab('sales')}><Receipt size={15} /> Sales</button>
        {seesWebOrders && (
          <button role="tab" aria-selected={tab === 'web'} className={`events-tab${tab === 'web' ? ' active' : ''}`}
            onClick={() => setTab('web')}><Globe size={15} /> Website orders</button>
        )}
        {seesWebOrders && (
          <button role="tab" aria-selected={tab === 'website'} className={`events-tab${tab === 'website' ? ' active' : ''}`}
            onClick={() => setTab('website')}><MonitorSmartphone size={15} /> Website</button>
        )}
      </div>

      {tab === 'guests' && (
        <GuestsTab event={event} guests={guests ?? []} loading={loading} loads={loads} staff={staff}
          currentUserId={currentUserId} currentUserName={currentUserName}
          onSaved={r => { void onGuestSaved(r); }} onReload={async () => { await loadGuests(); onChanged(); }} extras={extras}
          planning={planning} planningState={planningState} onPlanningSaved={() => { void loadPlanning(); }} entry={entry} setting={setting} />
      )}
      {tab === 'checkin' && (
        guests === null
          ? <div className="card empty-state"><p>{loading ? 'Loading the guest list…' : 'The guest list could not be loaded.'}</p></div>
          : <CheckInPanel event={event} guests={guests} loads={loads} today={today}
              currentUserId={currentUserId} currentUserName={currentUserName} onGuestChange={onGuestChange}
              extras={extras} onExtrasChanged={() => { void loadExtras(); }} planning={planning}
              entry={entry} onDaysChanged={loadGuests} />
      )}
      {tab === 'planning' && showsPlanning && <PlanningTab event={event} hasWebsite={!!extras?.settings} />}
      {tab === 'sales' && <SalesTab event={event} upgraded={(guests ?? []).flatMap(g => {
        const u = g.status === 'registered' ? entry?.upgrades[g.guest_id] : undefined;
        return u ? [{ invoice_no: g.invoice_no, standard_invoice_no: u.standard_invoice_no }] : [];
      })} />}
      {tab === 'web' && seesWebOrders && (
        <WebOrdersTab event={event} takesEntry={!!setting?.website} onInvoiced={() => { void loadGuests(); onChanged(); }} />
      )}
      {tab === 'website' && seesWebOrders && (
        <WebsiteTab event={event} onChanged={() => { void loadExtras(); void loadPlanning(); }} />
      )}

      {deleting && (
        <ReasonModal title={`Delete ${event.name}`} label="Why is it being deleted?" confirmLabel="Delete event"
          placeholder="e.g. Set up by mistake"
          onClose={() => setDeleting(false)} onSubmitAsync={remove} />
      )}
      {siteQr && siteUrl && (
        <Modal title="Event website" onClose={() => setSiteQr(false)} maxWidth={420}>
          <QRCodeCard url={siteUrl} title={event.name}
            caption="Scan to open the event's website. The PNG is print size."
            filename={siteFile} downloadWidth={1024} />
        </Modal>
      )}
    </div>
  );
};

export default EventView;
