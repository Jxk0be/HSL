import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { playoffMessage, playoffPost, roundOneStart, weekMessage, weekToPost, type PickemMatch } from './pickem_messages.ts'

const start = '2026-12-20T01:30:00Z'
const m = (slot: string, winner: string | null, status = winner ? 'confirmed' : 'scheduled'): PickemMatch =>
  ({ stage: 'playoff', week: 6, status, scheduledAt: start, slot, winnerTeamId: winner, counted: true })
const qfs = (w: string | null) => ['QF1', 'QF2', 'QF3', 'QF4'].map((s) => m(s, w))
const at = (iso: string) => new Date(iso)
const site = 'https://example.test'
const line = (rank: number, name: string, points: number) => ({ rank, name, points })

Deno.test('one playoff post fits each moment', () => {
  assertEquals(playoffPost(start, qfs(null), at('2026-12-14T18:00:00Z')), 'open')
  assertEquals(playoffPost(start, qfs(null), at('2026-12-19T22:30:00Z')), 'last_call')
  assertEquals(playoffPost(start, qfs(null), at(start)), null)
  // Staff called a match early: no more "make your picks".
  assertEquals(playoffPost(start, [m('QF1', null, 'live')], at('2026-12-19T22:30:00Z')), null)
  const night = at('2026-12-20T03:00:00Z')
  assertEquals(playoffPost(start, [...qfs('a').slice(1), m('QF1', null, 'live')], night), null)
  assertEquals(playoffPost(start, qfs('a'), night), 'qf')
  assertEquals(playoffPost(start, [...qfs('a'), m('SF1', 'a'), m('SF2', 'a')], night), 'sf')
  assertEquals(playoffPost(start, [...qfs('a'), m('SF1', 'a'), m('SF2', 'a'), m('F', 'a', 'forfeit')], night), 'final')
})

Deno.test('a small division posts about the quarterfinals it has, and names itself', () => {
  const night = at('2026-12-20T03:00:00Z')
  assertEquals(playoffPost(start, [m('QF2', 'a'), m('QF4', 'b')], night, 6), 'qf')
  // 4 teams start in the semifinals: no quarterfinal post.
  assertEquals(playoffPost(start, [m('SF1', null), m('SF2', null)], at('2026-12-14T18:00:00Z'), 4), 'open')
  const open = playoffMessage('open', { season: 'Season 2', division: 'HSL Genesis', startAt: start, lines: [], siteUrl: site })!
  assertEquals(open.embeds![0]!.title, "Playoff pick'em is open · HSL Genesis")
})

Deno.test('picks close at the earliest quarterfinal, else the start of the night', () => {
  assertEquals(roundOneStart([], start), start)
  const early = { ...m('QF2', null), scheduledAt: '2026-12-18T01:00:00Z' }
  assertEquals(roundOneStart([m('QF1', null), early, m('SF1', null)], start), '2026-12-18T01:00:00.000Z')
})

Deno.test('weekly posts wait for Monday 10 AM Eastern and need an open match that week', () => {
  const week = (n: number, scheduledAt: string, status = 'scheduled'): PickemMatch =>
    ({ stage: 'regular', week: n, status, scheduledAt, slot: null, winnerTeamId: null, counted: true })
  const list = [week(1, '2027-02-08T00:00:00Z'), week(2, '2027-02-15T00:00:00Z')]
  const tz = 'America/New_York'
  assertEquals(weekToPost(list, at('2027-02-01T14:59:00Z'), tz), null)
  assertEquals(weekToPost(list, at('2027-02-01T15:00:00Z'), tz), 1)
  assertEquals(weekToPost(list, at('2027-02-08T15:00:00Z'), tz), 2)
  assertEquals(weekToPost([week(1, '2027-02-08T00:00:00Z', 'confirmed')], at('2027-02-01T15:00:00Z'), tz), null)
})

Deno.test('the opening post links to the page and pings nobody', () => {
  const p = playoffMessage('open', { season: 'Season 1', startAt: start, lines: [], siteUrl: site })!
  assertEquals(p.allowed_mentions, { parse: [] })
  assertEquals(p.embeds![0]!.url, `${site}/pickem#playoffs`)
  assertStringIncludes(p.embeds![0]!.description!, 'Season 1 Oracle')
  assertStringIncludes(JSON.stringify(p.components), 'Make your picks')
  // No card set up for another season: no promise of one.
  assert(!playoffMessage('open', { season: 'Season 2', startAt: start, lines: [], siteUrl: site })!.embeds![0]!.description!.includes('calling card'))
})

Deno.test('results name the winner, or say it is a tie', () => {
  const d = (lines: ReturnType<typeof line>[]) => ({ season: 'Season 1', startAt: start, lines, siteUrl: site })
  const won = playoffMessage('final', d([line(1, 'ace_one#1234567', 9), line(2, 'Bo#1', 1)]))!.embeds![0]!
  assertEquals(won.title, "ace\\_one wins the playoff pick'em")
  assertStringIncludes(won.description!, '2. **Bo** · 1 point')
  const tie = playoffMessage('final', d([line(1, 'A', 9), line(1, 'B', 9)]))!.embeds![0]!
  assertEquals(tie.title, "2 people tie for first in the playoff pick'em")
  assert(!tie.description!.includes('goes to'))
  assertEquals(playoffMessage('qf', d([])), null)
})

Deno.test('the weekly post shows last week’s top 3', () => {
  const text = weekMessage(2, { lastWeek: [line(1, 'A', 3), line(2, 'B', 2), line(3, 'C', 1), line(4, 'D', 0)], siteUrl: site }).embeds![0]!.description!
  assertStringIncludes(text, 'Best of week 1')
  assert(!text.includes('**D**'))
})
