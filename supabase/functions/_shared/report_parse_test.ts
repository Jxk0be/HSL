import { assertEquals } from 'jsr:@std/assert@1'
import { matchName, parseReportLines, seriesOf } from './report_parse.ts'

const modes = [
  { id: 'hp', name: 'Hardpoint' },
  { id: 'snd', name: 'Search and Destroy' },
  { id: 'ctl', name: 'Control' },
]
const maps = [
  { id: 'v', name: 'Vista' },
  { id: 'vb', name: 'Vault' },
  { id: 'r', name: 'Rio' },
]
const legal = new Set(['v:hp', 'vb:hp', 'r:hp', 'v:snd', 'r:snd', 'r:ctl'])
const data = { modes, maps, legal }

Deno.test('names match exactly or by a unique prefix, in any case', () => {
  assertEquals(matchName('hardpoint', modes).item?.id, 'hp')
  assertEquals(matchName('search', modes).item?.id, 'snd')
  assertEquals(matchName('V', maps).error?.includes('Vista, Vault'), true)
  assertEquals(matchName('vis', maps).item?.id, 'v')
  assertEquals(matchName('Nuketown', maps).error?.startsWith('"Nuketown" isn\'t one of'), true)
})

Deno.test('a clean 2-1 parses', () => {
  const r = parseReportLines(['Hardpoint | Vista | 250-187', 'snd / rio / 3-6', 'ctl, rio, 3:2'], data)
  assertEquals(r.ok, true)
  if (r.ok) {
    assertEquals(r.maps.map((m) => [m.mode_id, m.map_id, m.home_score, m.away_score]), [
      ['hp', 'v', 250, 187],
      ['snd', 'r', 3, 6],
      ['ctl', 'r', 3, 2],
    ])
    assertEquals(seriesOf(r.maps), { home: 2, away: 1 })
  }
})

Deno.test('fixed modes: "Map | score" is enough, and another mode is refused', () => {
  const slots = [modes[0]!, modes[2]!, modes[1]!]
  const r = parseReportLines(['Vista | 250-187', 'rio | 1-3', 'snd | rio | 6-2'], { ...data, slots })
  assertEquals(r.ok, true)
  if (r.ok) assertEquals(r.maps.map((m) => m.mode_id), ['hp', 'ctl', 'snd'])
  const wrong = parseReportLines(['snd | vista | 6-3', 'rio | 3-1'], { ...data, slots })
  assertEquals(!wrong.ok && wrong.errors[0], 'Map 1: map 1 is always Hardpoint, not Search and Destroy.')
  const short = parseReportLines(['vista | 250-1', 'rio | 3-1'], data)
  assertEquals(!short.ok && short.errors[0]!.startsWith('Map 1: write it as "Mode | Map'), true)
})

Deno.test('errors name the line and the reason', () => {
  const r = parseReportLines(['Hardpoint | Vista | 250-250', 'snd | vault | 6-3', 'xyz | rio | 6-3'], data)
  assertEquals(r.ok, false)
  if (!r.ok) {
    assertEquals(r.errors, [
      "Map 1: a map can't end in a tie (250-250).",
      "Map 2: Vault isn't played in Search and Destroy.",
      'Map 3: mode "xyz" isn\'t one of: Hardpoint, Search and Destroy, Control.',
    ])
  }
})

Deno.test('series maths: unfinished, played after the decider, gaps', () => {
  const unfinished = parseReportLines(['hp|vista|250-1', 'hp|vista|1-250'], data)
  assertEquals(!unfinished.ok && unfinished.errors[0], "The series isn't finished (1-1): one team needs 2 map wins.")
  const extra = parseReportLines(['hp|vista|250-1', 'hp|vista|250-1', 'hp|vista|250-1'], data)
  assertEquals(!extra.ok && extra.errors[0], 'Map 3: played after the series was decided. Remove it.')
  const gap = parseReportLines(['hp|vista|250-1', '', 'hp|vista|250-1'], data)
  assertEquals(!gap.ok && gap.errors[0], 'Map 2: empty. Fill in every map up to the last one played.')
  const one = parseReportLines(['hp|vista|250-1'], data)
  assertEquals(!one.ok && one.errors[0], 'A series is at least 2 maps: fill in maps 1 to 2.')
  const format = parseReportLines(['Hardpoint Vista 250-187', 'hp|vista|1-0'], data)
  assertEquals(!format.ok && format.errors[0]!.startsWith('Map 1: write it as'), true)
})

Deno.test('best-of-5: needs 3 map wins, maps 4 and 5 have no fixed mode', () => {
  const short = parseReportLines(['Hardpoint | Vista | 250-187', 'snd / rio / 6-3'], { ...data, bestOf: 5 })
  assertEquals(short.ok, false)
  const r = parseReportLines(
    ['Hardpoint | Vista | 250-187', 'snd / rio / 3-6', 'ctl, rio, 3:2', 'snd | rio | 2-6', 'Hardpoint | Vista | 250-100'],
    { ...data, bestOf: 5 },
  )
  assertEquals(r.ok, true)
  if (r.ok) assertEquals(seriesOf(r.maps), { home: 3, away: 2 })
})

Deno.test('after a map veto the score is enough, and another map is refused', () => {
  const slots = [modes[0]!, modes[2]!, modes[1]!]
  const fixedMaps = [maps[0]!, maps[2]!, maps[0]!]
  const r = parseReportLines(['250-187', 'rio | 3-1'], { ...data, slots, fixedMaps })
  assertEquals(r.ok && r.maps.map((m) => [m.mode_id, m.map_id]), [['hp', 'v'], ['ctl', 'r']])
  const bad = parseReportLines(['Vault | 250-187', 'nope'], { ...data, slots, fixedMaps })
  assertEquals(!bad.ok && [bad.errors[0]!.includes('says Vista'), bad.errors[1]!.includes('should look like')], [true, true])
})
