import { describe, expect, it } from 'vitest'
import { lineupText, modeBoard, modeShort, playedText, sideSummary, templateProblem, toVeto, turnTeamId, turnText, VETO_FORMATS, type OrderStep } from '../veto'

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
