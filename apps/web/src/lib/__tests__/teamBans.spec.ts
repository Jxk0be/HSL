import { describe, expect, it } from 'vitest'
import { banLine, buildBanLookup, playerBanEffect, tagMatches, toTeamBan, type BanSpot, type TeamBan } from '../teamBans'

const ban = (over: Partial<TeamBan> = {}): TeamBan => ({
  teamId: 't1',
  seasonId: 's1',
  name: 'Team One',
  tag: 'ONE',
  bannedAt: '2026-12-17T20:00:00Z',
  reason: 'Cronus',
  userIds: ['u1', 'u2'],
  ...over,
})

describe('team bans', () => {
  it('maps the RPC row', () => {
    expect(
      toTeamBan({ team_id: 't', season_id: 's', name: 'N', tag: 'T', banned_at: 'x', reason: null, user_ids: null }),
    ).toEqual({ teamId: 't', seasonId: 's', name: 'N', tag: 'T', bannedAt: 'x', reason: '', userIds: [] })
  })

  it('looks up teams and players; the newest ban wins for a player', () => {
    const older = ban({ teamId: 'old', name: 'Old', bannedAt: '2026-01-01T00:00:00Z', userIds: ['u1'] })
    const l = buildBanLookup([ban(), older])
    expect(l.byTeam.get('t1')?.name).toBe('Team One')
    expect(l.byTeam.get('old')?.name).toBe('Old')
    expect(l.byUser.get('u1')?.teamId).toBe('t1')
    expect(l.byUser.get('u2')?.teamId).toBe('t1')
    expect(l.byUser.has('u3')).toBe(false)
  })

  it('writes the line for a team and a player', () => {
    expect(banLine(ban())).toBe('Banned from the league: Cronus')
    expect(banLine(ban(), true)).toBe('Banned from the league with Team One [ONE]: Cronus')
    expect(banLine(ban({ reason: '' }))).toBe('Banned from the league')
  })

  it('confirms with the tag, case and outer spaces ignored', () => {
    expect(tagMatches(' one ', 'ONE')).toBe(true)
    expect(tagMatches('on', 'ONE')).toBe(false)
  })

  it('says what banning one player does to their team', () => {
    const spot: BanSpot = { id: 't', name: 'Team One', tag: 'ONE', banned: false, spot: 'member', hasCoCaptain: true }
    expect(playerBanEffect(null)).toBe("They aren't on a team this season.")
    expect(playerBanEffect(spot)).toBe("They're taken off Team One [ONE] right away, and lifting the ban won't put them back.")
    expect(playerBanEffect({ ...spot, spot: 'captain' })).toContain('The first co-captain becomes captain.')
    expect(playerBanEffect({ ...spot, spot: 'captain', hasCoCaptain: false })).toContain('no captain until Staff pick one')
    expect(playerBanEffect({ ...spot, banned: true, spot: 'captain' })).toContain('stay listed')
  })
})
