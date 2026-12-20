import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { emptyMatchCategories } from './matchday_messages.ts'
import {
  generalAccessHash,
  generalChannelName,
  generalIntro,
  generalKey,
  modeOrderText,
  playoffChannelName,
  playoffIntro,
  playoffPairChanged,
  shouldOpenPlayoff,
  slotTitle,
} from './playoff_channels.ts'

const team = (tag: string) => ({ id: tag, name: `Team ${tag}`, tag })
const HOUR = 3600_000

Deno.test('playoff channels open as soon as the match exists, until 6h after the start', () => {
  const start = Date.parse('2026-12-20T01:30:00Z')
  assert(shouldOpenPlayoff('2026-12-20T01:30:00Z', start - 7 * 24 * HOUR)) // a week early: the quarterfinals
  assert(shouldOpenPlayoff('2026-12-20T01:30:00Z', start + HOUR))
  assert(!shouldOpenPlayoff('2026-12-20T01:30:00Z', start + 7 * HOUR))
})

Deno.test('slot titles and channel names', () => {
  assertEquals(slotTitle('QF3', 1), 'Quarterfinal 3')
  assertEquals(slotTitle('SF1', 2), 'Semifinal 1')
  assertEquals(slotTitle('F', 3), 'Final')
  assertEquals(slotTitle(null, 2), 'Playoffs round 2')
  const name = playoffChannelName('QF1', 1, team('SNT'), team('GB'))
  assert(name.startsWith('QF1-'))
  assertStringIncludes(name, '-vs-')
  assert(playoffChannelName(null, 2, team('A1'), team('B2')).startsWith('P2-'))
})

Deno.test('the matchup intro names the format, the mode order and the start', () => {
  const now = Date.parse('2026-12-14T12:00:00Z')
  const p = playoffIntro(
    {
      id: 'm1',
      slot: 'F',
      round: 3,
      bestOf: 7,
      scheduledAt: '2026-12-20T01:30:00Z',
      home: team('SNT'),
      away: team('GB'),
      modes: ['Hardpoint', 'Search & Destroy', 'Hijack', 'Hardpoint', 'Search & Destroy', 'Hijack', 'Search & Destroy'],
    },
    'https://x.test',
    now,
  )
  const e = p.embeds![0]!
  assertEquals(e.title, 'Final: Team SNT vs Team GB')
  assertStringIncludes(e.description!, 'Best of 7')
  assertStringIncludes(e.description!, 'Hardpoint → Search & Destroy → Hijack → Hardpoint')
  assertStringIncludes(e.description!, 'Starts <t:')
  assert(!e.description!.includes('/schedule')) // the final can't be moved
  const qf = playoffIntro({ id: 'm3', slot: 'QF1', round: 1, bestOf: 3, scheduledAt: '2026-12-20T01:30:00Z', playBy: '2026-12-19T23:00:00Z', home: team('A'), away: team('B'), modes: [] }, 'https://x.test', Date.parse('2026-12-14T17:00:00Z'))
  assertStringIncludes(qf.embeds![0]!.description!, '/schedule')
  assertStringIncludes(qf.embeds![0]!.description!, 'latest you can pick is <t:')
  // Made on the night, after the limit: no offer to move it.
  const onTheNight = playoffIntro({ id: 'm4', slot: 'SF2', round: 2, bestOf: 5, scheduledAt: '2026-12-20T01:30:00Z', playBy: '2026-12-19T23:00:00Z', home: team('A'), away: team('B'), modes: [] }, 'https://x.test', Date.parse('2026-12-19T22:30:00Z'))
  assert(!onTheNight.embeds![0]!.description!.includes('/schedule'))
  // A later round made after its start time is played now.
  const later = playoffIntro({ id: 'm2', slot: 'SF1', round: 2, bestOf: 5, scheduledAt: '2026-12-20T01:30:00Z', home: team('A'), away: team('B'), modes: [] }, 'https://x.test', Date.parse('2026-12-20T03:00:00Z'))
  assertStringIncludes(later.embeds![0]!.description!, 'You play now')
  assertEquals(p.allowed_mentions, { parse: [] })
})

Deno.test('mode order text marks maps with no fixed mode', () => {
  assertEquals(modeOrderText(['Hardpoint', null]), 'Hardpoint → Any mode')
})

Deno.test('#playoff-general: intro lists seeds and quarterfinals; access hash ignores order', () => {
  const seeds = ['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7', 'S8'].map(team)
  const p = generalIntro({ seasonName: 'Season 1', seeds, start: '2026-12-20T01:30:00Z', startBy: '2026-12-20T03:00:00Z' }, 'https://x.test')
  const d = p.embeds![0]!.description!
  assertStringIncludes(d, '1. Team S1 [S1]')
  assertStringIncludes(d, 'S1 v S8, S4 v S5, S2 v S7, S3 v S6')
  assertStringIncludes(d, 'must start by <t:')
  assertEquals(generalAccessHash(['b', 'a']), generalAccessHash(['a', 'b']))
  assertEquals(generalKey('abc'), 'playoffgen:abc')
})

Deno.test('a small division: its own channel, and byes instead of missing pairs', () => {
  assertEquals(generalKey('abc', 'div'), 'playoffgen:abc:div')
  assertEquals(generalChannelName(), 'playoff-general')
  assertEquals(generalChannelName('HSL Genesis'), 'playoff-general-hsl-genesis')
  const seeds = Array.from({ length: 6 }, (_, i) => team(`S${i + 1}`))
  const d = generalIntro({ seasonName: 'Season 2 HSL Genesis', seeds, start: null, startBy: null }, 'https://x.test').embeds![0]!.description!
  assertStringIncludes(d, 'for all 6 teams')
  assertStringIncludes(d, '**Quarterfinals:** S4 v S5, S3 v S6\n**Straight to the semifinals:** S1, S2')
  const four = generalIntro({ seasonName: 'S', seeds: seeds.slice(0, 4), start: null, startBy: null }, 'https://x.test').embeds![0]!.description!
  assertEquals(four.includes('**Quarterfinals:**'), false)
})

Deno.test('the season cleanup also removes an empty Playoffs category', () => {
  const channels = [
    { id: 'p', name: 'Playoffs', type: 4, parent_id: null },
    { id: 'x', name: 'Other', type: 4, parent_id: null },
  ]
  assertEquals(emptyMatchCategories(channels), ['p'])
})

Deno.test('a playoff channel made for another pair is spotted by its team role overwrites', () => {
  const ow = [
    { id: 'guild', type: 0 },
    { id: 'evap', type: 0 },
    { id: 'cra', type: 0 },
    { id: 'staff', type: 0 },
    { id: 'bot', type: 1 },
  ]
  // EVAP vs CRA channel, but the match is now EVAP vs zVaS.
  assertEquals(playoffPairChanged(ow, 'evap', 'zvas'), true)
  assertEquals(playoffPairChanged(ow, 'evap', 'cra'), false)
  assertEquals(playoffPairChanged(ow, 'cra', 'evap'), false)
  // A member overwrite with the same id doesn't count as the team's role.
  assertEquals(playoffPairChanged([{ id: 'evap', type: 0 }, { id: 'zvas', type: 1 }], 'evap', 'zvas'), true)
  // Unknown: no overwrites read, or a team role not synced yet.
  assertEquals(playoffPairChanged(undefined, 'evap', 'zvas'), false)
  assertEquals(playoffPairChanged(ow, 'evap', null), false)
})
