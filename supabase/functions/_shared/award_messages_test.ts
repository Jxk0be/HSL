import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { awardMessage, awardPost, type AwardWinnerLine } from './award_messages.ts'

const closesAt = '2026-12-25T01:00:00Z'
const at = (iso: string) => new Date(iso)
const data = { season: 'Season 1', seasonId: 's1', closesAt, ballots: 12, winners: [] as AwardWinnerLine[], siteUrl: 'https://example.test' }

Deno.test('one award post fits each moment', () => {
  assertEquals(awardPost(closesAt, false, at('2026-12-21T01:00:00Z')), 'open')
  assertEquals(awardPost(closesAt, false, at('2026-12-24T01:00:00Z')), 'last_day')
  assertEquals(awardPost(closesAt, false, at(closesAt)), 'winners')
  assertEquals(awardPost(closesAt, false, at('2027-02-01T00:00:00Z')), null)
})

Deno.test('winners wait for an Admin to break a tie', () => {
  assertEquals(awardPost(closesAt, true, at('2026-12-25T02:00:00Z')), null)
})

Deno.test('voting posts link the ballot, say when it closes and ping nobody', () => {
  for (const kind of ['open', 'last_day'] as const) {
    const m = awardMessage(kind, data)!
    assertEquals(m.allowed_mentions, { parse: [] })
    assertStringIncludes(JSON.stringify(m), 'https://example.test/awards?season=s1')
    assertStringIncludes(m.embeds![0]!.description!, '<t:1798160400:R>')
  }
  assertStringIncludes(awardMessage('last_day', data)!.embeds![0]!.description!, '12 ballots are in')
  assert(!awardMessage('last_day', { ...data, ballots: 0 })!.embeds![0]!.description!.includes('ballot'))
})

Deno.test('the winners post lists awards in order, per division, without IDs', () => {
  const w = (category: string, name: string, division_name: string | null = null): AwardWinnerLine => ({ category, name, division_name, team_tag: 'SNT' })
  const text = awardMessage('winners', {
    ...data,
    winners: [w('caster', 'voice#1234567'), w('all_hsl', 'a_b#7654321', 'HSL Genesis'), w('all_hsl', 'cee', 'HSL Genesis'), w('mvp', 'ace#1', 'HSL Genesis')],
  })!.embeds![0]!.description!
  assertStringIncludes(text, 'HSL Genesis MVP: **ace** [SNT]\nHSL Genesis All-HSL Team: **a\\_b** [SNT], **cee** [SNT]\nCaster of the Season: **voice**\n')
  assertEquals(awardMessage('winners', data), null)
})
