import { describe, expect, it } from 'vitest'
import { LINE_MS, LOOP_MS, MAG, lineIndex, sceneAt } from '../loaderScene'

describe('sceneAt', () => {
  it('opens mid-spray with the rival still in cover', () => {
    const f = sceneAt(30)
    expect(f.hero.flash).toBe(true)
    expect(f.ammo).toBe(MAG - 1)
    expect(f.rival.y).toBe(62)
  })

  it('drops the rival, then reloads', () => {
    expect(sceneAt(700)).toMatchObject({ alarm: true, rival: { out: false } })
    const hit = sceneAt(900)
    expect(hit.rival.out).toBe(true)
    expect(hit.hit).not.toBeNull()
    expect(hit.score).not.toBeNull()
    expect(sceneAt(1400).hero.mag).toBeNull()
    expect(sceneAt(1700)).toMatchObject({ ammo: MAG, hero: { mag: 0 } })
  })

  it('keeps our guy under the rival’s return fire', () => {
    const shooting = [2300, 2500, 2700].map(sceneAt)
    for (const f of shooting) {
      expect(f.hero.y).toBeCloseTo(52)
      expect(f.tracers.some((b) => !b.ours)).toBe(true)
    }
  })

  it('loops without a jump', () => {
    const end = sceneAt(LOOP_MS - 1)
    const start = sceneAt(LOOP_MS)
    expect(start).toEqual(sceneAt(0))
    expect(end.hero.y).toBeCloseTo(start.hero.y)
    expect(end.hero.gun).toBeCloseTo(start.hero.gun)
    expect(end.rival.y).toBeCloseTo(start.rival.y)
    expect(end.ammo).toBe(start.ammo)
  })
})

describe('lineIndex', () => {
  it('moves to the next line on time and wraps', () => {
    expect(lineIndex(0, 3, 5)).toBe(3)
    expect(lineIndex(LINE_MS, 3, 5)).toBe(4)
    expect(lineIndex(LINE_MS * 2, 3, 5)).toBe(0)
  })
})
