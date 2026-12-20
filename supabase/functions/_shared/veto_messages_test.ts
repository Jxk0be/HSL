import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { turnPing, turnTeam, turnText, vetoButtons, vetoMessage, type BotVeto } from './veto_messages.ts'

const M = '11111111-1111-1111-1111-111111111111'
const map = (n: number) => `22222222-2222-2222-2222-22222222222${n}`
const hp = { mode_id: 'hp', mode: 'Hardpoint' }
const veto = (over: Partial<BotVeto> = {}): BotVeto => ({
  matchId: M,
  home: { id: 'h', name: 'Alpha', tag: 'ALP', captainDiscordIds: ['1', '2'], channelId: 'ch' },
  away: { id: 'a', name: 'Bravo', tag: 'BRV', captainDiscordIds: ['3'], channelId: 'ca' },
  seconds: 60,
  turns: [{ team: 'A', action: 'ban', ...hp, map: null }, { team: 'B', action: 'pick', ...hp, map: 1 }, { team: 'A', action: 'side', ...hp, map: 1 }],
  pool: [1, 2, 3].map((n) => ({ mode_id: 'hp', map_id: map(n), map: `Map${n}` })),
  chooserTeamId: 'h',
  coinFlip: true,
  teamAId: null,
  status: 'running',
  position: 0,
  endsAt: '2027-01-01T00:01:00Z',
  paused: false,
  lineup: [],
  played: [],
  startedAt: '2027-01-01T00:00:00Z',
  version: 1,
  ...over,
})
// deno-lint-ignore no-explicit-any
const ids = (v: BotVeto) => (vetoButtons(v) as any[]).flatMap((r) => r.components.map((c: any) => c.custom_id))
const ban = { position: 1, team_id: 'a', action: 'ban', mode_id: 'hp', map_number: null, map_id: map(1), value: 'Map1', auto: true, by_staff: false }

Deno.test('the first choice: the coin flip winner, with what each side means', () => {
  const v = veto()
  assertEquals(ids(v), [`veto:act:${M}:0-A`, `veto:act:${M}:0-B`])
  const d = vetoMessage(v, 's').embeds![0]!.description!
  assertStringIncludes(d, 'ALP won the coin flip.')
  assertStringIncludes(d, '**Team A** picks map none and chooses the side on map 1.')
  assertStringIncludes(d, '<t:1798761660:R>')
})

Deno.test('a turn: the right team, unused maps only, buttons within Discord limits', () => {
  const v = veto({ position: 2, teamAId: 'a', played: [ban] })
  assertEquals(turnTeam(v).tag, 'ALP')
  assertEquals(turnText(v), 'pick map 1 (Hardpoint)')
  assertEquals(ids(v), [`veto:act:${M}:2-${map(2)}`, `veto:act:${M}:2-${map(3)}`])
  assertEquals(ids(v).every((x) => x.length <= 100), true)
  assertStringIncludes(vetoMessage(v, 's').embeds![0]!.fields![0]!.value, 'BRV banned Map1 (random)')
  assertEquals(turnPing(v, 's').allowed_mentions, { users: ['1', '2'] })
})

Deno.test('paused or done: no buttons', () => {
  assertEquals(vetoButtons(veto({ paused: true })), [])
  const v = veto({ status: 'done', position: 3, teamAId: 'a', lineup: [{ number: 1, mode: 'Hardpoint', map: 'Map2', picked_by: 'h', team1_id: 'a' }] })
  const e = vetoMessage(v, 's').embeds![0]!
  assertEquals(vetoButtons(v), [])
  assertEquals(e.title, 'Maps: ALP vs BRV')
  assertEquals(e.fields![0]!.value, '**1.** Hardpoint: **Map2** (ALP pick) · Team 1 **BRV**, Team 2 **ALP**')
})
