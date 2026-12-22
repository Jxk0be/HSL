import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { adminShortAtStart, checkinPost, checkinReminder, checkinReply, isReady, shortAtStart, uncheckedAlert, type CheckinState } from './checkin_messages.ts'
import { staffActionNotice, timeSetNotice } from './matchup_messages.ts'

const SITE = 'https://hsl.example'
const A = { id: 'a', name: 'Alpha', tag: 'ALP' }
const B = { id: 'b', name: 'Bravo', tag: 'BRV' }
const AT = '2027-01-09T01:00:00.000Z'
const M = { id: 'm1', week: 2, scheduledAt: AT, home: A, away: B }
const person = (id: string, team: string, checked_in: boolean, emergency = false) =>
  ({ id, team_id: team, discord_username: `name_${id}`, activision_id: null, emergency, checked_in, at: null, by_staff: false })
const state = (home: number, away: number, open = true): CheckinState => ({
  key: 1,
  open,
  status: 'scheduled',
  people: [...Array.from({ length: 5 }, (_, i) => person(`h${i}`, 'a', i < home)), ...Array.from({ length: 5 }, (_, i) => person(`v${i}`, 'b', i < away, i === 0))],
})

Deno.test('the post lists who is in, without pings', () => {
  const p = checkinPost(M, state(4, 2), SITE)
  const e = p.embeds![0]!
  assertEquals(e.fields!.map((f) => f.name), ['Alpha · 4 in', 'Bravo · 2 in (needs 4)'])
  assertStringIncludes(e.fields![0]!.value, 'name\\_h0')
  assertStringIncludes(e.fields![1]!.value, '(emergency sub)')
  assertEquals(p.allowed_mentions, { parse: [] })
  assertStringIncludes(JSON.stringify(p.components), 'checkin:in:m1')
  assertEquals(checkinPost(M, state(0, 0), SITE).embeds![0]!.fields![0]!.value, 'Nobody yet')
})

Deno.test('a closed post has no buttons, and a match that is off no names', () => {
  const closed = checkinPost(M, state(4, 4, false), SITE)
  assertEquals(closed.components, [])
  assertStringIncludes(closed.embeds![0]!.description!, 'Only these players can play')
  assertEquals(checkinPost(M, { ...state(4, 4, false), status: 'cancelled' }, SITE).embeds![0]!.fields, undefined)
})

Deno.test('a short team gets a ping for who is missing; a ready one none', () => {
  const ids = new Map([['h3', '333'], ['h4', '444'], ['h0', '100']])
  const short = checkinReminder(M, 'a', state(3, 0), ids, 24, SITE, Date.parse(AT) - 20 * 3600_000)
  assertEquals(short.content, '<@333> <@444>')
  assertEquals(short.allowed_mentions, { parse: [], users: ['333', '444'] })
  assertStringIncludes(short.embeds![0]!.description!, 'Only 3 of the 4')
  const ready = checkinReminder(M, 'a', state(4, 0), ids, 1, SITE)
  assertEquals(ready.content, undefined)
  assertStringIncludes(ready.embeds![0]!.description!, 'Not checked in: name\\_h4')
  assert(isReady(state(4, 0), 'a') && !isReady(state(4, 0), 'b'))
})

Deno.test('short at the start: captains and Staff are told', () => {
  assertEquals(shortAtStart(M, 'a', 3, ['7'], SITE).content, '<@7>')
  const admin = adminShortAtStart(M, [{ team: A, count: 3 }], SITE, '99')
  assertStringIncludes(admin.content!, '<@&99>')
  assertStringIncludes(admin.embeds![0]!.description!, '**Alpha** has 3 of 4')
})

Deno.test('the unchecked alert names players and settles', () => {
  const one = uncheckedAlert(M, [{ name: 'Walk In', team_id: 'b', maps: [1, 3] }], SITE, '99')
  assertStringIncludes(one.embeds![0]!.description!, 'has a player who wasn’t checked in')
  assertStringIncludes(one.embeds![0]!.description!, '**Walk In** [BRV] · map 1, 3')
  const done = uncheckedAlert(M, [], SITE, '99')
  assertEquals([done.content, done.allowed_mentions], ['', { parse: [] }])
})

Deno.test('replies and time notices ask for the check-in', () => {
  assertStringIncludes(checkinReply({ checked_in: true, count: 2 }), '2 of the 4')
  assertStringIncludes(checkinReply({ checked_in: false, count: 5 }), "can't play")
  const set = { home: A, away: B, at: AT, matchId: 'm1', moved: true }
  assertStringIncludes(timeSetNotice({ ...set, scheduleBy: AT }, SITE).embeds![0]!.description!, 'open again')
  assertStringIncludes(timeSetNotice(set, SITE).embeds![0]!.description!, '15 minutes before')
  const mu = { id: 'm1', week: 2, stage: 'regular', playBy: AT, home: A, away: B }
  const staff = staffActionNotice({ ...mu, scheduleBy: AT }, { action: 'time_set', at: AT, moved: false, reason: 'x' }, null, SITE)
  assertStringIncludes(staff.embeds![0]!.description!, 'Every player checks in for themselves:')
})
