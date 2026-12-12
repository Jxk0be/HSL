import { describe, expect, it } from 'vitest'
import { assignTiers, bandFor, eloLine, iridescentIds, tierById, tierFor, tierForCard, tierRange, TIERS, type EightsCard } from '../eightsTiers'
import { ordinal } from '../ordinal'

const p = (user_id: string, rating: number, played: number) => ({ user_id, rating, played })

describe('8s skill tiers', () => {
  it('maps ratings to 100-point bands at the edges', () => {
    expect(bandFor(0).id).toBe('bronze')
    expect(bandFor(799).id).toBe('bronze')
    expect(bandFor(800).id).toBe('silver')
    expect(bandFor(899).id).toBe('silver')
    expect(bandFor(900).id).toBe('gold')
    expect(bandFor(999).id).toBe('gold')
    expect(bandFor(1000).id).toBe('platinum')
    expect(bandFor(1099).id).toBe('platinum')
    expect(bandFor(1100).id).toBe('diamond')
    expect(bandFor(1199).id).toBe('diamond')
    expect(bandFor(1200).id).toBe('crimson')
    expect(bandFor(2400).id).toBe('crimson')
  })

  it('writes each range for the explainer', () => {
    expect(TIERS.map(tierRange)).toEqual(['Under 800', '800–899', '900–999', '1000–1099', '1100–1199', '1200+', 'Top 3 · 10+ games'])
  })

  it('gives a tier after the first game', () => {
    const none = new Set<string>()
    expect(tierFor(p('a', 1300, 0), none)).toBeNull()
    expect(tierFor(p('a', 1300, 1), none)?.id).toBe('crimson')
  })

  it('gives Iridescent to the top 3 by Elo with 10+ games', () => {
    const players = [p('a', 1250, 12), p('b', 1240, 10), p('c', 1500, 9), p('d', 1100, 30), p('e', 1050, 40), p('f', 1000, 50)]
    const ids = iridescentIds(players)
    expect([...ids].sort()).toEqual(['a', 'b', 'd'])
    expect(tierFor(players[2]!, ids)?.id).toBe('crimson') // 9 games: not eligible yet
    expect(tierFor(players[4]!, ids)?.id).toBe('platinum')
  })

  it('counts players per tier and in placements', () => {
    const { tiers, counts, placing } = assignTiers([p('a', 1072, 3), p('b', 905, 4), p('c', 1023, 0)])
    expect(tiers.get('a')).toEqual(tierById('platinum'))
    expect(tiers.get('c')).toBeNull()
    expect(counts.platinum).toBe(1)
    expect(counts.gold).toBe(1)
    expect(counts.iridescent).toBe(0)
    expect(placing).toBe(1)
  })

  const card = (over: Partial<EightsCard>): EightsCard => ({
    played: 12, wins: 7, losses: 5, win_pct: 58.3, rating: 1142, place: 5, iridescent_place: null, ...over,
  })

  it('gives the player page a tier from the card alone', () => {
    expect(tierForCard(null)).toBeNull()
    expect(tierForCard(card({ played: 0 }))).toBeNull()
    expect(tierForCard(card({}))?.id).toBe('diamond')
    expect(tierForCard(card({ iridescent_place: 3 }))?.id).toBe('iridescent')
    expect(tierForCard(card({ iridescent_place: 4 }))?.id).toBe('diamond')
  })

  it('agrees with the /8s page for every player, ties included', () => {
    const players = [p('a', 1250, 12), p('b', 1240, 10), p('c', 1500, 9), p('d', 1100, 30), p('e', 1100, 30), p('f', 1100, 40), p('g', 790, 2), p('h', 1000, 0)]
    const { tiers } = assignTiers(players)
    // What eights_player_card() returns: place among 10+ game players by Elo, games, then id.
    const eligible = players.filter((x) => x.played >= 10).sort((a, b) => b.rating - a.rating || b.played - a.played || (a.user_id < b.user_id ? -1 : 1))
    for (const x of players) {
      const i = eligible.indexOf(x)
      expect(tierForCard(card({ rating: x.rating, played: x.played, iridescent_place: i < 0 ? null : i + 1 }))).toEqual(tiers.get(x.user_id))
    }
  })

  it('writes the Elo and place line', () => {
    expect(eloLine(card({}))).toBe('1,142 Elo · 5th')
    expect(eloLine(card({ rating: 988, place: 22 }))).toBe('988 Elo · 22nd')
    expect([1, 2, 3, 4, 10, 11, 12, 13, 21, 101, 111, 113].map(ordinal)).toEqual(
      ['1st', '2nd', '3rd', '4th', '10th', '11th', '12th', '13th', '21st', '101st', '111th', '113th'],
    )
  })
})
