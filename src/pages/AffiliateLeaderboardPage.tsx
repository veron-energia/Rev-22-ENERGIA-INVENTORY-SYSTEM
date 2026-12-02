import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import { CalendarDays, CheckCircle2, Coins, Lock, MailCheck, Trophy, TrendingUp, UserPlus } from 'lucide-react';
import AffiliateLayout from '../components/AffiliateLayout';
import { PortalError } from '../components/AffiliateResponsive';
import {
  Board, BoardCategory, BoardPeriod, BoardRow, LeaderboardMinimum, PortalLeaderboard,
  boardKey, fetchPortalLeaderboard, friendsText, initialsOf, monthLabel, monthName, moneyGrouped, ordinal, useLeaderboard,
} from '../lib/affiliateLeaderboard';

// Medal colours stay literal, as in the approved design.
const MEDALS = [
  { bg: '#fef3c7', ink: '#92400e', ring: '#f3d27a' },
  { bg: '#eef1f4', ink: '#334155', ring: '#cbd5e1' },
  { bg: '#fbe8dc', ink: '#9a3412', ring: '#f1c4a5' },
];

const CSS = `
.lb { max-width: 1040px; margin: 0 auto; display: flex; flex-direction: column; gap: 20px; }
.lb * { box-sizing: border-box; }
.lb h1, .lb h2 { margin: 0; font-family: var(--font-display); }
.lb-card { background: var(--surface); border: 1px solid var(--border); border-radius: 16px; box-shadow: 0 1px 2px rgba(16,24,20,0.04); }
.lb-head { display: flex; flex-wrap: wrap; align-items: flex-end; justify-content: space-between; gap: 16px; }
.lb-kicker { margin: 0 0 4px; font-size: 12px; font-weight: 600; letter-spacing: 0.06em; text-transform: uppercase; color: var(--primary); }
.lb-title { font-size: 30px; line-height: 1.15; font-weight: 700; letter-spacing: -0.02em; }
.lb-lede { margin: 6px 0 0; font-size: 14.5px; line-height: 1.5; color: var(--text-secondary); max-width: 560px; }
.lb-month { display: flex; flex-direction: column; gap: 4px; min-width: 200px; }
.lb-month label { font-size: 13px; font-weight: 600; color: var(--text-secondary); }
.lb-month select { min-height: 44px; padding: 0 10px; border: 1px solid #d5d9d3; border-radius: 10px; background: var(--surface); font-family: inherit; font-size: 15px; color: var(--text); max-width: 100%; }
.lb-controls { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; }
.lb-seg { display: flex; padding: 4px; gap: 4px; background: #e9ece7; border-radius: 12px; }
.lb-seg button { flex: 1 1 0; display: inline-flex; align-items: center; justify-content: center; gap: 7px; min-height: 44px; padding: 0 14px; white-space: nowrap; border: 0; border-radius: 9px; background: transparent; color: var(--text-secondary); font-family: inherit; font-size: 14px; font-weight: 600; cursor: pointer; }
.lb-seg button[aria-pressed="true"] { background: var(--surface); color: var(--primary); box-shadow: 0 1px 2px rgba(16,24,20,0.10), 0 0 0 1px var(--border); }
.lb-seg button:focus-visible, .lb-btn:focus-visible, .lb-month select:focus-visible { outline: 2px solid var(--primary); outline-offset: 2px; }
.lb-you { padding: 22px 26px; display: flex; flex-wrap: wrap; align-items: center; gap: 20px 36px; }
.lb-you > div { min-width: 0; }
.lb-badge { width: 72px; height: 72px; border-radius: 50%; background: var(--primary); color: #fff; display: flex; align-items: center; justify-content: center; font-family: var(--font-display); font-size: 26px; font-weight: 700; flex: none; }
.lb-eyebrow { font-size: 12px; font-weight: 600; letter-spacing: 0.05em; text-transform: uppercase; color: var(--text-secondary); }
.lb-big { font-family: var(--font-display); font-weight: 700; }
.lb-sub { margin: 2px 0 0; font-size: 14px; color: var(--text-secondary); }
.lb-chip { display: inline-flex; align-items: center; gap: 6px; padding: 5px 12px; border-radius: 999px; background: var(--success-light); color: #15803d; font-size: 13px; font-weight: 600; }
.lb-progress { height: 10px; border-radius: 999px; background: #e9ece7; overflow: hidden; }
.lb-progress > div { height: 100%; border-radius: 999px; background: var(--primary); }
.lb-btn { min-height: 48px; display: inline-flex; align-items: center; justify-content: center; gap: 8px; padding: 0 20px; border: 1px solid #d5d9d3; border-radius: 12px; background: var(--surface); color: var(--text); font-family: inherit; font-size: 15px; font-weight: 600; cursor: pointer; }
.lb-section-head { display: flex; flex-wrap: wrap; align-items: baseline; justify-content: space-between; gap: 6px 16px; }
.lb-h2 { font-size: 20px; font-weight: 700; }
.lb-muted { margin: 0; font-size: 14px; color: var(--text-secondary); }
.lb-podium { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; align-items: end; }
.lb-pod { padding: 24px 16px 22px; display: flex; flex-direction: column; align-items: center; gap: 10px; text-align: center; min-width: 0; }
.lb-pod[data-first="true"] { padding-top: 44px; }
.lb-pill { display: inline-flex; align-items: center; gap: 6px; padding: 4px 12px; border-radius: 999px; font-size: 13px; font-weight: 700; }
.lb-av { border-radius: 50%; display: flex; align-items: center; justify-content: center; font-weight: 700; flex: none; background: var(--primary-light); color: var(--primary); }
.lb-av[data-me="true"] { background: var(--primary); color: #fff; }
.lb-pod .lb-av { width: 60px; height: 60px; font-size: 20px; }
.lb-pod-name { display: inline-flex; align-items: center; gap: 8px; max-width: 100%; min-width: 0; }
.lb-pod-name span:first-child { font-weight: 600; font-size: 16px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
.lb-you-pill { flex: none; padding: 2px 8px; border-radius: 999px; background: var(--primary); color: #fff; font-size: 11.5px; font-weight: 700; letter-spacing: 0.04em; text-transform: uppercase; }
.lb-pod-val { font-family: var(--font-display); font-size: 22px; font-weight: 700; }
.lb-private { display: inline-flex; align-items: center; gap: 6px; font-size: 13.5px; color: var(--text-secondary); white-space: nowrap; }
.lb-private-short { display: none; }
.lb-table { width: 100%; border-collapse: collapse; table-layout: fixed; }
.lb-table th { padding: 10px 24px; background: var(--surface-2); font-size: 12px; font-weight: 600; letter-spacing: 0.05em; text-transform: uppercase; color: var(--text-secondary); text-align: left; }
.lb-table td { padding: 0 24px; height: 60px; border-top: 1px solid #eef0ec; font-size: 15px; }
.lb-table .c-rank { width: 72px; }
.lb-table .c-val { width: 160px; text-align: right; }
.lb-table td.c-rank { font-family: var(--font-display); font-weight: 700; font-size: 16px; color: var(--text-secondary); }
.lb-table td.c-val { font-weight: 600; }
.lb-table tr[data-me="true"] td { background: var(--primary-light); }
.lb-table tr[data-me="true"] td.c-name .nm { font-weight: 700; }
.lb-who { display: flex; align-items: center; gap: 12px; min-width: 0; }
.lb-who .lb-av { width: 36px; height: 36px; font-size: 13px; }
.lb-who .nm { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 500; min-width: 0; }
.lb-note { margin: 0; display: flex; align-items: center; gap: 8px; padding: 14px 24px; border-top: 1px solid #eef0ec; background: #fafbf9; font-size: 13.5px; color: var(--text-secondary); }
.lb-how { padding: 22px 26px; }
.lb-how-grid { display: flex; flex-wrap: wrap; gap: 20px 32px; }
.lb-how-item { flex: 1 1 280px; min-width: 0; display: flex; gap: 14px; }
.lb-how-ico { width: 40px; height: 40px; border-radius: 12px; background: var(--primary-light); color: var(--primary); display: flex; align-items: center; justify-content: center; flex: none; }
.lb-how-item p { margin: 0; }
.lb-how-item p + p { margin-top: 4px; font-size: 14px; line-height: 1.5; color: var(--text-secondary); }
@media (max-width: 640px) {
  .lb { gap: 14px; }
  .lb-title { font-size: 28px; }
  .lb-month { width: 100%; }
  .lb-seg { width: 100%; }
  .lb-controls { flex-direction: column; align-items: stretch; }
  .lb-seg button { padding: 0 8px; font-size: 13.5px; }
  .lb-you { padding: 18px; gap: 16px; }
  .lb-badge { width: 60px; height: 60px; font-size: 22px; }
  .lb-podium { gap: 8px; }
  .lb-pod { padding: 18px 6px 14px; gap: 7px; border-radius: 14px; }
  .lb-pod[data-first="true"] { padding-top: 32px; }
  .lb-pill { padding: 3px 9px; font-size: 12px; }
  .lb-pod .lb-av { width: 44px; height: 44px; font-size: 15px; }
  .lb-pod-name { flex-direction: column; gap: 4px; }
  .lb-pod-name span:first-child { font-size: 13.5px; max-width: 100%; }
  .lb-pod-val { font-size: 15px; }
  .lb-private { font-size: 12px; gap: 4px; }
  .lb-private-long { display: none; }
  .lb-private-short { display: inline; }
  .lb-table th { padding: 8px 12px; font-size: 11px; letter-spacing: 0.02em; }
  .lb-table td { padding: 0 12px; height: 56px; font-size: 14.5px; }
  .lb-table .c-rank { width: 48px; }
  .lb-table .c-val { width: 106px; }
  .lb-who { gap: 8px; }
  .lb-who .lb-av { width: 30px; height: 30px; font-size: 12px; }
  .lb-note { padding: 12px 14px; }
  .lb-how { padding: 18px; }
}
`;

