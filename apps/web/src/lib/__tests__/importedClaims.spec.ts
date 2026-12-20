import { describe, expect, it } from 'vitest'
import { activisionCompare, asksAtSignup, canClaim, currentClaim, groupByTeam, rosterLabel, type ClaimablePlayer, type MyClaim } from '../importedClaims'

const claim = (status: MyClaim['status'], id = status): MyClaim => ({
  id,
  status,
  note: null,
  reviewNote: null,
  reviewedAt: null,
  createdAt: '2026-12-06T00:00:00Z',
  name: 'Alpha',
  activisionId: null,
  team: null,
})

describe('currentClaim / canClaim', () => {
  it('shows a pending claim before older ones and hides a cancel', () => {
    expect(currentClaim({ linked: null, claims: [claim('denied'), claim('pending')] })?.status).toBe('pending')
    expect(currentClaim({ linked: null, claims: [claim('denied'), claim('cancelled')] })?.status).toBe('denied')
    expect(currentClaim({ linked: null, claims: [claim('cancelled'), claim('denied')] })).toBeNull()
    expect(currentClaim({ linked: null, claims: [] })).toBeNull()
  })
  it('only offers a claim to unlinked players with nothing pending', () => {
    expect(canClaim({ linked: null, claims: [] }, true)).toBe(true)
    expect(canClaim({ linked: null, claims: [claim('denied')] }, true)).toBe(true)
    expect(canClaim({ linked: null, claims: [claim('pending')] }, true)).toBe(false)
    expect(canClaim({ linked: { name: 'Alpha', team: null }, claims: [] }, true)).toBe(false)
    expect(canClaim({ linked: null, claims: [] }, false)).toBe(false)
  })
  it('stops asking at signup once that season is over, but still offers the claim', () => {
    expect(asksAtSignup({ linked: null, claims: [], seasonOver: false }, true)).toBe(true)
    expect(asksAtSignup({ linked: null, claims: [], seasonOver: true }, true)).toBe(false)
    expect(canClaim({ linked: null, claims: [], seasonOver: true }, true)).toBe(true)
  })
})

describe('groupByTeam', () => {
  const p = (name: string, team: string | null): ClaimablePlayer => ({
    id: name,
    name,
    activisionId: null,
    team: team ? { id: team, name: team, tag: team.slice(0, 3).toUpperCase(), logoUrl: null } : null,
    role: team ? 'starter' : null,
    isCaptain: false,
  })
  it('sorts teams A–Z, puts teamless players last and keeps the order inside a team', () => {
    const g = groupByTeam([p('Zed', null), p('B1', 'Bravo'), p('A2', 'Alpha'), p('B0', 'Bravo'), p('A1', 'Alpha')])
    expect(g.map((x) => x.label)).toEqual(['Alpha [ALP]', 'Bravo [BRA]', 'No team'])
    expect(g[0]!.players.map((x) => x.name)).toEqual(['A2', 'A1'])
  })
})

describe('labels', () => {
  it('rosterLabel', () => {
    expect(rosterLabel({ role: 'starter', isCaptain: true })).toBe('Starter · Captain')
    expect(rosterLabel({ role: null, isCaptain: false })).toBe('')
  })
  it('activisionCompare ignores case and spots a different number', () => {
    expect(activisionCompare('Kairo#123', 'kairo#123')).toBe('same')
    expect(activisionCompare('Kairo#123', 'Kairo#999')).toBe('name')
    expect(activisionCompare('Kairo#123', 'Other#123')).toBe('different')
    expect(activisionCompare(null, 'Other#123')).toBe('unknown')
  })
})
