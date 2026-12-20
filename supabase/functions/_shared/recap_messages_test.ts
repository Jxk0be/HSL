import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { recapMessage, recapWindow, standingsAt, type RecapData, type RecapMatch, type RecapResult, type RecapTeam } from './recap_messages.ts'

const SITE = 'https://hsl.example'
// Monday, Feb 15, 2027, 12:05 PM ET.
const window = recapWindow(new Date('2027-02-15T17:05:00Z'))!

const team = (id: string, over: Partial<RecapTeam> = {}): RecapTeam => ({ id, name: `Team_${id}`, divisionId: 'd1', banned: false, ...over })
interface Series {
  match: RecapMatch
  results: RecapResult[]
}
let n = 0
/** A settled series with both sides' result rows. */
function series(day: string, winner: string, loser: string, lost = 0, over: Partial<RecapMatch> = {}): Series {
  const scheduledAt = `2027-02-${day}T01:00:00Z`
  const match: RecapMatch = {
    id: `m${++n}`, week: 3, status: 'confirmed', scheduledAt, timeTbd: false, counted: true,
    homeId: winner, awayId: loser, homeSeries: 2, awaySeries: lost, winnerId: winner, doubleForfeit: false, ...over,
  }
  const row = (teamId: string, opponentId: string, won: boolean): RecapResult => ({
    teamId, opponentId, scheduledAt, won, mapsWon: won ? 2 : lost, mapsLost: won ? lost : 2, decidingDiff: won ? 10 : -10,
  })
  return { match, results: [row(winner, loser, true), row(loser, winner, false)] }
}
/** A match nobody has played yet. */
const upcoming = (day: string, home: string, away: string, over: Partial<RecapMatch> = {}): Series => ({
  match: series(day, home, away, 0, { status: 'scheduled', homeSeries: null, awaySeries: null, winnerId: null, ...over }).match,
  results: [],
})
const data = (list: Series[], over: Partial<RecapData> = {}): RecapData => ({
  seasonName: 'Season 2', window, divisions: [{ id: 'd1', name: 'Genesis' }], teams: ['a', 'b', 'c', 'd'].map((t) => team(t)),
  results: list.flatMap((x) => x.results), matches: list.map((x) => x.match), players: [], ...over,
})
const fieldsOf = (d: RecapData): Record<string, string> => Object.fromEntries((recapMessage(d, SITE)!.embeds![0]!.fields ?? []).map((f) => [f.name, f.value]))

Deno.test('due Mondays from noon to midnight ET, for the Monday to Sunday before', () => {
  assertEquals(window, { from: '2027-02-08T05:00:00.000Z', to: '2027-02-15T05:00:00.000Z', next: '2027-02-22T05:00:00.000Z', monday: '2027-02-08' })
  assertEquals(recapWindow(new Date('2027-02-15T16:59:00Z')), null)
  assert(recapWindow(new Date('2027-02-16T04:59:00Z')))
  assertEquals(recapWindow(new Date('2027-02-16T05:00:00Z')), null)
  // The clocks change on Sunday, March 14.
  const spring = recapWindow(new Date('2027-03-15T17:00:00Z'))!
  assertEquals([spring.from, spring.to], ['2027-03-08T05:00:00.000Z', '2027-03-15T04:00:00.000Z'])
})

Deno.test('standings at a moment: win %, map differential, head-to-head, then name; each division on its own', () => {
  const results = [series('02', 'a', 'b'), series('03', 'c', 'd'), series('04', 'd', 'b', 1)].flatMap((x) => x.results)
  const teams = [...data([]).teams, team('z', { divisionId: 'd2' })]
  const order = (until: string) => [...standingsAt(teams, results, until)].filter(([id]) => id !== 'z').sort((x, y) => x[1].rank - y[1].rank).map(([id]) => id).join('')
  assertEquals(order('2027-02-03T12:00:00Z'), 'acbd')
  assertEquals(order(window.from), 'acdb')
  assertEquals(standingsAt(teams, results, window.from).get('z')!.rank, 1)
  // b and c level on win % and maps: b won their series, so it goes first despite the name and the round differential.
  const tied = [series('02', 'c', 'a'), series('03', 'b', 'c'), series('04', 'd', 'b')].flatMap((x) => x.results)
  const s = standingsAt(data([]).teams, tied.map((r) => (r.teamId === 'c' ? { ...r, decidingDiff: 50 } : r)), window.from)
  assert(s.get('b')!.rank < s.get('c')!.rank)
})

Deno.test('no settled match last week means no post', () => {
  assertEquals(recapMessage(data([series('03', 'a', 'b')]), SITE), null)
  assertEquals(recapMessage(data([upcoming('10', 'a', 'b')]), SITE), null)
})

