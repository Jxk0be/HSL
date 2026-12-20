import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { DM_MAX_LINES, dmSummary, noticeDm, type DmNotice } from './notice_dm_messages.ts'

const SITE = 'https://hsl.example'
const n = (id: string, kind: string, over: Partial<DmNotice> = {}): DmNotice => ({
  id,
  kind,
  title: 'kai_ro replied to your comment',
  body: 'nah *we* win this',
  link: '/matches/m1#comment-c1',
  event_at: null,
  created_at: '2026-12-16T12:00:00Z',
  ...over,
})

Deno.test('summary words', () => {
  assertEquals(dmSummary([{ kind: 'comment_reply' }]), 'a reply')
  assertEquals(dmSummary([{ kind: 'comment_reply' }, { kind: 'comment_reply' }, { kind: 'comment_mention' }]), '2 replies and a mention')
  assertEquals(dmSummary([{ kind: 'comment_reply' }, { kind: 'comment_mention' }, { kind: 'champion' }]), 'a reply, a mention and playoff news')
  assertEquals(dmSummary([{ kind: 'team_application' }, { kind: 'comment_reply' }]), 'a reply and news on your team application')
})

Deno.test('one notice: its title, snippet, link, the opt-out, no pings', () => {
  const m = noticeDm([n('1', 'comment_reply')], SITE)!
  const e = m.embeds![0]!
  assertEquals(m.allowed_mentions, { parse: [] })
  assertEquals(e.title, 'kai_ro replied to your comment')
  assertEquals(e.url, `${SITE}/matches/m1#comment-c1`)
  assertStringIncludes(e.description!, 'nah \\*we\\* win this')
  assertStringIncludes(e.fields![0]!.value, `${SITE}/profile`)
})

Deno.test('several notices bundle into one DM, with event times and a cap', () => {
  const many = Array.from({ length: DM_MAX_LINES + 2 }, (_, i) => n(String(i), 'comment_mention', { title: `t${i}` }))
  many[0] = n('0', 'playoff_seeded', { title: "You're in the playoffs", event_at: '2026-12-20T01:30:00Z', link: '/playoffs' })
  const e = noticeDm(many, SITE)!.embeds![0]!
  assertEquals(e.title, 'HSL: 9 mentions and playoff news')
  assertStringIncludes(e.description!, '<t:1797730200:f>')
  assertStringIncludes(e.description!, '…and 2 more')
  assertEquals(noticeDm([], SITE), null)
})
