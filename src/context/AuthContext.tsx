import React, { createContext, useContext, useEffect, useRef, useState, useCallback } from 'react';
import { Session } from '@supabase/supabase-js';
import { supabase } from '../lib/supabase';
import { Profile, UserStoreAssignment } from '../types';
import { signInErrorMessage } from '../lib/staffLogin';
import { PROFILE_COLUMNS, withContacts } from '../lib/permissions/customers';

// A logged-in Supabase Auth user resolves to EITHER a Staff member (has a
// profiles row) OR an Affiliate (has an affiliate_accounts row) — never both.
// Affiliates must never be treated as Staff.
export type ActorType = 'staff' | 'affiliate' | null;

export interface AffiliateAccount {
  id: string;
  auth_user_id: string;
  customer_id: string;
  affiliate_id: string | null;
  status: 'claimed' | 'disabled';
}

interface AuthContextValue {
  session: Session | null;
  actorType: ActorType;
  profile: Profile | null;
  affiliateAccount: AffiliateAccount | null;
  assignments: UserStoreAssignment[];
  loading: boolean;
  /**
   * A login has just signed in and its account is still being read. The
   * guards show the loader meanwhile, not "Account setup needed"
   * (ADMIN-AUTH-14). Never set for a re-read of an account already loaded.
   */
  resolving: boolean;
  error: string | null;
  signIn: (email: string, password: string) => Promise<{ error: string | null }>;
  signOut: () => Promise<void>;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | undefined>(undefined);

const UNREACHABLE = 'The server could not be reached to load your account. Check your connection and try again.';

/**
 * What is on screen already, when the new answer says the same. The account is
 * read again each time the tab comes back into view; an answer that changes
 * nothing then draws nothing again (every page reads this context).
 */
const unlessSame = <T,>(next: T) => (now: T): T => (JSON.stringify(now) === JSON.stringify(next) ? now : next);

/**
 * A part of the account that could not be read is asked for once more before
 * it counts as failed. The app used to read the account twice as it opened, so
 * one refused request was covered by the next. It reads it once now (571), and
 * the stores with it: refused, they would open the page with none, unsaid.
 */
const onceMore = async <T extends { error: unknown }>(ask: () => PromiseLike<T>): Promise<T> => {
  const answer = await ask();
  return answer.error ? ask() : answer;
};

// 539 (security audit of 17 Nov 2026, M13): a login reads only the columns
// PROFILE_COLUMNS names from the table, before and after 539 alike
// (select('*') fails once 539 is in).
const readProfile = (userId: string) => onceMore(() => supabase
  .from('profiles').select(PROFILE_COLUMNS).eq('id', userId).maybeSingle());
const readAssignments = (userId: string) => onceMore(() => supabase
  .from('user_store_assignments').select('*').eq('user_id', userId));
// RLS on affiliate_accounts limits this to the user's own row.
const readAffiliate = (userId: string) => onceMore(() => supabase
  .from('affiliate_accounts')
  .select('id, auth_user_id, customer_id, affiliate_id, status')
  .eq('auth_user_id', userId).maybeSingle());

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [session, setSession] = useState<Session | null>(null);
  const [actorType, setActorType] = useState<ActorType>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [affiliateAccount, setAffiliateAccount] = useState<AffiliateAccount | null>(null);
  const [assignments, setAssignments] = useState<UserStoreAssignment[]>([]);
  const [loading, setLoading] = useState(true);
  const [resolving, setResolving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // The login whose account (staff, affiliate or neither) is loaded now.
  const loadedFor = useRef<string | null>(null);
  // What that login was loaded as. Null when it is neither, or its profile is
  // switched off: a failed re-read then shows the error, not the old page.
  const loadedActor = useRef<'staff' | 'affiliate' | null>(null);

  const clearActor = useCallback(() => {
    setActorType(null); setProfile(null); setAffiliateAccount(null); setAssignments([]);
  }, []);

  // 437: each read of the account is numbered, and an older read never
  // overwrites what a newer one already set. A sign-up signs in and creates
  // its affiliate account moments apart: the sign-in's read (no account yet)
  // could otherwise land after the read that found the new account, and send
  // the person back to "Finishing setup".
  const resolveSeq = useRef(0);
  const appliedSeq = useRef(0);

  const resolveActor = useCallback(async (userId: string) => {
    const mine = ++resolveSeq.current;
    const stale = () => {
      if (mine < appliedSeq.current) return true;
      appliedSeq.current = mine;
      return false;
    };
    // ADMIN-AUTH-14: a re-read of an account already loaded that fails (a
    // network blip) keeps what is there. Clearing it replaced the page staff
    // were working on, an unsaved invoice included, with "Account setup
    // needed" and only Sign out. Only a staff or affiliate account is kept.
    // A login loaded as neither (onboarding not finished) or as switched off
    // shows the connection error, so the guards do not send it elsewhere.
    const known = loadedFor.current === userId && loadedActor.current !== null;

    // Staff and affiliates each need a second read. It goes out together with
    // the first, not after it (571): the affiliate's own row inside the portal
    // and for a login already known as an affiliate, the store assignments
    // everywhere else. A wrong guess costs one small read; the one needed is
    // then made below, as before.
    const asAffiliate = known ? loadedActor.current === 'affiliate'
      : window.location.pathname.startsWith('/affiliate/');

    // 1) Staff? A profiles row keyed by auth.uid(). Its login email is the
    // session's; personal phone and email are not needed here (Users & Roles
    // reads them).
    const [{ data: profileData, error: profileError }, { data: sessionData }, assigned, claimed] = await Promise.all([
      readProfile(userId),
      supabase.auth.getSession(),
      asAffiliate ? null : readAssignments(userId),
      asAffiliate ? readAffiliate(userId) : null,
    ]);
    if (stale()) return;

    // A failed lookup is not the same as "no profile". Falling through would
    // send a perfectly valid owner to the "account setup needed" dead end,
    // whose only way out is Sign out, because a network blip looks exactly
    // like an absent row once the error is dropped.
    if (profileError) {
      if (known) return;
      setError(UNREACHABLE);
      clearActor();
      loadedActor.current = null;
      return;
    }

    if (profileData) {
      if (!profileData.is_active) {
        setError('Your account has been deactivated. Contact an Owner or Manager.');
        setActorType(null); setProfile(null); setAffiliateAccount(null);
        loadedFor.current = userId;
        loadedActor.current = null;
        return;
      }
      setError(null);
      setActorType('staff');
      const login = sessionData?.session?.user;
      setProfile(unlessSame<Profile | null>(
        withContacts(profileData as unknown as Profile, { email: login?.id === userId ? login.email ?? '' : '' })));
      setAffiliateAccount(null);
      loadedFor.current = userId;
      loadedActor.current = 'staff';
      const { data: assignData, error: assignError } = assigned ?? await readAssignments(userId);
      if (stale()) return;
      if (!assignError || !known) setAssignments(unlessSame((assignData as UserStoreAssignment[]) ?? []));
      return;
    }

    // 2) Affiliate? An affiliate_accounts row keyed by auth.uid().
    const { data: acct, error: acctError } = claimed ?? await readAffiliate(userId);
    if (stale()) return;

    if (acctError) {
      if (known) return;
      setError(UNREACHABLE);
      clearActor();
      loadedActor.current = null;
      return;
    }

    if (acct) {
      setError(null);
      setActorType('affiliate');
      setAffiliateAccount(unlessSame<AffiliateAccount | null>(acct as AffiliateAccount));
      setProfile(null);
      setAssignments(unlessSame<UserStoreAssignment[]>([]));
      loadedFor.current = userId;
      loadedActor.current = 'affiliate';
      return;
    }

    // 3) Neither yet (e.g. verified email but onboarding not completed).
    clearActor(); setError(null);
    loadedFor.current = userId;
    loadedActor.current = null;
  }, [clearActor]);

  // Nobody is signed in any more. A read of the account still on its way for
  // the login that left is dropped when it lands.
  const forget = useCallback(() => {
    appliedSeq.current = ++resolveSeq.current;
    loadedFor.current = null;
    loadedActor.current = null;
    clearActor();
  }, [clearActor]);

  useEffect(() => {
    let live = true;
    // While the app opens, the same login is announced two to four times in a
    // row: by getSession, by INITIAL_SESSION and, when the stored token had run
    // out, by TOKEN_REFRESHED and SIGNED_IN. Nothing can have changed between
    // them, so the first one starts the read and the others wait for it (571;
    // before, each of them read the account again). Once that read is in, or
    // nobody is signed in, every signal reads for itself, as before.
    let opened = false;
    let opening: { userId: string; read: Promise<void> } | null = null;
    const read = (userId: string): Promise<void> => {
      if (opened) return resolveActor(userId);
      if (opening?.userId === userId) return opening.read;
      const first = { userId, read: resolveActor(userId).finally(() => { if (opening === first) { opened = true; opening = null; } }) };
      opening = first;
      return first.read;
    };
    // How many sign-ins are being read: the loader stays until the last is in.
    let signingIn = 0;

    supabase.auth.getSession().then(({ data }) => {
      if (!live) return;
      setSession(unlessSame(data.session));
      if (data.session?.user) {
        read(data.session.user.id).finally(() => { if (live) setLoading(false); });
      } else {
        opened = true;
        setLoading(false);
      }
    });

    const { data: sub } = supabase.auth.onAuthStateChange((event, newSession) => {
      setSession(unlessSame(newSession));
      const userId = newSession?.user?.id;
      if (!userId) {
        opened = true; opening = null;
        forget();
        return;
      }
      if (opening?.userId !== userId && loadedFor.current === userId) {
        // The hourly token refresh does not change who this is, so the account
        // is not read again. A login switched off is signed out by the
        // database (412), which arrives here as a sign-out. INITIAL_SESSION
        // repeats the login this page has just opened with.
        if (event === 'TOKEN_REFRESHED' || event === 'INITIAL_SESSION') return;
        // Already loaded (a tab coming back into view, an account update): read
        // it again in the background; the page stays as it is.
        void resolveActor(userId);
        return;
      }
      // A new sign-in: the loader shows until the account is read.
      signingIn += 1;
      setResolving(true);
      read(userId).finally(() => { signingIn -= 1; if (live && signingIn === 0) setResolving(false); });
    });

    return () => { live = false; sub.subscription.unsubscribe(); };
  }, [resolveActor, forget]);

  const signIn = useCallback(async (email: string, password: string) => {
    setError(null);
    const { error: signInErr } = await supabase.auth.signInWithPassword({ email, password });
    // 412: a login whose staff profile is switched off is banned in Supabase
    // Auth; say so in plain words rather than "User is banned".
    if (signInErr) return { error: signInErrorMessage(signInErr) };
    return { error: null };
  }, []);

  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
    forget();
  }, [forget]);

  // 437: read the session supabase-js holds now, not the one this render saw.
  // Right after a sign-up signs in, the page that finishes the sign-up can
  // run before React has stored the new session, and a refresh that read the
  // old (empty) one did nothing.
  const refreshProfile = useCallback(async () => {
    const { data } = await supabase.auth.getSession();
    const userId = data.session?.user?.id ?? session?.user?.id;
    if (userId) await resolveActor(userId);
  }, [session, resolveActor]);

  return (
    <AuthContext.Provider
      value={{ session, actorType, profile, affiliateAccount, assignments, loading, resolving, error, signIn, signOut, refreshProfile }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
};
