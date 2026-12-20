import { describe, expect, it } from 'vitest'
import {
  applicationState,
  canSubmit,
  checklist,
  noSignals,
  proofProblem,
  rankNote,
  readSignals,
  signalSummary,
  type ApplicationPlayer,
  type DraftState,
} from '@/lib/teamApplication'

const player = (p: Partial<ApplicationPlayer> = {}): ApplicationPlayer => ({
  user_id: 'u',
  name: 'Ace#1',
  avatar_url: null,
  role: 'starter',
  is_captain: false,
  rank: 'gold',
  confirmed_rank: null,
  needs_proof: false,
  proof: null,
  ...p,
})
const long = 'x'.repeat(150)
const full: DraftState = {
  questions: ['why', 'wrong'],
  answers: { why: long, wrong: long },
  quiz: { checkin: 'a', late: 'b', forfeits: 'c' },
  players: [player()],
  playersNeeded: 0,
  ranksConfirmed: true,
}

describe('checklist', () => {
  it('is ready when everything is filled in', () => expect(canSubmit(full)).toBe(true))
  it('ignores spaces at the ends when counting characters', () => {
    expect(canSubmit({ ...full, answers: { why: 'x'.repeat(149) + '   ', wrong: long } })).toBe(false)
    expect(canSubmit({ ...full, answers: { why: 'x'.repeat(801), wrong: long } })).toBe(false)
  })
  it('asks for proof only for players without stats', () => {
    const need = player({ needs_proof: true })
    expect(checklist({ ...full, players: [player(), need] }).find((i) => i.key === 'proofs')).toEqual({
      key: 'proofs',
      label: 'Proof of rank: 0 of 1',
      done: false,
    })
    expect(checklist(full).some((i) => i.key === 'proofs')).toBe(false)
    expect(canSubmit({ ...full, players: [{ ...need, proof: { kind: 'current_cod', url: null, path: 'p' } }] })).toBe(true)
  })
  it('needs the quiz, the rank confirmation and enough players', () => {
    expect(canSubmit({ ...full, quiz: { checkin: 'a' } })).toBe(false)
    expect(canSubmit({ ...full, ranksConfirmed: false })).toBe(false)
    expect(canSubmit({ ...full, playersNeeded: 1 })).toBe(false)
  })
})

describe('proofProblem', () => {
  it('needs a link for the tournament sites only', () => {
    expect(proofProblem('', '')).not.toBeNull()
    expect(proofProblem('current_cod', '')).toBeNull()
    expect(proofProblem('cmg', ' ')).toBe('Add the link to their profile too.')
    expect(proofProblem('cmg', 'http://x.com')).toBe('The link has to start with https://')
    expect(proofProblem('console_kings', 'https://x.com/p/1')).toBeNull()
  })
})

describe('signalSummary', () => {
  it('is quiet for someone who just typed', () => {
    expect(signalSummary({ ...noSignals(), seconds: 900 }, { why: long })).toEqual({ time: '15 minutes writing', flags: [] })
  })
  it('points out pastes, bursts and impossible speed', () => {
    const s = signalSummary({ seconds: 10, pastes: 2, bursts: 1, burst_chars: 300 }, { why: long })
    expect(s.time).toBe('Under a minute writing')
    expect(s.flags).toHaveLength(3)
    expect(s.flags[0]).toBe('Tried to paste 2 times (blocked)')
  })
  it('reads whatever was stored', () => {
    expect(readSignals({ pastes: 3, seconds: 'x', bursts: -2 })).toEqual({ seconds: 0, pastes: 3, bursts: 0, burst_chars: 0 })
    expect(readSignals(null)).toEqual(noSignals())
  })
})

describe('rankNote', () => {
  it('says when a rank changed after it was confirmed', () => {
    expect(rankNote({ rank: 'gold', confirmed_rank: 'gold' })).toBe('Gold')
    expect(rankNote({ rank: 'gold', confirmed_rank: 'diamond' })).toBe('Gold (was Diamond when confirmed)')
    expect(rankNote({ rank: null, confirmed_rank: null })).toBe('No rank')
  })
})

describe('applicationState', () => {
  const base = { status: 'none', mine: false, writer: null, players_needed: 0, team_name: 'A' } as const
  it('is a to-do only for the person who has to act', () => {
    expect(applicationState(base).todo).toBe(true)
    expect(applicationState({ ...base, players_needed: 2 })).toMatchObject({ todo: false, action: null })
    expect(applicationState({ ...base, status: 'draft', mine: true }).todo).toBe(true)
    expect(applicationState({ ...base, status: 'draft', writer: 'Jake' })).toMatchObject({
      todo: false,
      title: 'Jake is filling out the team application',
    })
    expect(applicationState({ ...base, status: 'changes', mine: true }).todo).toBe(true)
    expect(applicationState({ ...base, status: 'submitted' }).todo).toBe(false)
  })
})