const Avatar: React.FC<{ name: string; me: boolean; ring?: string }> = ({ name, me, ring }) => (
  <span className="lb-av" data-me={me ? 'true' : undefined} aria-hidden="true"
    style={ring ? { boxShadow: `0 0 0 3px ${ring}` } : undefined}>{initialsOf(name)}</span>
);

const YouPill: React.FC = () => <span className="lb-you-pill">You</span>;

const Segmented: React.FC<{ label: string; options: [string, string, React.ReactNode?][]; value: string; onChange: (v: string) => void }> = ({ label, options, value, onChange }) => (
  <div className="lb-seg" role="group" aria-label={label}>
    {options.map(([v, text, icon]) => (
      <button key={v} type="button" aria-pressed={value === v} onClick={() => onChange(v)}>{icon}{text}</button>
    ))}
  </div>
);

function minimumRule(category: BoardCategory, period: BoardPeriod, min: LeaderboardMinimum): string {
  if (period === 'lifetime') return 'No minimum on the lifetime board';
  return category === 'commission' ? `Monthly minimum: S$${min.commission} commission` : `Monthly minimum: ${min.friends} friends`;
}

// The viewer's own card.
const Position: React.FC<{ board: Board; category: BoardCategory; period: BoardPeriod; monthText: string; min: LeaderboardMinimum }> = ({ board, category, period, monthText, min }) => {
  const me = board.me;
  const money = category === 'commission';
  const monthly = period === 'month';
  const top = board.top ?? [];

  if (me.status === 'ranked' && me.rank != null) {
    const sameRank = top.filter(r => r.rank === me.rank).length - 1;
    const inTop = top.some(r => r.me);
    const tie = inTop && sameRank > 0
      ? `Tied with ${sameRank} other affiliate${sameRank === 1 ? '' : 's'}`
      : (monthly ? 'Counts start again on the 1st' : 'All your months added up');
    const caption = money ? (monthly ? 'Your commission this month' : 'Your commission, all time') : (monthly ? 'Friends counted this month' : 'Friends counted, all time');
    return (
      <section className="lb-card lb-you portal-break" data-status="ranked" aria-labelledby="lb-you">
        <div style={{ display: 'flex', alignItems: 'center', gap: 16, flex: '1 1 280px' }}>
          <div className="lb-badge" aria-hidden="true">#{me.rank}</div>
          <div>
            <h2 id="lb-you" className="lb-eyebrow" style={{ fontFamily: 'inherit' }}>Your position · {monthly ? monthText : 'All time'}</h2>
            <p className="lb-big" style={{ margin: '4px 0 0', fontSize: 22 }}>{ordinal(me.rank)} of {board.ranked} ranked</p>
            <p className="lb-sub">{tie}</p>
          </div>
        </div>
        <div style={{ flex: '1 1 200px' }}>
          <p className="lb-eyebrow" style={{ margin: 0 }}>{caption}</p>
          <p className="lb-big" style={{ margin: '6px 0 0', fontSize: 28 }}>{money ? moneyGrouped(me.value) : friendsText(me.value)}</p>
        </div>
        <div style={{ flex: '1 1 220px', display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: 8 }}>
          <span className="lb-chip"><CheckCircle2 size={16} aria-hidden="true" />On the board</span>
          <p className="lb-muted">{board.ranked} affiliates on this board</p>
          <p className="lb-muted">{minimumRule(category, period, min)}</p>
        </div>
      </section>
    );
  }

  if (monthly && (me.status === 'below_minimum' || me.status === 'none')) {
    const target = money ? min.commission : min.friends;
    const value = Number(me.value ?? 0);
    const left = me.needed != null ? Number(me.needed) : Math.max(0, target - value);
    const pct = target > 0 ? Math.max(0, Math.min(100, (value / target) * 100)) : 0;
    const caption = money ? 'Your commission this month' : 'Friends counted this month';
    const of = money ? `of ${moneyGrouped(target)}` : `of ${target} friends`;
    const more = money ? `${moneyGrouped(left)} more` : `${left} more friend${left === 1 ? '' : 's'}`;
    return (
      <section className="lb-card portal-break" data-status={me.status} aria-labelledby="lb-you" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h2 id="lb-you" className="lb-eyebrow" style={{ fontFamily: 'inherit' }}>{caption}</h2>
        <p style={{ margin: 0, display: 'flex', alignItems: 'baseline', flexWrap: 'wrap', gap: '0 8px' }}>
          <span className="lb-big" style={{ fontSize: 26 }}>{money ? moneyGrouped(value) : friendsText(value)}</span>
          <span className="lb-muted">{of}</span>
        </p>
        <div className="lb-progress" role="progressbar" aria-label={`${caption} toward the minimum`} aria-valuemin={0} aria-valuemax={target}
          aria-valuenow={Math.max(0, Math.min(target, value))}><div style={{ width: `${pct}%` }} /></div>
        <p className="lb-muted"><strong style={{ color: 'var(--text)' }}>{more}</strong> this month to join the board.</p>
      </section>
    );
  }

  const message = me.status === 'hidden' ? "Your account isn't shown on the leaderboard."
    : me.status === 'inactive' ? "Your affiliate account isn't active, so it isn't ranked."
    : money ? 'No commission yet' : 'No friends counted yet';
  return (
    <section className="lb-card portal-break" data-status={me.status} aria-labelledby="lb-you" style={{ padding: 18 }}>
      <h2 id="lb-you" className="lb-eyebrow" style={{ fontFamily: 'inherit' }}>Your position · {monthly ? monthText : 'All time'}</h2>
      <p className="lb-big" style={{ margin: '6px 0 0', fontSize: 20 }}>{message}</p>
    </section>
  );
};