Deno.test('results: winner first, forfeits, matches still open, no pings', () => {
  const p = recapMessage(
    data([
      series('09', 'a', 'b', 1, { homeId: 'b', awayId: 'a', homeSeries: 1, awaySeries: 2 }),
      series('10', 'c', 'd', 0, { status: 'forfeit', homeSeries: null, awaySeries: null }),
      series('11', 'a', 'd', 0, { status: 'forfeit', doubleForfeit: true, winnerId: null }),
      upcoming('12', 'a', 'c', { status: 'awaiting_reports' }),
      series('13', 'a', 'c', 0, { counted: false }),
    ]),
    SITE,
  )!
  assertEquals(p.allowed_mentions, { parse: [] })
  assertEquals(p.content, undefined)
  const e = p.embeds![0]!
  assertEquals(e.title, 'Season 2: Week 3 recap')
  assertEquals(
    e.description!.split('\n\n[Standings]')[0],
    '**Team\\_a** 2–1 Team\\_b\n**Team\\_c** beat Team\\_d by forfeit\nTeam\\_a vs Team\\_d: both teams forfeited\n\n1 match is still waiting for a result.',
  )
})

Deno.test('upset, movers and streak compare the standings before and after the week', () => {
  // Before the week: a 3–0, b 1–1, c 1–1 (lost to b), d 0–3.
  const early = [series('01', 'a', 'd'), series('02', 'a', 'b'), series('03', 'a', 'd'), series('04', 'b', 'c'), series('05', 'c', 'd')]
  const f = fieldsOf(data([...early, series('09', 'd', 'a'), series('10', 'c', 'b'), series('11', 'c', 'a'), series('12', 'c', 'b')]))
  assertEquals(f['Biggest upset'], '**Team\\_d** (4th) beat Team\\_a (1st)')
  assertEquals(f['Standings movers'], '▲ **Team\\_c** 3rd → 1st')
  assertEquals(f['Longest win streak'], '**Team\\_c**: 4 series in a row')
  const forfeits = fieldsOf(data([...early, series('10', 'd', 'a', 0, { status: 'forfeit' })]))
  assert(!('Biggest upset' in forfeits), 'a forfeit win is no upset')
  assert(!('Longest win streak' in forfeits))
  // The first week has no earlier standings to compare with.
  assertEquals(fieldsOf(data([series('09', 'd', 'a'), series('10', 'c', 'b')])), {})
})

Deno.test('a banned team is never a mover, on a streak or in the match to watch', () => {
  const list = [series('01', 'a', 'b'), series('02', 'a', 'c'), series('09', 'a', 'd'), upcoming('17', 'a', 'b')]
  assertEquals(fieldsOf(data(list, { teams: ['a', 'b', 'c', 'd'].map((t) => team(t, { banned: t === 'a' })) })), {})
})

Deno.test('match to watch: the highest-placed pair this week, with the time once there is one', () => {
  const played = [series('09', 'a', 'c'), series('10', 'b', 'd'), series('11', 'a', 'd')]
  const f = fieldsOf(data([...played, upcoming('17', 'c', 'd'), upcoming('18', 'b', 'a')]))
  assertStringIncludes(f['Match to watch this week']!, '**Team\\_b** (2nd, 1–0) vs **Team\\_a** (1st, 2–0)\n<t:')
  assertStringIncludes(fieldsOf(data([...played, upcoming('18', 'b', 'a', { timeTbd: true })]))['Match to watch this week']!, 'No time agreed yet')
})

Deno.test('two divisions: results under their own heading, and places name the division', () => {
  const d = data([series('09', 'c', 'd'), series('10', 'a', 'b'), upcoming('18', 'c', 'd')], {
    teams: [team('a'), team('b'), team('c', { divisionId: 'd2' }), team('d', { divisionId: 'd2' })],
    divisions: [{ id: 'd1', name: 'Ascension' }, { id: 'd2', name: 'Genesis' }],
  })
  const e = recapMessage(d, SITE)!.embeds![0]!
  assertStringIncludes(e.description!, '__Ascension__\n**Team\\_a** 2–0 Team\\_b\n\n__Genesis__\n**Team\\_c** 2–0 Team\\_d')
  assertStringIncludes(e.fields![0]!.value, 'in Genesis')
})

Deno.test('top players show K/D without their id number; a huge week still fits in one message', () => {
  const players = [{ name: 'a_b#1234567', teamTag: 'SNT', maps: 5, kills: 60, deaths: 30, kd: 2 }]
  assertEquals(fieldsOf(data([series('09', 'a', 'b')], { players }))['Top players'], '1. **a\\_b** [SNT] · 2.00 K/D · 60–30 in 5 maps')
  const long = data(Array.from({ length: 70 }, () => series('09', 'a', 'b')), { teams: ['a', 'b'].map((t) => team(t, { name: t.repeat(32) })) })
  const text = recapMessage(long, SITE)!.embeds![0]!.description!
  assert(text.length <= 4096)
  assertStringIncludes(text, 'more on the site.')
})
