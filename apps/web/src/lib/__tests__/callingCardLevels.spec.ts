import { describe, expect, it } from 'vitest'
import { byLevel, isLocked, nameList, nextUnlock, parseLevel } from '../callingCardLevels'

const card = (name: string, minLevel: number, createdAt: string | null = null) => ({ name, minLevel, createdAt })
const cards = [
  card('built-in', 1),
  card('high', 10, '2026-12-09'),
  card('old', 1, '2026-12-05'),
  card('new', 1, '2026-12-08'),
  card('built-in 5', 5),
  card('five', 5, '2026-12-01'),
]

describe('calling card levels', () => {
  it('sorts by level, then newest, built-ins last', () => {
    expect([...cards].sort(byLevel).map((c) => c.name)).toEqual(['new', 'old', 'built-in', 'five', 'built-in 5', 'high'])
  })
  it('unlocks at exactly the level, and locks nothing when the level is unknown', () => {
    expect(isLocked(card('x', 5), 4)).toBe(true)
    expect(isLocked(card('x', 5), 5)).toBe(false)
    expect(isLocked(card('x', 5), null)).toBe(false)
  })
  it('finds what unlocks next', () => {
    expect(nextUnlock(cards, 1)).toEqual({ level: 5, names: ['five', 'built-in 5'] })
    expect(nextUnlock(cards, 5)).toEqual({ level: 10, names: ['high'] })
    expect(nextUnlock(cards, 10)).toBeNull()
  })
  it('ties an exclusive card to who was given it, never to a level', () => {
    const prize = { ...card('prize', 1), exclusive: true, owned: false }
    const won = { ...prize, name: 'won', owned: true }
    expect(isLocked(prize, 50)).toBe(true)
    expect(isLocked(prize, null)).toBe(true)
    expect(isLocked(won, 1)).toBe(false)
    expect(nextUnlock([{ ...prize, minLevel: 9 }], 1)).toBeNull()
    expect([prize, card('high', 10), won].sort(byLevel).map((c) => c.name)).toEqual(['won', 'high', 'prize'])
  })
  it('lists names', () => {
    expect(nameList(['A'])).toBe('A')
    expect(nameList(['A', 'B'])).toBe('A and B')
    expect(nameList(['A', 'B', 'C', 'D'])).toBe('A, B and 2 more')
  })
  it('reads a typed level', () => {
    expect(parseLevel(' 12 ')).toBe(12)
    for (const raw of ['', '0', '51', '1.5', '-2', 'ten']) expect(parseLevel(raw), raw).toBeNull()
  })
})
