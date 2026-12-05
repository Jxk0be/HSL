import { describe, expect, it } from 'vitest'
import { assignTiers, bandFor, iridescentIds, tierById, tierFor, tierRange, TIERS } from '../eightsTiers'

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

  it('keeps players in placements until 3 games', () => {
    const none = new Set<string>()
    expect(tierFor(p('a', 1300, 2), none)).toBeNull()
    expect(tierFor(p('a', 1300, 3), none)?.id).toBe('crimson')
  })

  it('gives Iridescent to the top 3 by Elo with 10+ games', () => {
    const players = [p('a', 1250, 12), p('b', 1240, 10), p('c', 1500, 9), p('d', 1100, 30), p('e', 1050, 40), p('f', 1000, 50)]
    const ids = iridescentIds(players)
    expect([...ids].sort()).toEqual(['a', 'b', 'd'])
    expect(tierFor(players[2]!, ids)?.id).toBe('crimson') // 9 games: not eligible yet
    expect(tierFor(players[4]!, ids)?.id).toBe('platinum')
  })

  it('counts players per tier and in placements', () => {
    const { tiers, counts, placing } = assignTiers([p('a', 1072, 3), p('b', 905, 4), p('c', 1023, 1)])
    expect(tiers.get('a')).toEqual(tierById('platinum'))
    expect(tiers.get('c')).toBeNull()
    expect(counts.platinum).toBe(1)
    expect(counts.gold).toBe(1)
    expect(counts.iridescent).toBe(0)
    expect(placing).toBe(1)
  })
})
