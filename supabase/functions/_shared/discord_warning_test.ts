import { assert, assertEquals } from 'jsr:@std/assert@1'
import { daysUntil, discordWarningMessage, dueWarningSlots } from './discord_warning.ts'

// 2026-12-20 18:00 UTC = 1:00 PM Eastern (inside the 10 AM–10 PM window).
const noonish = (date: string) => new Date(`${date}T18:00:00Z`)
const START = '2026-12-28'

Deno.test('first warning goes out as soon as the problem is seen', () => {
  assertEquals(dueWarningSlots({ now: noonish('2026-11-29'), startsOn: START, sent: [] }), ['first'])
})

Deno.test('nothing during quiet hours (before 10 AM or from 10 PM Eastern)', () => {
  assertEquals(dueWarningSlots({ now: new Date('2026-11-29T13:00:00Z'), startsOn: START, sent: [] }), []) // 8 AM ET
  assertEquals(dueWarningSlots({ now: new Date('2026-11-30T03:30:00Z'), startsOn: START, sent: [] }), []) // 10:30 PM ET
})

Deno.test('follow-up 3 days after the first, not before', () => {
  const sent = [{ slot: 'first', at: '2026-11-29T18:00:00Z' }]
  assertEquals(dueWarningSlots({ now: noonish('2026-12-01'), startsOn: START, sent }), [])
  assertEquals(dueWarningSlots({ now: noonish('2026-12-02'), startsOn: START, sent }), ['followup'])
  const both = [...sent, { slot: 'followup', at: '2026-12-02T18:00:00Z' }]
  assertEquals(dueWarningSlots({ now: noonish('2026-12-10'), startsOn: START, sent: both }), [])
})

Deno.test('daily from 5 days before the start through the start day, then stop', () => {
  const sent = [
    { slot: 'first', at: '2026-11-29T18:00:00Z' },
    { slot: 'followup', at: '2026-12-02T18:00:00Z' },
  ]
  assertEquals(dueWarningSlots({ now: noonish('2026-12-22'), startsOn: START, sent }), []) // 6 days out
  for (let d = 5; d >= 0; d--) {
    const date = new Date(Date.parse(`${START}T18:00:00Z`) - d * 86_400_000).toISOString().slice(0, 10)
    assertEquals(dueWarningSlots({ now: noonish(date), startsOn: START, sent }), [`day:${d}`])
    // Once sent, the same day doesn't repeat.
    assertEquals(dueWarningSlots({ now: noonish(date), startsOn: START, sent: [...sent, { slot: `day:${d}`, at: `${date}T18:00:00Z` }] }), [])
  }
  assertEquals(dueWarningSlots({ now: noonish('2026-12-29'), startsOn: START, sent }), [])
})

Deno.test('slots due together are sent as one post', () => {
  // First seen 3 days before the start: first + day:3 together.
  assertEquals(dueWarningSlots({ now: noonish('2026-12-25'), startsOn: START, sent: [] }), ['first', 'day:3'])
})

Deno.test('no start date: first and follow-up only', () => {
  assertEquals(dueWarningSlots({ now: noonish('2026-12-01'), startsOn: null, sent: [] }), ['first'])
})

Deno.test('daysUntil uses the league date', () => {
  // 11 PM ET on Dec 27 is already Dec 28 in UTC, but still 1 day out in league time.
  assertEquals(daysUntil(START, new Date('2026-12-28T04:00:00Z')), 1)
  assertEquals(daysUntil(START, noonish(START)), 0)
})

Deno.test('message pings the roster, lists who is missing and links the rule and team page', () => {
  const msg = discordWarningMessage({
    teamId: 't1',
    teamName: 'Oculus Black',
    missing: ['C0LDJAY#4919521', 'flump#2805009'],
    startsAt: '2026-12-29T02:00:00Z',
    daysLeft: 3,
    rosterDiscordIds: ['111', '222', '111'],
    siteUrl: 'https://hsl.example',
  })
  assertEquals(msg.content, '<@111> <@222>')
  assertEquals(msg.allowed_mentions, { parse: [], users: ['111', '222'] })
  const e = msg.embeds![0]!
  assert(e.title!.includes('2 players on your roster aren’t'))
  assert(e.description!.includes('**C0LDJAY#4919521**'))
  assert(e.description!.includes('https://hsl.example/rules#3.13'))
  assert(e.description!.includes('https://hsl.example/teams/t1'))
  assert(e.description!.length <= 4096)
  assertEquals(e.footer?.text, 'Automated warning · repeats until everyone has joined')
})

Deno.test('start-day wording', () => {
  const msg = discordWarningMessage({
    teamId: 't1', teamName: 'X', missing: ['a'], startsAt: '2026-12-29T02:00:00Z', daysLeft: 0, rosterDiscordIds: [], siteUrl: 'https://s',
  })
  assert(msg.embeds![0]!.description!.includes('starts **today**'))
  assert(msg.embeds![0]!.title!.includes('1 player on your roster isn’t'))
})
