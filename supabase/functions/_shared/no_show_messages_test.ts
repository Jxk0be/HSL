import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { noShowAlert, noShowConfirm, noShowNotice, noShowPrompt, noShowPromptDue, overturnedAlert, overturnedNotice, overturnedResult } from './no_show_messages.ts'

const SITE = 'https://hsl.example'
const A = { id: 'a', name: 'Alpha', tag: 'ALP' }
const B = { id: 'b', name: 'Bravo', tag: 'BRV' }
const AT = '2027-01-09T01:00:00.000Z'
const M = { id: 'm1', week: 2, stage: 'regular', playBy: AT, bestOf: 5, scheduledAt: AT, home: A, away: B }
const text = (p: { embeds?: { description?: string }[] }) => p.embeds![0]!.description!

Deno.test('the post is up from 10 minutes to an hour after the start', () => {
  const t = (min: number) => noShowPromptDue(AT, Date.parse(AT) + min * 60_000)
  assertEquals([9, 10, 59, 60].map(t), [false, true, true, false])
  const p = noShowPrompt(M, SITE)
  assertEquals(p.allowed_mentions, { parse: [] })
  assertStringIncludes(JSON.stringify(p.components), 'noshow:ask:m1')
  assertStringIncludes(text(p), `<t:${Date.parse(AT) / 1000 + 900}:t>`)
  assertStringIncludes(text(p), `<t:${Date.parse(AT) / 1000 + 3600}:t>`)
})

Deno.test('the captain confirms who forfeits', () => {
  const p = noShowConfirm(M, A, B)
  assertStringIncludes(text(p), '**Bravo** forfeits the series and **Alpha** wins 3–0')
  assertStringIncludes(JSON.stringify(p.components), 'noshow:yes:m1')
})

Deno.test('only the absent team is told its count and what to do', () => {
  const n = { reporter: A, absent: B, forfeits: 1, by: 'rook_1' }
  assertStringIncludes(text(noShowNotice(M, n, 'b', SITE)), 'forfeit 1 of 2 for Bravo')
  assertStringIncludes(text(noShowNotice(M, n, 'b', SITE)), 'Were you there?')
  for (const team of ['a', null]) assert(!text(noShowNotice(M, n, team, SITE)).includes('Were you there?'))
  assertStringIncludes(text(noShowNotice(M, { ...n, forfeits: 2 }, 'b', SITE)), '**forfeit 2**')
})

Deno.test('Staff are pinged once, and the overturn drops the ping', () => {
  const n = { reporter: A, absent: B, forfeits: 2, by: 'rook_1' }
  const p = noShowAlert(M, n, SITE, '99')
  assertStringIncludes(p.content!, '<@&99>')
  assertStringIncludes(text(p), '(rook\\_1)')
  assertStringIncludes(text(p), 'reached 2 forfeits')
  assertEquals(overturnedAlert(M, B, 'They were there', SITE).content, '')
  assertStringIncludes(text(overturnedNotice(M, B, 'They were there', SITE)), "doesn't count against Bravo")
  assertStringIncludes(overturnedResult(M, SITE).embeds![0]!.title!, 'result taken back')
})
