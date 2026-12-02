import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import AffiliateLayout from '../components/AffiliateLayout';
import { EmptyNote, PortalError } from '../components/AffiliateResponsive';
import {
  BoardCategory, BoardPeriod, Board, BoardRow, boardKey, fetchPortalLeaderboard, monthLabel, moneyAmount,
  ruleLine, statusMessage, useLeaderboard, VERIFIED_RULE, PortalLeaderboard,
} from '../lib/affiliateLeaderboard';

const seg: React.CSSProperties = { minHeight: 40, flex: '1 1 0' };

const Segment: React.FC<{ label: string; options: [string, string][]; value: string; onChange: (v: string) => void }> = ({ label, options, value, onChange }) => (
  <div role="tablist" aria-label={label} style={{ display: 'flex', gap: 6, marginBottom: 10 }}>
    {options.map(([v, text]) => (
      <button key={v} type="button" role="tab" aria-selected={value === v}
        className={`btn btn-sm ${value === v ? 'btn-primary' : 'btn-secondary'}`} style={seg} onClick={() => onChange(v)}>{text}</button>
    ))}
  </div>
);

const cell: React.CSSProperties = { padding: '9px 10px', textAlign: 'left', fontSize: 13.5 };

const Table: React.FC<{ board: Board; category: BoardCategory; meName: string | null }> = ({ board, category, meName }) => {
  const money = category === 'commission';
  const top = board.top ?? [];
  const meInTop = top.some(r => r.me);
  const mine = board.me;
  const outside = !meInTop && mine.status === 'ranked' && mine.rank != null;
  const showFigure = (r: BoardRow) => (money ? r.me && r.value != null : true);
  const figure = (r: BoardRow) => (money ? moneyAmount(r.value) : String(r.value ?? ''));
  const rowEl = (r: BoardRow, key: string) => (
    <tr key={key} data-me={r.me ? 'true' : undefined} style={{ background: r.me ? 'var(--primary-light, rgba(13,148,136,0.12))' : undefined, fontWeight: r.me ? 700 : 400, borderTop: '1px solid var(--border)' }}>
      <td style={{ ...cell, width: 52 }}>#{r.rank}</td>
      <td className="portal-break" style={cell}>{r.name}{r.me && r.name !== 'You' ? ' (you)' : ''}</td>
      <td style={{ ...cell, textAlign: 'right' }}>{showFigure(r) ? figure(r) : ''}</td>
    </tr>
  );
  return (
    <div className="card" style={{ padding: 0, marginBottom: 14 }}>
      <div className="portal-table-wrap">
        <table style={{ width: '100%', borderCollapse: 'collapse' }}>
          <thead>
            <tr style={{ color: 'var(--text-secondary)', fontSize: 12 }}>
              <th style={{ ...cell, whiteSpace: 'nowrap' }}>Rank</th><th style={cell}>Name</th>
              <th style={{ ...cell, textAlign: 'right', whiteSpace: 'nowrap' }}>{money ? 'Your commission' : 'Friends'}</th>
            </tr>
          </thead>
          <tbody>
            {top.map((r, i) => rowEl(r, `t${i}`))}
            {outside && (
              <>
                <tr aria-hidden="true"><td colSpan={3} style={{ ...cell, textAlign: 'center', color: 'var(--text-muted)', padding: '2px 10px' }}>⋮</td></tr>
                {rowEl({ rank: mine.rank as number, name: meName || 'You', value: mine.value, me: true }, 'me')}
              </>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
};

const AffiliateLeaderboardPage: React.FC = () => {
  const [category, setCategory] = useState<BoardCategory>('commission');
  const [period, setPeriod] = useState<BoardPeriod>('month');
  const [month, setMonth] = useState<string | null>(null);
  const { data, err, retry } = useLeaderboard<PortalLeaderboard>(fetchPortalLeaderboard, month);

  const board = data?.boards?.[boardKey(category, period)];
  return (
    <AffiliateLayout>
      <h1 style={{ fontSize: 22, fontWeight: 700, marginBottom: 4 }}>Leaderboard</h1>
      <p style={{ color: 'var(--text-secondary)', fontSize: 13.5, marginBottom: 20 }}>See how you rank among Energia affiliates.</p>
      {err ? <PortalError message={err} onRetry={retry} /> : !data ? <p style={{ color: 'var(--text-muted)' }}>Loading…</p> : !data.viewer?.can_view ? (
        <div className="card portal-break" data-leaderboard-locked style={{ padding: 16 }}>
          <p style={{ fontSize: 14, marginBottom: 10 }}>Verify your email to see the leaderboard and join it.</p>
          <Link to="/affiliate/account" className="btn btn-primary" style={{ minHeight: 44, display: 'inline-flex', alignItems: 'center' }}>Go to Account</Link>
        </div>
      ) : (
        <>
          <Segment label="Board" value={category} onChange={v => setCategory(v as BoardCategory)} options={[['commission', 'Commission'], ['friends', 'Friends invited']]} />
          <Segment label="Period" value={period} onChange={v => setPeriod(v as BoardPeriod)} options={[['month', 'Monthly'], ['lifetime', 'Lifetime']]} />
          {period === 'month' && (
            <label style={{ display: 'block', marginBottom: 10, fontSize: 13 }}>
              <span style={{ color: 'var(--text-secondary)', marginRight: 8 }}>Month</span>
              <select className="input" aria-label="Month" style={{ minHeight: 40, maxWidth: '100%' }} value={data.month}
                onChange={e => setMonth(e.target.value)}>
                {(data.months ?? [data.month]).map(m => <option key={m} value={m}>{monthLabel(m)}</option>)}
              </select>
            </label>
          )}
          <p className="portal-break" data-rule style={{ fontSize: 13, color: 'var(--text-secondary)', margin: '4px 0 2px' }}>{ruleLine(category, period, data.minimum)}</p>
          <p className="portal-break" style={{ fontSize: 13, color: 'var(--text-secondary)', margin: '0 0 14px' }}>{VERIFIED_RULE}</p>
          {board && (
            <div className="card portal-break" data-status={board.me.status} style={{ padding: 14, marginBottom: 14 }}>
              <div style={{ fontSize: 12, color: 'var(--text-secondary)', marginBottom: 2 }}>Your position</div>
              <div style={{ fontSize: 16, fontWeight: 600 }}>{statusMessage(category, period, board.me)}</div>
            </div>
          )}
          {!board || (board.top ?? []).length === 0 ? <EmptyNote>No one is on this board yet.</EmptyNote> : <Table board={board} category={category} meName={data.viewer?.short_name ?? null} />}
        </>
      )}
    </AffiliateLayout>
  );
};

export default AffiliateLeaderboardPage;
