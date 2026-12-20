import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { bracketMessage, compareMessage, headToHead, nextMatch, nextMessage, projectedBracketMessage, teamMessage, type ComparePlayer, type LeagueMatch, type LeagueTeam } from './league_messages.ts'

const SITE = 'https://hsl.example'
const now = Date.parse('2026-12-10T18:00:00Z')
const team = (n: number | string): LeagueTeam => ({ id: `t${n}`, name: `Team_${n}`, tag: `T${n}` })
const match = (id: string, over: Partial<LeagueMatch> = {}): LeagueMatch => ({
  id, week: 2, stage: 'regular', slot: null, round: null, status: 'scheduled', scheduledAt: '2026-12-11T02:00:00Z', timeTbd: false, playBy: null,
  home: team(1), away: team(2), homeSeries: null, awaySeries: null, winnerTeamId: null, live: false, streamUrl: null, caster: null, ...over,
})
const text = (p: { embeds?: unknown }) => JSON.stringify(p.embeds)

Deno.test('next match: live first, then the earliest; played and overdue ones never hide it', () => {
  const list = [
    match('later', { scheduledAt: '2026-12-12T02:00:00Z' }),
    match('soon'),
    match('played', { scheduledAt: '2026-12-10T01:00:00Z' }),
    match('overdue', { timeTbd: true, playBy: '2026-12-07T00:00:00Z', scheduledAt: '2026-12-07T00:00:00Z' }),
    match('other', { home: team(3), away: team(4), scheduledAt: '2026-12-10T19:00:00Z' }),
  ]
  assertEquals(nextMatch(list, 't1', now)?.id, 'soon')
  assertEquals(nextMatch([...list, match('live', { status: 'live', scheduledAt: '2026-12-10T12:00:00Z' })], 't1', now)?.id, 'live')
  assertEquals(nextMatch([list[2]!, list[3]!], 't1', now)?.id, 'overdue')
  assertEquals(nextMatch([list[2]!], 't1', now), null)
  assertEquals(nextMatch([{ ...list[2]!, stage: 'playoff' }], 't1', now)?.id, 'played')
})

Deno.test('/next shows the opponent, the time or the deadline, and the stream', () => {
  const set = nextMessage(team(2), match('m1', { caster: { name: 'voice#123', streamUrl: 'https://twitch.tv/voice' } }), SITE, now)
  assertEquals(set.allowed_mentions, { parse: [] })
  assertEquals(set.embeds![0]!.title, 'Team_2 vs Team_1')
  assertStringIncludes(set.embeds![0]!.description!, '**Week 2**\n<t:1796954400:F>')
  assertStringIncludes(set.embeds![0]!.description!, 'Cast by [voice](https://twitch.tv/voice)')
  const tbd = nextMessage(team(1), match('m1', { timeTbd: true, playBy: '2026-12-14T00:00:00Z' }), SITE, now)
  assertStringIncludes(tbd.embeds![0]!.description!, 'No time agreed yet. It has to start by')
  const live = nextMessage(team(1), match('m1', { live: true, streamUrl: 'https://twitch.tv/x' }), SITE, now)
  assertStringIncludes(live.embeds![0]!.description!, '[Watch the stream]')
  assertStringIncludes(text(nextMessage(team(1), null, SITE, now)), 'no match coming up')
})

Deno.test('/team shows record, roster (captain first) and next match; pending and banned teams say so', () => {
  const base = { seasonName: 'Season 1', division: null, next: match('m1'), players: [{ name: 'b#1', role: 'starter', captain: false, coCaptain: false }, { name: 'a#2', role: 'starter', captain: true, coCaptain: false }, { name: 'boss', role: 'manager', captain: false, coCaptain: false }] }
  const t = { ...team(1), logoUrl: null, pending: false, banned: false }
  const e = teamMessage({ ...base, team: t, standing: { rank: 2, of: 9, wins: 6, losses: 2, winPct: 75, mapsWon: 13, mapsLost: 6, last5: ['W', 'L'] } }, SITE, now).embeds![0]!
  assertEquals(e.fields!.map((f) => f.name), ['Record', 'Starters', 'Manager', 'Next match'])
  assertStringIncludes(e.fields![0]!.value, '**6–2** (75.0%) · **#2** of 9')
  assertEquals(e.fields![1]!.value, 'a · **Captain**\nb')
  const fresh = teamMessage({ ...base, team: { ...t, pending: true }, standing: null, next: null }, SITE, now).embeds![0]!
  assertStringIncludes(fresh.description!, 'Waiting for Staff')
  assertStringIncludes(teamMessage({ ...base, team: { ...t, banned: true }, standing: null }, SITE, now).embeds![0]!.description!, 'Banned from the league')
})

