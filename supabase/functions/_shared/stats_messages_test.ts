import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { kdRank, minMapsToRank, standingsMessage, statsMessage, type StatLine } from './stats_messages.ts'

const SITE = 'https://hsl.example'
const line = (key: string, maps: number, kills: number, deaths: number): StatLine => ({
  player_key: key,
  user_id: key,
  name: key,
  team_name: 'Saints',
  team_tag: 'SNT',
  maps_played: maps,
  kills,
  deaths,
  kd: deaths ? kills / deaths : kills,
  map_wins: Math.floor(maps / 2),
  win_pct: 50,
})

Deno.test('the ranking bar matches the site: half the most maps, at most 5', () => {
  assertEquals(minMapsToRank([{ maps_played: 6 }, { maps_played: 1 }]), 3)
  assertEquals(minMapsToRank([{ maps_played: 20 }]), 5)
  assertEquals(minMapsToRank([]), 0)
})

Deno.test('K/D rank skips players under the bar and breaks ties by kills', () => {
  const rows = [line('a', 10, 20, 10), line('b', 10, 30, 15), line('c', 2, 50, 5), line('d', 10, 10, 10)]
  assertEquals(kdRank(rows, 'b'), { rank: 1, of: 3, minMaps: 5 })
  assertEquals(kdRank(rows, 'a'), { rank: 2, of: 3, minMaps: 5 })
  assertEquals(kdRank(rows, 'c'), null)
})

Deno.test('a stats reply shows season, rank and career, and never pings', () => {
  const me = line('a', 10, 20, 10)
  const p = statsMessage({ name: 'Ace#1', profileId: 'u1', seasonName: 'Season 1', regular: me, regularRank: { rank: 2, of: 9, minMaps: 5 }, minMaps: 5, playoff: null, career: { maps: 30, kills: 60, deaths: 40, wins: 7, losses: 3, mvps: 2, seasons: 1 } }, SITE)
  const e = p.embeds![0]!
  assertEquals(p.allowed_mentions, { parse: [] })
  assertEquals(e.url, `${SITE}/players/u1`)
  assertStringIncludes(e.fields![0]!.value, '**2.00 K/D**')
  assertStringIncludes(e.fields![0]!.value, '**#2** of 9 by K/D')
  assertStringIncludes(e.fields![1]!.value, 'Series 7–3 · 2 MVPs · 1 season')
})

Deno.test('no stats says so; unranked says how many maps are needed', () => {
  const none = statsMessage({ name: 'New', profileId: null, seasonName: 'Season 1', regular: null, regularRank: null, minMaps: 5, playoff: null, career: null }, SITE)
  assertStringIncludes(none.embeds![0]!.description!, 'No stats for **New** in Season 1 yet')
  const few = statsMessage({ name: 'Few', profileId: null, seasonName: 'Season 1', regular: line('f', 1, 3, 2), regularRank: null, minMaps: 5, playoff: null, career: null }, SITE)
  assertStringIncludes(few.embeds![0]!.fields![0]!.value, 'Not ranked yet (needs 5 maps)')
})

Deno.test('standings: one table, or one embed per division', () => {
  const rows = [{ rank: 1, tag: 'SNT', name: 'Saints', wins: 6, losses: 2, mapsWon: 13, mapsLost: 5 }]
  const one = standingsMessage({ seasonName: 'Season 1', playoffTeams: 8, divisions: [{ name: 'Premier', rows }] }, SITE)
  assertEquals(one.embeds![0]!.title, 'Season 1 standings')
  assertStringIncludes(one.embeds![0]!.description!, 'SNT')
  const two = standingsMessage({ seasonName: 'Season 2', playoffTeams: 8, divisions: [{ name: 'Ascension', rows }, { name: 'Genesis', rows: [] }] }, SITE)
  assertEquals(two.embeds!.map((e) => e.title), ['Season 2 · Ascension', 'Season 2 · Genesis'])
  assertEquals(two.embeds![1]!.description, 'No teams yet.')
})
