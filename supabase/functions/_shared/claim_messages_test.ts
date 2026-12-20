import { assertEquals } from 'jsr:@std/assert@1'
import { claimAdminAlert, claimAdminClosed, claimDecisionDm, type ClaimInfo } from './claim_messages.ts'
import { withAdminPing } from './admin_alerts.ts'

const SITE = 'https://hsl.example'
const base: ClaimInfo = {
  id: 'c1',
  status: 'pending',
  note: 'I was the captain',
  reviewNote: null,
  reviewer: null,
  player: { name: 'kairo', activisionId: 'Kairo#1234567', discordId: '123456789012345678' },
  imported: { name: 'Kairo', activisionId: 'Kairo#7654321', team: 'Team Vectorize [tV]' },
  discordCheck: 'none',
}
const desc = (p: { embeds?: { description?: string }[] } | null) => p?.embeds?.[0]?.description ?? ''

Deno.test('the admin alert names both accounts, both Activision IDs and the note, and links the queue', () => {
  const a = claimAdminAlert(base, SITE)
  assertEquals(a.allowed_mentions, { parse: [] })
  const d = desc(a)
  assertEquals(d.includes('<@123456789012345678>'), true)
  assertEquals(d.includes('**Kairo** (Team Vectorize [tV])'), true)
  assertEquals(d.includes('Activision ID on the account: Kairo#1234567'), true)
  assertEquals(d.includes('Activision ID on the old site: Kairo#7654321'), true)
  assertEquals(d.includes('> I was the captain'), true)
  assertEquals(d.includes(`${SITE}/admin/imported#claims`), true)
  assertEquals(d.includes('Discord id'), false)
})

Deno.test('the admin alert warns when the old Discord id belongs to someone else', () => {
  assertEquals(desc(claimAdminAlert({ ...base, discordCheck: 'mismatch' }, SITE)).includes('**different** Discord id'), true)
  assertEquals(desc(claimAdminAlert({ ...base, discordCheck: 'match' }, SITE)).includes('matches this account'), true)
})

Deno.test('the admin alert pings HSL Staff only through withAdminPing', () => {
  const p = withAdminPing(claimAdminAlert(base, SITE), '42')
  assertEquals(p.content, '<@&42>')
  assertEquals(p.allowed_mentions, { parse: [], roles: ['42'] })
})

Deno.test('the closed alert shows the outcome', () => {
  assertEquals(desc(claimAdminClosed({ ...base, status: 'approved', reviewer: 'jake' }, SITE)).includes('Approved by jake'), true)
  assertEquals(desc(claimAdminClosed({ ...base, status: 'denied', reviewer: 'jake', reviewNote: 'Not you' }, SITE)).includes('Denied by jake: Not you'), true)
  assertEquals(claimAdminClosed({ ...base, status: 'cancelled' }, SITE).embeds![0]!.title, 'Season 1 claim: Kairo (canceled)')
})

Deno.test('the decision DM: approved, denied with the reason, nothing for a cancel', () => {
  const ok = claimDecisionDm({ ...base, status: 'approved' }, SITE)
  assertEquals(ok!.embeds![0]!.title, 'Your Season 1 claim was approved')
  assertEquals(desc(ok).includes('back on the Team Vectorize [tV] roster'), true)
  assertEquals(desc(claimDecisionDm({ ...base, status: 'approved', seasonOver: true }, SITE)).includes('roster'), false)
  const no = claimDecisionDm({ ...base, status: 'denied', reviewNote: 'Bravo is someone else' }, SITE)
  assertEquals(no!.embeds![0]!.title, 'Your Season 1 claim was denied')
  assertEquals(desc(no).includes('> Bravo is someone else'), true)
  assertEquals(no!.allowed_mentions, { parse: [] })
  assertEquals(claimDecisionDm({ ...base, status: 'cancelled' }, SITE), null)
  assertEquals(claimDecisionDm(base, SITE), null)
})
