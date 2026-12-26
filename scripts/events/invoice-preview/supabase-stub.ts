// In-memory stand-in for src/lib/supabase, used only by the invoice preview.
// Fixture data only (this repository is public). Every RPC call is recorded on
// window.__calls so the preview can be checked from the browser.
const date = '2026-10-05T02:00:00Z';
const common = { is_active: true, deleted_at: null };

// One event: Mon 19 and Tue 20 Oct 2026 at the van, 50% early bird until 9 Oct.
const EVENT = { id: 'ev-1', name: 'Preview Birthday', early_bird_until: '2026-10-09', early_bird_percent: 50 };
const DAYS = [{ day: '2026-10-19', capacity: 40, registered: 39 }, { day: '2026-10-20', capacity: null, registered: 12 }];
const OPTIONS = [
  { option_id: 'eo-1', option_name: '1 Day', days_count: 1, price: 61 },
  { option_id: 'eo-2', option_name: '2 Days', days_count: 2, price: 94 },
];
// 561: an event with paid entry, Sat 2 to Mon 4 Jan 2027: Standard once per person for any of the days, VIP, and the
// VIP upgrade of a paid Standard ticket. Its Monday is full.
const CLASS = { id: 'ev-2', name: 'Preview January Class' };
const CLASS_DAYS = [{ day: '2027-01-02', capacity: null, registered: 4 }, { day: '2027-01-03', capacity: null, registered: 3 }, { day: '2027-01-04', capacity: 5, registered: 5 }];
const CLASS_OPTIONS = [
  { option_id: 'eo-std', option_name: 'Standard', days_count: 3, price: 10, kind: 'standard' },
  { option_id: 'eo-vip', option_name: '3 Days', days_count: 3, price: 94, kind: 'vip' },
  { option_id: 'eo-up', option_name: 'VIP upgrade', days_count: 3, price: 84, kind: 'upgrade' },
];
const eventOf = (optionId: string) => CLASS_OPTIONS.some(o => o.option_id === optionId)
  ? { ...CLASS, options: CLASS_OPTIONS, days: CLASS_DAYS } : { ...EVENT, options: OPTIONS, days: DAYS };

