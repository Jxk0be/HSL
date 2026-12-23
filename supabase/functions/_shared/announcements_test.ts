import { PLAYOFFS_TBD } from './playoffs_tbd.ts'
import { assertEquals } from 'jsr:@std/assert@1'
import {
  ANNOUNCEMENTS,
  buildAnnouncement,
  customAnnouncement,
  daysUntil,
  dueOffsets,
  eventTime,
  parseCustomAnnouncement,
  withEveryone,
  type AnnouncementSeason,
} from './announcements.ts'

const SITE = 'https://hsl.example'
const season: AnnouncementSeason = {
  id: 's1',
  name: 'Season 1',
  status: 'signups',
  signupsOpenAt: '2027-01-04T05:00:00Z',
  startsOn: '2027-02-03', // a Wednesday: week 1 is Monday Feb 1
  regularWeeks: 8,
  playoffTeams: 8,
  matchNights: ['tue', 'thu'],
  matchTime: '21:00:00',
  timezone: 'America/New_York',
  rosterLockAt: '2027-03-15T03:59:00Z',
  maxStarters: 4,
  maxSubs: 3,
  prize: '$250 to the champions',
}

Deno.test('dates come from the season settings', () => {
  assertEquals(eventTime('season_countdown', season)!.toISOString(), '2027-02-01T05:00:00.000Z') // Monday midnight ET
  // Playoffs: the Saturday after the 8 regular weeks at 8:30 PM ET, until the bracket sets its start.
  assertEquals(eventTime('playoffs', season)!.toISOString(), '2027-04-04T00:30:00.000Z')
  assertEquals(eventTime('playoffs', { ...season, playoffsAt: '2027-04-10T00:30:00Z' })!.toISOString(), '2027-04-10T00:30:00.000Z')
  assertEquals(eventTime('roster_lock', { ...season, rosterLockAt: null }), null)
})

Deno.test('countdown text says the days left, match nights and that adds and drops have no limit', () => {
  const now = new Date('2027-01-25T05:00:00Z') // 7 days before
  const a = buildAnnouncement('season_countdown', season, now, SITE)
  const e = a.payload!.embeds![0]!
  assertEquals(e.title, 'Season 1 starts in 7 days')
  assertEquals(e.description!.includes('Tuesday and Thursday at 9:00 PM ET'), true)
  assertEquals(e.description!.includes('no limit until the roster lock'), true)
  assertEquals(buildAnnouncement('season_countdown', season, new Date('2027-01-31T06:00:00Z'), SITE).payload!.embeds![0]!.title, 'Season 1 starts tomorrow')
  // Team-scheduled seasons explain the weekly deadline instead of match nights.
  const teams = buildAnnouncement('season_countdown', { ...season, teamScheduling: true, playByTime: '19:00:00' }, now, SITE).payload!.embeds![0]!
  assertEquals(teams.description!.includes('set by the two teams each week'), true)
  assertEquals(teams.description!.includes('Sunday 7:00 PM ET'), true)
})

Deno.test('missing settings explain what to set', () => {
  const a = buildAnnouncement('roster_lock', { ...season, rosterLockAt: null }, new Date(), SITE)
  assertEquals(a.payload, null)
  assertEquals(a.unavailable, 'Set "Roster lock" in Season settings first.')
})

Deno.test('every announcement fits Discord embed limits', () => {
  for (const { key } of ANNOUNCEMENTS) {
    const a = buildAnnouncement(key, season, new Date('2027-01-10T00:00:00Z'), SITE)
    // Nothing to post about the playoffs while they're TBD.
    if (key === 'playoffs' && PLAYOFFS_TBD) {
      assertEquals(a.payload, null)
      continue
    }
    const e = a.payload!.embeds![0]!
    assertEquals((e.title ?? '').length <= 256 && (e.description ?? '').length <= 4096, true, key)
  }
})

Deno.test('automatic posts fire once in their window, never stale', () => {
  const at = new Date('2027-02-01T05:00:00Z')
  assertEquals(dueOffsets('season_countdown', at, new Date('2027-01-25T06:00:00Z')), [7])
  assertEquals(dueOffsets('season_countdown', at, new Date('2027-01-26T06:00:00Z')), []) // 7-day window passed
  assertEquals(dueOffsets('season_countdown', at, new Date('2027-01-31T05:30:00Z')), [1])
  assertEquals(dueOffsets('signups_open', at, new Date('2027-02-01T06:00:00Z')), [0])
  assertEquals(daysUntil(at, new Date('2027-01-31T06:00:00Z')), 1)
})

Deno.test('@everyone is opt-in', () => {
  assertEquals(withEveryone({ embeds: [] }).allowed_mentions, { parse: ['everyone'] })
})

Deno.test('custom announcement: a bold or heading first line becomes the title', () => {
  assertEquals(parseCustomAnnouncement('**Preseason matches are coming**\n\nBody here\n- point'), {
    title: 'Preseason matches are coming',
    body: 'Body here\n- point',
  })
  assertEquals(parseCustomAnnouncement('# Big news\nText').title, 'Big news')
  assertEquals(parseCustomAnnouncement('Just text, **some bold**\nmore'), { title: null, body: 'Just text, **some bold**\nmore' })
  assertEquals(parseCustomAnnouncement('**a** and **b**').title, null)
})

Deno.test('custom announcement: branded embed, no pings unless @everyone is added, limits checked', () => {
  const ok = customAnnouncement('**Title**\nBody')
  assertEquals(ok.error, null)
  assertEquals(ok.payload?.embeds?.[0]?.title, 'Title')
  assertEquals(ok.payload?.embeds?.[0]?.description, 'Body')
  assertEquals(ok.payload?.allowed_mentions, { parse: [] })
  assertEquals(withEveryone(ok.payload!).allowed_mentions, { parse: ['everyone'] })
  assertEquals(customAnnouncement('   ').error, 'Write the announcement first.')
  assertEquals(customAnnouncement('x'.repeat(4001)).payload, null)
})
