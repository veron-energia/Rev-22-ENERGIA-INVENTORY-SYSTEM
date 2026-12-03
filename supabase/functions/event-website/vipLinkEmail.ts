// The "Already registered? Get VIP" email (554; the owner, 3 Dec 2026): a registered guest's own VIP
// link(s), sent to the email stored on their registration.
//
// In the style of the auth emails (templates.ts): inline styles, one column under 600px. No name
// anywhere (security audit of 17 Nov 2026, M6: a typed name is never printed in an email), no price,
// no planning answers. Every value goes through escapeHtml; the subject through headerSafe. The
// links are built by the caller from checked parts (an https origin and tokens of the contract's
// shape) and are escaped once, for the attribute and the visible text alike.

import { escapeHtml, headerSafe, type RenderedEmail } from '../_shared/auth-email/templates.ts';

const BRAND = '#1f7a4d';
const INK = '#111827';
const MUTED = '#6b7280';

const p = (html: string): string => `<p style="margin:0 0 14px;font-size:15px;line-height:1.65;color:${INK};">${html}</p>`;

function linkBlock(link: string, label: string): string {
  const href = escapeHtml(link);
  return `<p style="margin:18px 0 6px;text-align:center;">
      <a href="${href}" style="display:inline-block;background:${BRAND};color:#ffffff;text-decoration:none;font-size:15px;font-weight:600;padding:13px 26px;border-radius:9px;">${escapeHtml(label)}</a>
    </p>
    <p style="margin:0 0 14px;font-size:12.5px;line-height:1.6;word-break:break-all;text-align:center;">
      <a href="${href}" style="color:${BRAND};">${href}</a>
    </p>`;
}

function shell(bodyHtml: string): string {
  return `<div style="margin:0;padding:0;background:#f4f6f5;">
  <div style="max-width:560px;margin:0 auto;padding:24px 16px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;">
    <div style="text-align:center;padding-bottom:18px;">
      <span style="display:inline-block;font-size:19px;font-weight:700;color:${BRAND};letter-spacing:.2px;">Energia</span>
    </div>
    <div style="background:#ffffff;border-radius:12px;padding:26px 22px;border:1px solid #e5e7eb;">
      ${bodyHtml}
    </div>
    <p style="margin:18px 4px 0;font-size:12px;line-height:1.6;color:${MUTED};text-align:center;">
      Rev 22 Global Energia<br>
      This is an automated message about your event registration.
    </p>
  </div>
</div>`;
}

/** The email for one or several links (each `<site>/vip/<token>`), for the event called `eventTitle`. */
export function renderVipLinkEmail(eventTitle: string, links: string[]): RenderedEmail {
  const title = headerSafe(eventTitle, 120);
  const several = links.length > 1;
  const subject = headerSafe(`Your VIP link for ${title}`);
  const intro = `You asked for your personal VIP link for ${title}.`;
  const ignore = "Didn't ask for this? You can ignore this email. Nothing has changed.";

  const textMiddle = several
    ? [
      'More than one person is registered with this phone number and email, so here is a link for each:', '',
      ...links.map((l, i) => `Link ${i + 1}: ${l}`), '',
      'Each link opens one person\'s page. The name is at the top of the page.',
    ]
    : [`${intro} Here it is:`, '', links[0], '', 'Open it to upgrade to VIP. The link is personal to you, so please don\'t forward it.'];
  const text = [
    'Hi,', '',
    ...(several ? [intro, ''] : []),
    ...textMiddle, '',
    ...(several ? ['Open a link to upgrade that person to VIP. The links are personal, so please don\'t forward them.', ''] : []),
    ignore, '',
    'See you there,',
    'Rev 22 Global Energia',
  ].join('\n');

  const htmlMiddle = several
    ? p(escapeHtml(intro)) +
      p(escapeHtml('More than one person is registered with this phone number and email, so here is a link for each:')) +
      links.map((l, i) => linkBlock(l, `Link ${i + 1}: Open VIP page`)).join('') +
      p(escapeHtml("Each link opens one person's page. The name is at the top of the page.")) +
      p(escapeHtml("Open a link to upgrade that person to VIP. The links are personal, so please don't forward them."))
    : p(escapeHtml(`${intro} Here it is:`)) +
      linkBlock(links[0], 'Open my VIP page') +
      p(escapeHtml("Open it to upgrade to VIP. The link is personal to you, so please don't forward it."));
  const html = shell(
    `<h1 style="margin:0 0 14px;font-size:20px;line-height:1.35;color:${INK};font-weight:700;">${escapeHtml(several ? 'Your VIP links' : 'Your VIP link')}</h1>` +
    p(escapeHtml('Hi,')) +
    htmlMiddle +
    `<p style="margin:18px 0 0;font-size:12.5px;line-height:1.6;color:${MUTED};">${escapeHtml(ignore)}</p>` +
    p(escapeHtml('See you there,') + '<br>' + escapeHtml('Rev 22 Global Energia')),
  );
  return { subject, html, text };
}
