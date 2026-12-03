// The "Already registered? Get VIP" email's words (554; the owner, 3 Dec 2026): one link or several,
// no name, every value escaped, the subject one header-safe line.

import { assert, assertEquals, assertFalse } from 'jsr:@std/assert@1';
import { renderVipLinkEmail } from './vipLinkEmail.ts';
import { TOKEN_1, TOKEN_2 } from './fixtures.ts';

const L1 = `https://seminar.example.com/vip/${TOKEN_1}`;
const L2 = `https://seminar.example.com/vip/${TOKEN_2}`;

Deno.test('one link: the subject, the plain text as designed, and the HTML with a button and the address under it', () => {
  const m = renderVipLinkEmail('Healthy Wealthy Christmas', [L1]);
  assertEquals(m.subject, 'Your VIP link for Healthy Wealthy Christmas');
  assertEquals(m.text, [
    'Hi,', '',
    'You asked for your personal VIP link for Healthy Wealthy Christmas. Here it is:', '',
    L1, '',
    "Open it to upgrade to VIP. The link is personal to you, so please don't forward it.", '',
    "Didn't ask for this? You can ignore this email. Nothing has changed.", '',
    'See you there,',
    'Rev 22 Global Energia',
  ].join('\n'));
  assertEquals(m.html.split(`href="${L1}"`).length - 1, 2);
  assert(m.html.includes(`>${L1}</a>`));
  assert(m.html.includes('Open my VIP page'));
  assert(m.html.includes('please don&#39;t forward it'));
});

Deno.test('several links: one per person, numbered, with the words for a shared phone and email', () => {
  const m = renderVipLinkEmail('Healthy Wealthy Christmas', [L1, L2]);
  assertEquals(m.subject, 'Your VIP link for Healthy Wealthy Christmas');
  assert(m.text.includes('More than one person is registered with this phone number and email, so here is a link for each:\n\n'
    + `Link 1: ${L1}\nLink 2: ${L2}\n\nEach link opens one person's page. The name is at the top of the page.`));
  assert(m.text.startsWith('Hi,\n\nYou asked for your personal VIP link for Healthy Wealthy Christmas.\n'));
  for (const l of [L1, L2]) assertEquals(m.html.split(`href="${l}"`).length - 1, 2);
  assert(m.html.includes('Link 1: Open VIP page') && m.html.includes('Link 2: Open VIP page'));
  assert(m.html.includes('Your VIP links'));
});

Deno.test('no name, no price; the title escaped in the HTML and one line in the subject', () => {
  const m = renderVipLinkEmail('Fun & <b>Games</b>\r\nBcc: someone@example.com', [L1]);
  assertFalse(m.subject.includes('\n') || m.subject.includes('\r'));
  assert(m.subject.startsWith('Your VIP link for Fun & <b>Games</b> Bcc:'));
  assert(m.html.includes('Fun &amp; &lt;b&gt;Games&lt;/b&gt;'));
  assertFalse(m.html.includes('<b>Games</b>'));
  for (const s of [m.text, m.html]) {
    assertFalse(/S\$|\$\d|price/i.test(s));
    assertFalse(/\bDear\b/.test(s));
    assert(s.includes('Hi,'));
  }
});