const Podium: React.FC<{ rows: BoardRow[]; money: boolean; title: string }> = ({ rows, money, title }) => {
  // Layout 2nd | 1st | 3rd; with fewer rows, what there is.
  const order = [1, 0, 2].filter(i => i < rows.length);
  return (
    <section aria-labelledby="lb-top" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
      <div className="lb-section-head">
        <h2 id="lb-top" className="lb-h2">Top three</h2>
        <p className="lb-muted">{title}</p>
      </div>
      <div className="lb-podium" data-podium>
        {order.map(i => {
          const r = rows[i];
          const m = MEDALS[Math.min(r.rank, 3) - 1] ?? MEDALS[2];
          const showValue = !money || (r.me && r.value != null);
          return (
            <div key={i} className="lb-card lb-pod" data-first={i === 0 ? 'true' : undefined} data-me={r.me ? 'true' : undefined} data-rank={r.rank}>
              <span className="lb-pill" style={{ background: m.bg, color: m.ink }}><Trophy size={14} aria-hidden="true" />{ordinal(r.rank)}</span>
              <Avatar name={r.name} me={r.me} ring={m.ring} />
              <span className="lb-pod-name"><span>{r.name}</span>{r.me && <YouPill />}</span>
              {showValue && <span className="lb-pod-val">{money ? moneyGrouped(r.value) : friendsText(r.value)}</span>}
              {money && !showValue && <span className="lb-private"><Lock size={14} aria-hidden="true" /><span className="lb-private-long">Amount private</span><span className="lb-private-short">Private</span></span>}
            </div>
          );
        })}
      </div>
    </section>
  );
};

