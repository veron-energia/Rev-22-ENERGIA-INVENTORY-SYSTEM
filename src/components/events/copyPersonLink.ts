import { supabase } from '../../lib/supabase';
import { VipLinkAnswer, normalizeVipLinkAnswer, vipLink } from './model';

/*
 * 526 / 564: copy one person's own link (<site>/vip/<token>) for WhatsApp. It was in the Guests tab's "Copy VIP link";
 * the "Copy payment link" of someone who signed up and has not paid uses the same code, so there is one copy of it.
 * 526 (security audit of 17 Nov 2026, L11; the user, 18 Nov 2026): the guest list carries no token; each click reads
 * this one person's link from the server, which writes an Audit Log row (who, which person, when).
 */

/** What to call the link in the messages: "VIP link" for a guest, "payment link" for someone still to pay. */
export type LinkKind = 'VIP' | 'payment';

export type CopyLinkResult = { error: string; copied?: undefined } | { copied: string; error?: undefined } | null;

/**
 * Call it from the click itself, before any await. Safari (iPhone, iPad) lets a page write the clipboard only from the
 * tap, not after an await, so where the browser takes a value still to come (ClipboardItem with a promise) the copy is
 * started here, while the link is read; elsewhere, or if that fails, writeText once it has arrived.
 * Resolves to the sentence to show: `error` (a red alert) or `copied` (the link, copied or to copy by hand);
 * null when there is no link to give (no site address).
 */
export function copyPersonLink(a: { eventId: string; personId: string; siteUrl: string | null; name: string; kind: LinkKind }): Promise<CopyLinkResult> {
  const { eventId, personId, siteUrl, name, kind } = a;
  if (!siteUrl) return Promise.resolve(null);
  const reading = (async (): Promise<{ answer: VipLinkAnswer } | { error: string }> => {
    try {
      const { data, error } = await supabase.rpc('event_web_vip_link', { p_event_id: eventId, p_person_id: personId });
      if (error) return { error: `Could not get ${name}'s ${kind} link: ${error.message}` };
      return { answer: normalizeVipLinkAnswer(data) };
    } catch {
      return { error: `Could not get ${name}'s ${kind} link. Check the connection and try again.` };
    }
  })();
  let written: Promise<void> | null = null;
  const Item = (globalThis as { ClipboardItem?: typeof ClipboardItem }).ClipboardItem;
  if (Item && typeof navigator.clipboard?.write === 'function') {
    try {
      const blob = reading.then(r => {
        const l = 'answer' in r && r.answer.ok ? vipLink(siteUrl, r.answer.token) : null;
        if (!l) throw new Error(`no ${kind} link`);
        return new Blob([l], { type: 'text/plain' });
      });
      blob.catch(() => {});
      written = navigator.clipboard.write([new Item({ 'text/plain': blob })]);
      written.catch(() => {});
    } catch {
      written = null;
    }
  }
  return (async (): Promise<CopyLinkResult> => {
    const r = await reading;
    if ('error' in r) return { error: r.error };
    const answer = r.answer;
    if (!answer.ok) {
      return { error: answer.reason === 'not_available'
        ? (kind === 'VIP'
          ? `${name} has no VIP link now (already VIP, a VIP payment waiting, or closed). Refresh the list.`
          : `${name} has no payment link now (already paid, a payment waiting, or closed). Refresh the list.`)
        : `Could not get ${name}'s ${kind} link. Try again.` };
    }
    const link = vipLink(siteUrl, answer.token);
    if (!link) return null;
    try {
      if (written) {
        try { await written; } catch { await navigator.clipboard.writeText(link); }
      } else {
        await navigator.clipboard.writeText(link);
      }
      return { copied: `${name}'s ${kind} link is copied: ${link}` };
    } catch {
      return { copied: `Copy ${name}'s ${kind} link by hand: ${link}` };
    }
  })();
}
