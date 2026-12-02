import React, { useState } from 'react';
import { RefreshCw } from 'lucide-react';
import { ReasonModal } from './ui';
import {
  BoardCategory, BoardPeriod, StaffLeaderboard, StaffLeaderboardRow, boardKey, fetchStaffLeaderboard, monthLabel,
  moneyAmount, ruleLine, setAffiliateHidden, staffRankNote, useLeaderboard, VERIFIED_RULE,
} from '../lib/affiliateLeaderboard';

// Owner/Manager only (AffiliatesPage renders it for them; the database refuses anyone else).
const th: React.CSSProperties = { textAlign: 'left' };

const AffiliateLeaderboardPanel: React.FC = () => {
  const [category, setCategory] = useState<BoardCategory>('commission');
  const [period, setPeriod] = useState<BoardPeriod>('month');
  const [month, setMonth] = useState<string | null>(null);
  const [hideFor, setHideFor] = useState<StaffLeaderboardRow | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const { data, err, retry } = useLeaderboard<StaffLeaderboard>(fetchStaffLeaderboard, month);
  const key = boardKey(category, period);

  const rows = [...(data?.affiliates ?? [])].sort((a, b) => {
    const ra = a.rank?.[key], rb = b.rank?.[key];
    if (ra != null && rb != null) return ra - rb;
    if (ra != null) return -1;
    if (rb != null) return 1;
    return (b[key] ?? 0) - (a[key] ?? 0) || a.full_name.localeCompare(b.full_name);
  });
  const figure = (a: StaffLeaderboardRow) => (category === 'commission' ? moneyAmount(a[key]) : String(a[key] ?? 0));

  const save = async (reason: string): Promise<string | null> => {
    if (!hideFor) return null;
    try {
      await setAffiliateHidden(hideFor.customer_id, !hideFor.hidden, reason || null);
      setNotice(hideFor.hidden ? `${hideFor.full_name} is shown on the leaderboard again.` : `${hideFor.full_name} is hidden from the leaderboard.`);
      retry();
      return null;
    } catch (e) { return e instanceof Error ? e.message : String(e); }
  };

  return (
    <div className="card" data-leaderboard-panel style={{ padding: 16, marginBottom: 16 }}>
      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'center', marginBottom: 10 }}>
        <select className="input" aria-label="Board" style={{ width: 'auto' }} value={category} onChange={e => setCategory(e.target.value as BoardCategory)}>
          <option value="commission">Commission</option><option value="friends">Friends invited</option>
        </select>
        <select className="input" aria-label="Period" style={{ width: 'auto' }} value={period} onChange={e => setPeriod(e.target.value as BoardPeriod)}>
          <option value="month">Monthly</option><option value="lifetime">Lifetime</option>
        </select>
        {period === 'month' && data && (
          <select className="input" aria-label="Month" style={{ width: 'auto' }} value={data.month} onChange={e => setMonth(e.target.value)}>
            {(data.months ?? [data.month]).map(m => <option key={m} value={m}>{monthLabel(m)}</option>)}
          </select>
        )}
        <button className="btn btn-secondary btn-sm" onClick={retry} style={{ gap: 6 }}><RefreshCw size={14} /> Refresh</button>
      </div>
      {data && <p style={{ fontSize: 13, color: 'var(--text-secondary)', marginBottom: 10 }}>{ruleLine(category, period, data.minimum)} {VERIFIED_RULE} Hide an account to keep it off all four boards.</p>}
      {notice && <p role="status" style={{ fontSize: 13, color: 'var(--success)', marginBottom: 10 }}>{notice}</p>}
      {err ? <p role="alert" style={{ color: 'var(--danger)', fontSize: 13.5 }}>The leaderboard could not be loaded: {err} <button className="btn btn-secondary btn-sm" onClick={retry}>Try again</button></p>
        : !data ? <p style={{ color: 'var(--text-muted)' }}>Loading…</p>
        : rows.length === 0 ? <p style={{ color: 'var(--text-muted)' }}>No affiliates yet.</p> : (
        <div style={{ overflow: 'auto' }}>
          <table className="table" style={{ width: '100%' }}>
            <thead><tr><th style={th}>Name</th><th style={th}>{category === 'commission' ? 'Commission' : 'Friends'}</th><th style={th}>Rank</th><th></th></tr></thead>
            <tbody>
              {rows.map(a => {
                const rank = a.rank?.[key];
                const note = staffRankNote(a, key, data.minimum);
                return (
                  <tr key={a.customer_id} data-hidden={a.hidden ? 'true' : undefined}>
                    <td>{a.full_name}{a.hidden && a.hidden_reason ? <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>Hidden: {a.hidden_reason}</div> : null}</td>
                    <td>{figure(a)}</td>
                    <td>{rank != null ? `#${rank}` : <span style={{ color: 'var(--text-muted)' }}>{note}</span>}</td>
                    <td style={{ textAlign: 'right' }}>
                      <button className="btn btn-secondary btn-sm" onClick={() => setHideFor(a)}>{a.hidden ? 'Show' : 'Hide'}</button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {hideFor && (
        <ReasonModal title={hideFor.hidden ? `Show ${hideFor.full_name} on the leaderboard?` : `Hide ${hideFor.full_name} from the leaderboard?`}
          label="Reason (optional)" placeholder="Why?" required={false} confirmLabel={hideFor.hidden ? 'Show' : 'Hide'}
          onSubmitAsync={save} onClose={() => setHideFor(null)} />
      )}
    </div>
  );
};

export default AffiliateLeaderboardPanel;
