import { useCallback, useEffect, useRef, useState } from 'react';
import { supabase } from './supabase';

// The affiliate leaderboard (550). Shapes follow the database's answers:
//   affiliate_portal_leaderboard(p_month)       -> the portal's four boards for the signed-in affiliate
//   affiliate_leaderboard_staff(p_month)        -> Owner/Manager: every affiliate with figures and ranks
//   set_affiliate_leaderboard_hidden(...)       -> Owner/Manager: hide or show one account

export type BoardCategory = 'commission' | 'friends';
export type BoardPeriod = 'month' | 'lifetime';
export type BoardKey = 'commission_month' | 'commission_lifetime' | 'friends_month' | 'friends_lifetime';
export type MeStatus = 'ranked' | 'below_minimum' | 'none' | 'hidden' | 'inactive';

export interface BoardRow { rank: number; name: string; value: number | null; me: boolean }
export interface BoardMe { rank: number | null; value: number; status: MeStatus; needed: number | null }
export interface Board { ranked: number; top: BoardRow[]; me: BoardMe }
export interface LeaderboardMinimum { commission: number; friends: number }
export interface PortalLeaderboard {
  month: string;
  months: string[];
  minimum: LeaderboardMinimum;
  viewer: { can_view: boolean; verified: boolean; short_name: string | null };
  boards: Partial<Record<BoardKey, Board>>;
}

export interface StaffLeaderboardRow {
  customer_id: string; full_name: string; short_name: string;
  has_login: boolean; verified: boolean; active: boolean; hidden: boolean; hidden_reason: string | null;
  commission_month: number; commission_lifetime: number; friends_month: number; friends_lifetime: number;
  rank: Record<BoardKey, number | null>;
}
export interface StaffLeaderboard {
  month: string; months: string[]; minimum: LeaderboardMinimum; affiliates: StaffLeaderboardRow[];
}

export const boardKey = (c: BoardCategory, p: BoardPeriod): BoardKey => `${c}_${p}` as BoardKey;

/** "2026-12" -> "December 2026". */
export function monthLabel(ym: string): string {
  const [y, m] = ym.split('-').map(Number);
  const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return names[(m || 1) - 1] ? `${names[m - 1]} ${y}` : ym;
}

export const moneyAmount = (n: number | null | undefined) => `S$${Number(n ?? 0).toFixed(2)}`;

/** "S$1,234.50": two decimals and thousands separators (the page's figures). */
export const moneyGrouped = (n: number | null | undefined) =>
  `S$${Number(n ?? 0).toLocaleString('en-SG', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

/** 1 -> "1st", 2 -> "2nd", 11 -> "11th", 23 -> "23rd". */
export function ordinal(n: number): string {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return n + (s[(v - 20) % 10] || s[v] || s[0]);
}

export const friendsText = (n: number | null | undefined) => `${Number(n ?? 0)} ${Number(n) === 1 ? 'friend' : 'friends'}`;

/** "Testing A." -> "TA" (first letters of the first two words). */
export function initialsOf(name: string): string {
  return name.split(/\s+/).map(w => w.replace(/[^A-Za-z]/g, '')).filter(Boolean).map(w => w.charAt(0)).join('').slice(0, 2).toUpperCase() || '?';
}

/** "2026-12" -> "December". */
export const monthName = (ym: string) => monthLabel(ym).split(' ')[0];

// The rule line under the controls, per board.
export function ruleLine(c: BoardCategory, p: BoardPeriod, min: LeaderboardMinimum): string {
  if (p === 'lifetime') return c === 'commission' ? 'Everyone with commission is ranked.' : 'Everyone with a friend counted is ranked.';
  return c === 'commission'
    ? `Monthly board: S$${min.commission} or more commission that month to appear.`
    : `Monthly board: ${min.friends} or more friends that month to appear. A friend counts in the month of their first visit.`;
}
export const VERIFIED_RULE = 'Only affiliates with a verified email are ranked.';

// What the viewer's own status card says.
export function statusMessage(c: BoardCategory, p: BoardPeriod, me: BoardMe): string {
  const when = p === 'month' ? ' this month' : '';
  switch (me.status) {
    case 'ranked': return `You're #${me.rank ?? ''}${p === 'month' ? ' this month' : ''}`;
    case 'below_minimum': {
      const n = Number(me.needed ?? 0);
      return c === 'commission'
        ? `${moneyAmount(n)} more commission${when} to join the board`
        : `${n} more friend${n === 1 ? '' : 's'}${when} to join the board`;
    }
    case 'hidden': return "Your account isn't shown on the leaderboard.";
    case 'inactive': return "Your affiliate account isn't active, so it isn't ranked.";
    default: return c === 'commission' ? `No commission yet${when}` : `No friends counted yet${when}`;
  }
}

// Staff table: what to say when an affiliate has no rank on the chosen board.
export function staffRankNote(a: StaffLeaderboardRow, key: BoardKey, min: LeaderboardMinimum): string | null {
  if (a.rank?.[key] != null) return null;
  if (!a.has_login) return 'No portal login';
  if (!a.verified) return 'Email not verified';
  if (!a.active) return 'Not active';
  if (a.hidden) return 'Hidden';
  const v = a[key] ?? 0;
  if (v <= 0) return 'Nothing yet';
  const floor = key === 'commission_month' ? min.commission : key === 'friends_month' ? min.friends : 0;
  return v < floor ? 'Below minimum' : 'Nothing yet';
}

// The portal's portalRpc takes no arguments, so these calls carry their own.
async function call<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw new Error(error.message);
  return data as T;
}
export const fetchPortalLeaderboard = (month: string | null) =>
  call<PortalLeaderboard>('affiliate_portal_leaderboard', { p_month: month });
export const fetchStaffLeaderboard = (month: string | null) =>
  call<StaffLeaderboard>('affiliate_leaderboard_staff', { p_month: month });
export const setAffiliateHidden = (customerId: string, hidden: boolean, reason: string | null) =>
  call<{ customer_id: string; hidden: boolean }>('set_affiliate_leaderboard_hidden',
    { p_customer_id: customerId, p_hidden: hidden, p_reason: reason });

/** One leaderboard read for a month (null: the current one); an answer to an earlier read is dropped. */
export function useLeaderboard<T extends { month: string }>(fetcher: (m: string | null) => Promise<T>, month: string | null) {
  const [data, setData] = useState<T | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [tick, setTick] = useState(0);
  const ticket = useRef(0);
  useEffect(() => {
    const mine = ++ticket.current;
    setErr(null);
    fetcher(month)
      .then(d => { if (mine === ticket.current) setData(d); })
      .catch((e: unknown) => { if (mine === ticket.current) setErr(e instanceof Error ? e.message : String(e)); });
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [month, tick]);
  const retry = useCallback(() => { setData(null); setTick(t => t + 1); }, []);
  return { data, err, retry };
}
