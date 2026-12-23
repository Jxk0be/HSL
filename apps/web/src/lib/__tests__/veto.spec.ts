import { describe, expect, it } from 'vitest'
import { clockText, lineupText, modeBoard, modeShort, playedText, sideSummary, templateProblem, toVeto, turnTeamId, turnText, turnTime, VETO_FORMATS, type OrderStep } from '../veto'

const turn = (team: string, action: string, mode: string, map: number | null = null) => ({ team, action, mode_id: mode, mode: mode === 'sd' ? 'Search & Destroy' : 'Hardpoint', map })
const row = {
  match_id: 'm', home_team_id: 'h', away_team_id: 'a', seconds: 60, chooser_team_id: 'a', coin_flip: true, team_a_id: 'a', status: 'running', position: 2,
  step_ends_at: '2027-01-01T00:00:00Z', paused_at: null,
  steps: [turn('A', 'ban', 'hp'), turn('B', 'pick', 'hp', 1), turn('A', 'side', 'hp', 1)],
  pool: [{ mode_id: 'hp', map_id: '1', map: 'Sentry' }, { mode_id: 'hp', map_id: '2', map: 'Lotus' }, { mode_id: 'sd', map_id: '1', map: 'Sentry' }],
  lineup: [],
}
const steps = [{ position: 1, team_id: 'a', action: 'ban', mode_id: 'hp', map_number: null, map_id: '1', value: 'Sentry', auto: true, by_staff: false }]

describe('veto state', () => {
  const v = toVeto(row, steps)
  it('knows whose turn it is', () => {
    expect(turnTeamId(v, 0)).toBe('a')
    expect(turnTeamId(v)).toBe('h') // Team B
    expect(turnTeamId(toVeto({ ...row, team_a_id: 'h' }, steps))).toBe('a')
    expect(turnTeamId(toVeto({ ...row, team_a_id: null }, []))).toBeNull()
  })
  it('marks used maps in their own mode only', () => {
    expect(modeBoard(v, 'hp').map((m) => [m.map, m.used?.action ?? null])).toEqual([['Sentry', 'ban'], ['Lotus', null]])
    expect(modeBoard(v, 'sd')[0]!.used).toBeNull()
  })
  it('says turns in words', () => {
    expect(turnText(null)).toBe('Choose Team A or Team B')
    expect(turnText(v.turns[0]!)).toBe('Ban a Hardpoint map')
    expect(turnText(v.turns[2]!, [{ number: 1, modeId: 'hp', mode: 'Hardpoint', mapId: '2', map: 'Lotus', pickedBy: 'h', team1Id: null }])).toBe('Choose the side on map 1 (Lotus)')
    expect(playedText(v.played[0]!)).toBe('banned Sentry')
    expect(sideSummary(v.turns, 'A')).toBe('Chooses the side on map 1.')
  })
  it('shortens the lineup', () => {
    expect(modeShort('Search & Destroy')).toBe('S&D')
    expect(modeShort('Search and Destroy')).toBe('S&D')
    expect(lineupText([{ number: 1, modeId: 'x', mode: 'Hardpoint', mapId: '2', map: 'Lotus', pickedBy: 'h', team1Id: null }])).toBe('Hardpoint Lotus')
  })
})

describe('templateProblem', () => {
  const modes = new Map([[1, { name: 'Hardpoint', pool: 6 }], [2, { name: 'Hijack', pool: 3 }], [3, { name: 'S&D', pool: 6 }]])
  const order = VETO_FORMATS[0].order
  const good: OrderStep[] = [1, 2, 3].flatMap((map) => [{ team: 'A', action: 'pick', map }, { team: 'B', action: 'side', map }] as OrderStep[])
  it('accepts a full order', () => expect(templateProblem(order, good, modes)).toBeNull())
  it('finds what is wrong', () => {
    expect(templateProblem(order, [], modes)).toBe('The order has no turns.')
    expect(templateProblem(order, good.slice(0, 4), modes)).toBe('Nobody picks map 3.')
    expect(templateProblem(order, [...good, good[0]!], modes)).toBe('Map 1 is picked twice.')
    expect(templateProblem(order, [good[1]!, good[0]!], modes)).toContain('comes before')
    expect(templateProblem(order, [good[0]!, { team: 'A', action: 'side', map: 1 }], modes)).toContain('didn’t pick it')
    expect(templateProblem(order, [...good, ...[1, 2, 3].map(() => ({ team: 'A', action: 'ban', slot: 2 }) as OrderStep)], modes)).toBe('Hijack needs 4 maps in the veto pool and has 3.')
    expect(templateProblem(order, good, new Map())).toBe('No active mode is set as series map 1.')
  })
})

describe('an early veto', () => {
  const now = Date.parse('2027-01-01T12:00:00Z')
  const early = { ...row, cutoff_at: '2027-01-02T00:00:00Z', random_at: '2027-01-02T07:30:00Z', home_seconds: 60, away_seconds: 600, turn_started_at: '2027-01-01T11:00:00Z', control_team_id: null }
  it('counts the running turn for the team on it', () => {
    expect(turnTime(toVeto(early, steps), now)).toEqual({ home: 3660, away: 600 })
    expect(turnTime(toVeto({ ...early, turn_started_at: null }, steps), now)).toEqual({ home: 60, away: 600 })
    expect(toVeto(row, steps).early).toBeNull()
  })
  it('gives every turn to one team after the cutoff, and stops counting', () => {
    const v = toVeto({ ...early, control_team_id: 'a' }, steps)
    expect(turnTeamId(v)).toBe('a')
    expect(turnTime(v, now)).toEqual({ home: 60, away: 600 })
  })
  it('counts down over days', () => {
    expect(clockText(2 * 86_400 + 4 * 3600)).toBe('2d 4h')
    expect(clockText(3 * 3600 + 12 * 60)).toBe('3h 12m')
    expect(clockText(65)).toBe('1:05')
  })
})

describe('the last map of a mode', () => {
  const order = VETO_FORMATS.find((f) => f.key === 'bo5_regular')!.order
  const side = (map: number): OrderStep => ({ team: 'B', action: 'side', map })
  const good: OrderStep[] = [
    ...[1, 2, 4, 5].flatMap((map) => [{ team: 'A', action: 'pick', map }, side(map)] as OrderStep[]),
    { team: 'A', action: 'ban', slot: 2 }, { team: 'B', action: 'ban', slot: 2 }, { team: null, action: 'last', map: 3 }, side(3),
  ]
  const modes = (hijack: number) => new Map([[1, { name: 'Hardpoint', pool: 6 }], [2, { name: 'Hijack', pool: hijack }], [3, { name: 'S&D', pool: 6 }]])
  it('needs exactly the maps that are left', () => {
    expect(templateProblem(order, good, modes(3))).toBeNull()
    expect(templateProblem(order, good, modes(4))).toContain('needs exactly 3 maps')
    expect(templateProblem(order, [...good, { team: 'A', action: 'ban', slot: 2 }], modes(5))).toContain('already set')
  })
  it('belongs to nobody', () => {
    const v = toVeto({ ...row, steps: [{ team: null, action: 'last', mode_id: 'hp', mode: 'Hardpoint', map: 3 }] }, [{ position: 1, team_id: null, action: 'last', mode_id: 'hp', map_number: 3, map_id: '2', value: 'Lotus', auto: false, by_staff: false }])
    expect(v.turns[0]!.team).toBeNull()
    expect(playedText(v.played[0]!)).toBe('Lotus is map 3, the last one left')
  })
})