const tables: Record<string, any[]> = {
  stores: [{ id: 'st-van', name: 'Preview Van & Roadshow', code: 'VAN', ...common }],
  customers: [
    { id: 'c-1', full_name: 'Customer One', first_name: 'Customer', last_name: 'One', phone: '+65 9123 0001', ...common },
    { id: 'c-2', full_name: 'Customer Two', first_name: 'Customer', last_name: 'Two', phone: '+65 9123 0002', ...common },
  ],
  profiles: [{ id: 'u-owner', full_name: 'Preview owner', role: 'owner', ...common }, { id: 'u-staff', full_name: 'Preview staff', role: 'staff', ...common }],
  products: [{ id: 'p-tea', name: 'Preview Tea', sku: 'TEA', product_type: 'own', ...common }],
  store_inventory: [{ store_id: 'st-van', product_id: 'p-tea', current_qty: 50 }],
  payment_methods: [{ id: 'pm-cash', name: 'Cash', ...common }],
  invoices: [{
    id: 'inv-1', invoice_no: 'INV-2026-9001', store_id: 'st-van', customer_id: 'c-2', status: 'unpaid',
    subtotal: 61, discount_total: 0, manual_discount: 0, total_amount: 61, paid_amount: 0, created_at: date,
    business_date: '2026-10-05', created_by: 'u-owner', edit_count: 0, ...common,
  }, {
    // 561: two Standard tickets, one of whose people is VIP by now, and that upgrade.
    id: 'inv-std', invoice_no: 'INV-2026-9101', store_id: 'st-van', customer_id: 'c-1', status: 'unpaid',
    subtotal: 20, discount_total: 0, manual_discount: 0, total_amount: 20, paid_amount: 0, created_at: date,
    business_date: '2026-10-05', created_by: 'u-owner', edit_count: 0, ...common,
  }, {
    id: 'inv-up', invoice_no: 'INV-2026-9102', store_id: 'st-van', customer_id: 'c-2', status: 'unpaid',
    subtotal: 84, discount_total: 0, manual_discount: 0, total_amount: 84, paid_amount: 0, created_at: date,
    business_date: '2026-10-05', created_by: 'u-owner', edit_count: 0, ...common,
  }, {
    // 561: two people let in free, FOC not confirmed yet.
    id: 'inv-foc', invoice_no: 'INV-2026-9106', store_id: 'st-van', customer_id: 'c-1', status: 'unpaid',
    subtotal: 0, discount_total: 0, manual_discount: 0, total_amount: 0, paid_amount: 0, created_at: date, has_foc: true, foc_total: 20,
    business_date: '2026-10-05', created_by: 'u-owner', edit_count: 0, ...common,
  }],
  invoice_items: [{
    id: 'ii-1', invoice_id: 'inv-1', line_kind: 'event_ticket', product_id: null, quantity: 2, unit_price: 30.5,
    line_total: 61, foc_quantity: 0, event_ticket_option_id: 'eo-1', event_days: ['2026-10-19'],
    item_name_snapshot: 'Preview Birthday — 1 Day',
  }, {
    id: 'ii-std', invoice_id: 'inv-std', line_kind: 'event_ticket', product_id: null, quantity: 2, unit_price: 10,
    line_total: 20, foc_quantity: 0, event_ticket_option_id: 'eo-std', event_days: CLASS_DAYS.map(d => d.day),
    item_name_snapshot: 'Preview January Class — Standard',
  }, {
    id: 'ii-up', invoice_id: 'inv-up', line_kind: 'event_ticket', product_id: null, quantity: 1, unit_price: 84,
    line_total: 84, foc_quantity: 0, event_ticket_option_id: 'eo-up', event_days: CLASS_DAYS.map(d => d.day),
    item_name_snapshot: 'Preview January Class — VIP upgrade',
  }, {
    id: 'ii-foc', invoice_id: 'inv-foc', line_kind: 'event_ticket', product_id: null, quantity: 2, unit_price: 10,
    line_total: 0, foc_quantity: 2, is_foc: true, foc_amount: 20, foc_reason: 'Guests of the speaker', event_ticket_option_id: 'eo-std',
    event_days: CLASS_DAYS.map(d => d.day), item_name_snapshot: 'Preview January Class — Standard',
  }],
  invoice_payments: [], invoice_service_staff: [], invoice_promotion_selections: [], invoice_revisions: [],
};
const guests: Record<string, any[]> = {
  'ii-1': [{ guest_id: 'g-1', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', status: 'registered' },
           { guest_id: 'g-2', name: 'Guest Friend', phone: null, customer_id: null, status: 'registered' }],
  'ii-std': [{ guest_id: 'g-s1', name: 'Customer One', phone: '+65 9123 0001', customer_id: 'c-1', status: 'registered',
               days: ['2027-01-02', '2027-01-03'], upgrade_of: null, upgraded_by: null },
             { guest_id: 'g-s2', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', status: 'cancelled',
               days: ['2027-01-04'], upgrade_of: null, upgraded_by: 'INV-2026-9102' }],
  'ii-up': [{ guest_id: 'g-v2', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', status: 'registered',
              days: CLASS_DAYS.map(d => d.day), upgrade_of: 'g-s2', upgraded_by: null }],
  'ii-foc': [{ guest_id: 'g-f1', name: 'Guest Free', phone: '+65 9123 0021', customer_id: null, status: 'registered', days: ['2027-01-02'], upgrade_of: null, upgraded_by: null },
             { guest_id: 'g-f2', name: 'Guest Freer', phone: '+65 9123 0022', customer_id: null, status: 'registered', days: ['2027-01-03'], upgrade_of: null, upgraded_by: null }],
};
// 561: event_standard_guests' answer, the invoice customer's own first.
const standardGuests = [
  { guest_id: 'g-s3', name: 'Guest Owing', phone: '+65 9123 0013', customer_id: null, invoice_no: 'INV-2026-9103',
    problem: "Guest Owing's Standard ticket (INV-2026-9103) is not paid in full yet. Take that payment first, then sell the VIP upgrade." },
  { guest_id: 'g-s4', name: 'Guest Paid', phone: '+65 9123 0014', customer_id: null, invoice_no: 'INV-2026-9104', problem: null },
  { guest_id: 'g-s5', name: 'Customer Two', phone: '+65 9123 0002', customer_id: 'c-2', invoice_no: 'INV-2026-9105', problem: null },
];

(window as any).__calls = [];
(window as any).__tables = tables;
// ?access=none (or __noEventAccess): staff of a store that is not the January class's. The database does not offer them
// its VIP upgrade, names nobody to them, and refuses the sale.
const noAccess = () => (window as any).__noEventAccess === true || new URLSearchParams(location.search).get('access') === 'none';
const NO_ACCESS = { code: '42501', message: 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.' };
const refused = (name: string, a: any) => noAccess() && (name === 'event_standard_guests'
  || (name === 'create_invoice_with_details' && (a?.p_items ?? []).some((l: any) => l.event_ticket_option_id === 'eo-up')));

const optionsFor = (bdate: string) => OPTIONS.map(o => {
  const early = bdate <= EVENT.early_bird_until;
  return { ...o, unit_price: early ? Math.round(o.price * (100 - EVENT.early_bird_percent)) / 100 : o.price,
    early_bird: early, early_bird_until: EVENT.early_bird_until as string | null, event_id: EVENT.id, event_name: EVENT.name, days: DAYS, kind: null as string | null };
}).concat(CLASS_OPTIONS.map(o => ({ ...o, unit_price: o.price, early_bird: false, early_bird_until: null, event_id: CLASS.id, event_name: CLASS.name, days: CLASS_DAYS })));

function rpcData(name: string, a: any): any {
  switch (name) {
    case 'invoice_list_page': {
      const rows = tables.invoices.filter(i => !i.deleted_at).map(i => ({ ...i,
        customer_name: tables.customers.find(c => c.id === i.customer_id)?.full_name ?? null }));
      const sum = (k: string) => rows.reduce((s, i) => s + Number(i[k] || 0), 0);
      return { rows, total: rows.length, pages: rows.length ? 1 : 0,
        summary: { matching: rows.length, total_amount: sum('total_amount'), paid: sum('paid_amount'),
          outstanding: rows.reduce((s, i) => s + Math.max(0, Number(i.total_amount) - Number(i.paid_amount)), 0) } };
    }
    case 'my_assigned_store_id': return 'st-van';
    case 'my_assigned_stores': return [{ store_id: 'st-van', store_name: 'Preview Van & Roadshow' }];
    case 'customer_search': return tables.customers;
    case 'event_ticket_options_for_sale': return optionsFor(a?.p_business_date ?? '2026-10-05').filter(o => o.kind !== 'upgrade' || !noAccess());
    // 560: two VIP places left of ten, and one person on the website with no confirmed payment yet (566); the preview does not refuse a save.
    case 'event_vip_places': return { limit: 10, people: 9, on_list: 8, payments: 1, checkouts: 0, left: 1, received: 0, transfers: 1, counter_left: 2, transfer_hours: 24, can_edit: true };
    case 'event_standard_guests': {
      const q = String(a?.p_search ?? '').toLowerCase();
      const own = (g: any) => (g.customer_id === a?.p_customer_id ? 0 : 1);
      return { guests: standardGuests.filter(g => !q || `${g.name} ${g.phone} ${g.invoice_no}`.toLowerCase().includes(q)).sort((x, y) => own(x) - own(y)), more: false };
    }
    case 'events_list': return [{ id: EVENT.id, name: EVENT.name }, { id: CLASS.id, name: CLASS.name }];
    case 'invoice_events': return (a?.p_invoice_ids ?? []).filter((id: string) =>
      tables.invoice_items.some(it => it.invoice_id === id && it.line_kind === 'event_ticket'))
      .map((id: string) => {
        const e = eventOf(tables.invoice_items.find(it => it.invoice_id === id)!.event_ticket_option_id);
        return { invoice_id: id, event_id: e.id, event_name: e.name, source: 'ticket' };
      });
    case 'invoice_event_guests': {
      const lines = tables.invoice_items.filter(it => it.invoice_id === a?.p_invoice_id && it.line_kind === 'event_ticket');
      const e = lines.length ? eventOf(lines[0].event_ticket_option_id) : null;
      return { event: e ? { event_id: e.id, event_name: e.name, source: 'ticket', override: false } : null,
        marked_not_event: false,
        lines: lines.map(it => {
          const at = eventOf(it.event_ticket_option_id);
          const o: any = at.options.find(x => x.option_id === it.event_ticket_option_id);
          return { invoice_item_id: it.id, event_id: at.id, event_name: at.name, option_id: it.event_ticket_option_id, option_name: o?.option_name,
            days_count: o?.days_count, kind: o?.kind === 'vip' ? null : o?.kind ?? null,
            days: it.event_days, event_days: at.days.map(d => d.day), guests: guests[it.id] ?? [] };
        }) };
    }
    case 'invoice_financial_position': {
      const inv = tables.invoices.find(i => i.id === a?.p_invoice_id);
      return { total: inv?.total_amount ?? 0, net_received: 0, outstanding: inv?.total_amount ?? 0, refund_due: 0, status: inv?.status };
    }
    case 'invoice_effective_affiliate': return { found: true, has_affiliate: false };
    case 'invoice_refund_options': {
      const inv = tables.invoices.find(i => i.id === a?.p_invoice_id);
      return { financial: { total: inv?.total_amount ?? 0, net_received: 0, outstanding: inv?.total_amount ?? 0, refund_due: 0, status: inv?.status },
        sources: [], stock: [], benefits: [], lines: [], review_required: false };
    }
    case 'invoice_benefit_review_options': return { lines: [] };
    case 'invoice_display_names': case 'invoice_therapy_summary': case 'exchange_invoice_details': return null;
    case 'invoice_bill_to_source': return '-';
    case 'preview_invoice_correction': return { invoice_no: tables.invoices.find(i => i.id === a?.p_invoice_id)?.invoice_no, status: 'unpaid', effects: [], needs_review: [], blocking: false };
    case 'create_invoice_with_details': {
      const id = `inv-${tables.invoices.length + 1}`;
      const lines = (a?.p_items ?? []) as any[];
      const items = lines.map((l, k) => {
        const o = optionsFor(a.p_header.business_date).find(x => x.option_id === l.event_ticket_option_id);
        const unit = o ? o.unit_price : 20;
        return { id: `${id}-l${k}`, invoice_id: id, line_kind: l.kind, product_id: l.product_id ?? null, quantity: l.quantity,
          unit_price: unit, line_total: unit * (l.quantity - (l.foc_quantity ?? 0)), foc_quantity: l.foc_quantity ?? 0,
          event_ticket_option_id: l.event_ticket_option_id ?? null, event_days: l.event_days ?? null,
          item_name_snapshot: o ? `${o.event_name} — ${o.option_name}` : 'Preview Tea' };
      });
      for (const it of items) if (it.line_kind === 'event_ticket') {
        guests[it.id] = (lines[items.indexOf(it)].attendees ?? []).map((p: any, k: number) => ({ guest_id: `${it.id}-g${k}`, days: it.event_days, ...p, status: 'registered' }));
      }
      const total = items.reduce((s, it) => s + it.line_total, 0);
      tables.invoice_items.push(...items);
      tables.invoices.push({ id, invoice_no: `INV-2026-90${String(tables.invoices.length + 1).padStart(2, '0')}`, store_id: a.p_store_id,
        customer_id: a.p_customer_id, status: 'unpaid', subtotal: total, discount_total: 0, manual_discount: 0, total_amount: total,
        paid_amount: 0, created_at: new Date().toISOString(), business_date: a.p_header.business_date, created_by: 'u-owner', edit_count: 0, ...common });
      return id;
    }
    case 'correct_invoice': return { success: true };
    default: return [];
  }
}

function query(table: string) {
  let rows = [...(tables[table] ?? [])];
  let one = false;
  const q: any = new Proxy({}, {
    get(_, key) {
      if (key === 'then') return (ok: any, bad: any) => Promise.resolve({ data: one ? (rows[0] ?? null) : rows, error: null, count: rows.length }).then(ok, bad);
      return (...args: any[]) => {
        if (key === 'eq') rows = rows.filter(r => r[args[0]] === args[1]);
        if (key === 'in') rows = rows.filter(r => args[1].includes(r[args[0]]));
        if (key === 'single' || key === 'maybeSingle') one = true;
        return q;
      };
    },
  });
  return q;
}

export const supabase: any = {
  from: (table: string) => query(table),
  rpc(name: string, args: any) {
    (window as any).__calls.push({ name, args });
    const no = refused(name, args);
    // Without 571 here: the customer picker reads the table.
    const absent = name === 'customer_picker' ? { code: 'PGRST202', message: `unknown rpc ${name}` } : null;
    const data = no ? null : rpcData(name, args);
    const q: any = new Proxy({}, {
      get(_, key) {
        if (key === 'then') return (ok: any, bad: any) => Promise.resolve({ data: absent ? null : data, error: absent ?? (no ? NO_ACCESS : null) }).then(ok, bad);
        return () => q;
      },
    });
    return q;
  },
  auth: { getSession: async () => ({ data: { session: null } }), onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
  channel: () => ({ on() { return this; }, subscribe() { return this; } }), removeChannel: () => {},
  storage: { from: () => ({ upload: async () => ({ data: null, error: null }), getPublicUrl: () => ({ data: { publicUrl: '' } }) }) },
};