const seeds = [1, 2, 3, 4, 5, 6, 7, 8].map(team)
const qf = (slot: string, h: number, a: number, over: Partial<LeagueMatch> = {}) => match(slot, { stage: 'playoff', slot, home: team(h), away: team(a), ...over })

Deno.test('/bracket: scores, winners moving on, times and open slots', () => {
  const e = bracketMessage({ seasonName: 'Season 1', seeds, matches: [
    qf('QF1', 1, 8, { status: 'confirmed', homeSeries: 2, awaySeries: 1, winnerTeamId: 't1' }),
    qf('QF2', 4, 5, { status: 'forfeit', winnerTeamId: 't5' }),
    qf('QF3', 2, 7),
    qf('QF4', 3, 6, { status: 'live' }),
  ] }, SITE, now).embeds![0]!
  assertEquals(e.fields![0]!.value.split('\n'), [
    '**(1) Team\\_1** **2–1** (8) Team\\_8',
    '**(5) Team\\_5** beat (forfeit) (4) Team\\_4',
    '(2) Team\\_2 vs (7) Team\\_7 · <t:1796954400:f>',
    '(3) Team\\_3 vs (6) Team\\_6 · **live**',
  ])
  assertEquals(e.fields![1]!.value, '(1) Team\\_1 vs (5) Team\\_5\nWinner of QF 3 vs Winner of QF 4')
  assertEquals(e.description, undefined)
  const done = bracketMessage({ seasonName: 'Season 1', seeds, matches: [qf('F', 1, 2, { status: 'confirmed', homeSeries: 2, awaySeries: 4, winnerTeamId: 't2' })] }, SITE, now)
  assertEquals(done.embeds![0]!.description, 'Champions: **Team\\_2**')
})

Deno.test('/bracket: the top seeds of a small division have a bye', () => {
  const e = bracketMessage({ seasonName: 'S', seeds: seeds.slice(0, 6), matches: [qf('QF2', 4, 5)] }, SITE, now).embeds![0]!
  const lines = e.fields!.map((f) => f.value.split('\n'))
  assertEquals([lines[0]![0], lines[0]![2], lines[1]![0]], ['(1) Team\\_1 · bye', '(2) Team\\_2 · bye', '(1) Team\\_1 vs Winner of QF 2'])
})

Deno.test('/bracket before the playoffs: today’s pairs, per division, with the teams just outside', () => {
  const e = projectedBracketMessage({ seasonName: 'S', groups: [{ name: null, teams: [...seeds, team(9)] }] }, SITE).embeds![0]!
  assertEquals(e.fields![0]!.value, '(1) Team\\_1 vs (8) Team\\_8\n(4) Team\\_4 vs (5) Team\\_5\n(2) Team\\_2 vs (7) Team\\_7\n(3) Team\\_3 vs (6) Team\\_6\nJust outside: Team\\_9')
  assertStringIncludes(text(projectedBracketMessage({ seasonName: 'S', groups: [{ name: null, teams: [] }] }, SITE)), 'No series played yet')
  assertEquals(projectedBracketMessage({ seasonName: 'S', groups: [{ name: 'A', teams: seeds }, { name: 'B', teams: seeds }] }, SITE).embeds![0]!.fields!.map((f) => f.name), ['A', 'B'])
})

const player = (name: string, over: Partial<ComparePlayer> = {}): ComparePlayer => ({ name, profileId: name, season: null, career: { maps: 4, kills: 40, deaths: 20, mapWins: 3 }, history: [], ...over })

Deno.test('head to head tells opponents from teammates by the result', () => {
  const l = (matchId: string, won: boolean | null, kills = 10) => ({ matchId, won, kills, deaths: 5 })
  assertEquals(headToHead([l('1', true), l('2', false), l('3', true), l('4', null), l('5', true)], [l('1', false, 7), l('2', true), l('3', true), l('4', true)]), {
    against: 2, together: 1, winsA: 1, winsB: 1, a: { kills: 20, deaths: 10 }, b: { kills: 17, deaths: 10 },
  })
})

Deno.test('/compare: aligned table, link only for two profiles, and no stats says so', () => {
  const e = compareMessage({ seasonName: 'Season 1', a: player('a_very_long_name#1'), b: player('bo`b', { career: null }) }, SITE).embeds![0]!
  const lines = e.fields![0]!.value.split('\n')
  assertEquals(lines[1], '       a_very_long_         bo\'b')
  assertEquals(lines[2], 'K/D            2.00            -')
  assertEquals(new Set(lines.slice(1, -1).map((x) => x.length)).size, 1)
  assertEquals(e.url, `${SITE}/compare?a=a_very_long_name#1&b=bo\`b`)
  const none = compareMessage({ seasonName: 'S', a: player('a', { career: null }), b: player('b', { career: null, profileId: null }) }, SITE).embeds![0]!
  assertEquals(none.url, undefined)
  assertStringIncludes(none.description!, 'No stats for either')
})