const Rankings: React.FC<{ board: Board; money: boolean; meName: string | null }> = ({ board, money, meName }) => {
  const top = board.top ?? [];
  const rest = top.slice(3);
  const mine = board.me;
  const outside = !top.some(r => r.me) && mine.status === 'ranked' && mine.rank != null;
  if (rest.length === 0 && !outside) return null;
  const fig = (r: BoardRow) => (money ? (r.me && r.value != null ? moneyGrouped(r.value) : '') : String(r.value ?? ''));
  const rowEl = (r: BoardRow, key: string) => (
    <tr key={key} data-me={r.me ? 'true' : undefined}>
      <td className="c-rank">#{r.rank}</td>
      <td className="c-name"><span className="lb-who"><Avatar name={r.name} me={r.me} /><span className="nm">{r.name}</span>{r.me && <YouPill />}</span></td>
      <td className="c-val">{fig(r)}</td>
    </tr>
  );
  return (
    <section className="lb-card" aria-labelledby="lb-all" style={{ overflow: 'hidden' }}>
      <div className="lb-section-head" style={{ padding: '16px 24px' }}>
        <h2 id="lb-all" className="lb-h2">Rankings</h2>
        <p className="lb-muted">{board.ranked} affiliates on this board</p>
      </div>
      <table className="lb-table">
        <thead><tr><th className="c-rank" scope="col">Rank</th><th scope="col">Affiliate</th><th className="c-val" scope="col" style={{ textAlign: 'right' }}>{money ? 'Your commission' : 'Friends'}</th></tr></thead>
        <tbody>
          {rest.map((r, i) => rowEl(r, `t${i}`))}
          {outside && (
            <>
              <tr aria-hidden="true"><td colSpan={3} style={{ textAlign: 'center', height: 28, color: 'var(--text-secondary)' }}>⋮</td></tr>
              {rowEl({ rank: mine.rank as number, name: meName || 'You', value: mine.value, me: true }, 'me')}
            </>
          )}
        </tbody>
      </table>
      {money && <p className="lb-note"><Lock size={16} aria-hidden="true" style={{ flex: 'none' }} />Other affiliates' commission is private. You only see your own amount.</p>}
    </section>
  );
};

const How: React.FC<{ min: LeaderboardMinimum }> = ({ min }) => {
  const items: [React.ReactNode, string, string][] = [
    [<CalendarDays size={20} aria-hidden="true" />, 'Monthly boards', `Join a month's board with S$${min.commission} or more commission, or ${min.friends} or more friends, in that month. Counts start again on the 1st.`],
    [<TrendingUp size={20} aria-hidden="true" />, 'Lifetime boards', 'Everyone with commission, or with a friend counted, is ranked. No minimum.'],
    [<UserPlus size={20} aria-hidden="true" />, 'When a friend counts', 'A friend you invited counts in the month of their first visit to Energia.'],
    [<Coins size={20} aria-hidden="true" />, 'What counts as commission', 'Your Tier 1 and Tier 2 commission, the same figures as your Earnings page.'],
    [<MailCheck size={20} aria-hidden="true" />, 'Verified email', 'Only affiliates who have verified their email are ranked.'],
    [<Lock size={20} aria-hidden="true" />, 'Private earnings', "You see other affiliates' ranks and friends counted, never their commission."],
  ];
  return (
    <section className="lb-card lb-how" aria-labelledby="lb-how">
      <h2 id="lb-how" className="lb-h2" style={{ marginBottom: 16 }}>How the leaderboard works</h2>
      <div className="lb-how-grid">
        {items.map(([icon, title, body]) => (
          <div key={title} className="lb-how-item">
            <span className="lb-how-ico">{icon}</span>
            <div><p style={{ fontWeight: 600, fontSize: 15 }}>{title}</p><p>{body}</p></div>
          </div>
        ))}
      </div>
    </section>
  );
};

const AffiliateLeaderboardPage: React.FC = () => {
  const [category, setCategory] = useState<BoardCategory>('commission');
  const [period, setPeriod] = useState<BoardPeriod>('month');
  const [month, setMonth] = useState<string | null>(null);
  const { data, err, retry } = useLeaderboard<PortalLeaderboard>(fetchPortalLeaderboard, month);

  const board = data?.boards?.[boardKey(category, period)];
  const money = category === 'commission';
  const monthly = period === 'month';
  const canView = !!data?.viewer?.can_view;
  const monthText = data ? monthLabel(data.month) : '';
  const min = data?.minimum ?? { commission: 300, friends: 3 };
  const top = board?.top ?? [];
  const empty = !!board && top.length === 0;
  const boardTitle = `${money ? 'Commission' : 'Friends invited'} · ${monthly ? monthText : 'Lifetime'}`;

  return (
    <AffiliateLayout>
      <style>{CSS}</style>
      <div className="lb">
        <header className="lb-head">
          <div style={{ minWidth: 0 }}>
            <p className="lb-kicker">Affiliate rankings</p>
            <h1 className="lb-title">Leaderboard</h1>
            <p className="lb-lede">See how you rank among Energia affiliates on commission and on friends invited.</p>
          </div>
          {canView && monthly && data && (
            <div className="lb-month">
              <label htmlFor="lb-month">Month</label>
              <select id="lb-month" value={data.month} onChange={e => setMonth(e.target.value)}>
                {(data.months ?? [data.month]).map(m => <option key={m} value={m}>{monthLabel(m)}</option>)}
              </select>
            </div>
          )}
        </header>

        {err ? <PortalError message={err} onRetry={retry} /> : !data ? <p style={{ color: 'var(--text-secondary)' }}>Loading…</p> : !canView ? (
          <div className="lb-card portal-break" data-leaderboard-locked style={{ padding: 20, display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: 12 }}>
            <p style={{ margin: 0, fontSize: 15 }}>Verify your email to see the leaderboard and join it.</p>
            <Link to="/affiliate/account" className="btn btn-primary" style={{ minHeight: 44, display: 'inline-flex', alignItems: 'center' }}>Go to Account</Link>
          </div>
        ) : (
          <>
            <div className="lb-controls">
              <Segmented label="Board" value={category} onChange={v => setCategory(v as BoardCategory)}
                options={[['commission', 'Commission', <Coins size={16} aria-hidden="true" />], ['friends', 'Friends invited', <UserPlus size={16} aria-hidden="true" />]]} />
              <Segmented label="Period" value={period} onChange={v => setPeriod(v as BoardPeriod)} options={[['month', 'Monthly'], ['lifetime', 'Lifetime']]} />
            </div>

            {empty && monthly && (
              <section className="lb-card" aria-labelledby="lb-open" data-empty style={{ padding: '22px 20px', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, textAlign: 'center' }}>
                <span style={{ width: 56, height: 56, borderRadius: '50%', background: '#fef3c7', color: '#92400e', display: 'flex', alignItems: 'center', justifyContent: 'center' }}><Trophy size={26} aria-hidden="true" /></span>
                <h2 id="lb-open" className="lb-h2" style={{ lineHeight: 1.3 }}>{monthName(data.month)}'s board is just getting started</h2>
                <p className="lb-muted portal-break" style={{ fontSize: 14.5, lineHeight: 1.5, maxWidth: 460 }}>
                  {money ? `Nobody has reached S$${min.commission} commission this month yet.` : `Nobody has ${min.friends} friends counted this month yet.`} The first affiliate to get there takes the top spot.
                </p>
              </section>
            )}

            {board && <Position board={board} category={category} period={period} monthText={monthText} min={min} />}

            {empty && monthly && (
              <>
                <button type="button" className="lb-btn" onClick={() => setPeriod('lifetime')}><Trophy size={18} aria-hidden="true" />See the lifetime board</button>
                <p className="lb-muted" style={{ textAlign: 'center', fontSize: 13 }}>Monthly counts start again on the 1st of each month.</p>
              </>
            )}
            {empty && !monthly && (
              <p className="lb-card lb-muted" style={{ padding: 20, textAlign: 'center' }}>No one is on this board yet.</p>
            )}

            {board && top.length > 0 && <Podium rows={top.slice(0, 3)} money={money} title={boardTitle} />}
            {board && top.length > 0 && <Rankings board={board} money={money} meName={data.viewer?.short_name ?? null} />}

            <How min={min} />
          </>
        )}
      </div>
    </AffiliateLayout>
  );
};

export default AffiliateLeaderboardPage;
