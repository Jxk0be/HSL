import { describe, expect, it } from 'vitest'
import {
  closestChallenges,
  filterAchievements,
  levelLine,
  levelRatio,
  movePin,
  pinnedIds,
  progressText,
  ratio,
  showcase,
  unlockedCount,
  type Achievement,
} from '@/lib/achievements'
import { rimFacets } from '@/lib/medal'

let n = 0
const make = (id: string, over: Partial<Achievement> = {}): Achievement => ({
  id,
  name: id,
  description: 'Do it',
  metric: 'kills',
  target: 100,
  rarity: 'common',
  icon: 'medal',
  imageUrl: null,
  active: true,
  sortOrder: ++n,
  xp: 100,
  progress: 0,
  unlockedAt: null,
  pinned: null,
  ...over,
})
const day = (d: number) => `2026-12-0${d}T00:00:00Z`
const ids = (l: Achievement[]) => l.map((a) => a.id)

describe('showcase', () => {
  const list = [
    make('old', { unlockedAt: day(1) }),
    make('new', { unlockedAt: day(9) }),
    make('tie-common', { unlockedAt: day(5) }),
    make('tie-epic', { unlockedAt: day(5), rarity: 'epic' }),
    make('pin2', { unlockedAt: day(2), pinned: 2 }),
    make('pin1', { unlockedAt: day(1), pinned: 1 }),
    make('locked', { progress: 99 }),
  ]
  it('puts pins first in order, then the latest, rarest first on a tie, up to 5', () => {
    expect(ids(showcase(list))).toEqual(['pin1', 'pin2', 'new', 'tie-epic', 'tie-common'])
    expect(pinnedIds(list)).toEqual(['pin1', 'pin2'])
    expect(unlockedCount(list)).toBe(6)
  })
  it('is empty with nothing unlocked', () => {
    expect(showcase([make('a'), make('b')])).toEqual([])
  })
})

describe('progress', () => {
  it('never passes 100% and is full once unlocked', () => {
    expect(ratio(make('a', { progress: 25 }))).toBe(0.25)
    expect(ratio(make('a', { progress: 250 }))).toBe(1)
    expect(ratio(make('a', { progress: 0, unlockedAt: day(1) }))).toBe(1)
  })
  it('counts 8s Elo from the 1000 everyone starts at', () => {
    const elo = (progress: number) => ratio(make('e', { metric: 'eights_peak_elo', target: 1200, progress }))
    expect(elo(1000)).toBe(0)
    expect(elo(1100)).toBe(0.5)
    expect(elo(0)).toBe(0)
  })
  it('words the numbers', () => {
    expect(progressText(make('a', { target: 1000, progress: 399 }))).toBe('399 / 1,000')
    expect(progressText(make('a', { metric: 'kd_in_map', target: 2, progress: 1.9 }))).toBe('1.90 / 2.00')
    expect(progressText(make('a', { metric: 'manual', target: 1 }))).toBeNull()
  })
})

describe('lists', () => {
  const list = [
    make('far', { progress: 1 }),
    make('near', { progress: 90, rarity: 'rare' }),
    make('hand', { metric: 'manual', target: 1 }),
    make('done', { unlockedAt: day(1) }),
  ]
  it('shows unlocked first, then locked by how close', () => {
    expect(ids(filterAchievements(list, 'all', 'all'))).toEqual(['done', 'near', 'far', 'hand'])
    expect(ids(filterAchievements(list, 'locked', 'rare'))).toEqual(['near'])
    expect(ids(filterAchievements(list, 'unlocked', 'all'))).toEqual(['done'])
  })
  it('suggests only challenges a player can finish by playing', () => {
    expect(ids(closestChallenges(list))).toEqual(['near', 'far'])
  })
})

it('moves pins one place and stops at the ends', () => {
  expect(movePin(['a', 'b', 'c'], 'c', -1)).toEqual(['a', 'c', 'b'])
  expect(movePin(['a', 'b', 'c'], 'a', 1)).toEqual(['b', 'a', 'c'])
  expect(movePin(['a', 'b'], 'a', -1)).toEqual(['a', 'b'])
  expect(movePin(['a', 'b'], 'x', 1)).toEqual(['a', 'b'])
})

it('describes a level, including the top one', () => {
  expect(levelLine({ level: 12, xp: 5000, into: 240, needs: 750 })).toBe('240 / 750 XP')
  expect(levelRatio({ level: 12, xp: 5000, into: 240, needs: 750 })).toBeCloseTo(0.32)
  expect(levelLine({ level: 50, xp: 70000, into: 1400, needs: null })).toBe('70,000 XP · Max level')
  expect(levelRatio({ level: 50, xp: 70000, into: 1400, needs: null })).toBe(1)
})

it('draws the same medal every time, with notches from Rare up', () => {
  expect(rimFacets('rare')).toEqual(rimFacets('rare'))
  expect(rimFacets('rare').facets[4]!.points).not.toEqual(rimFacets('common').facets[4]!.points)
})
