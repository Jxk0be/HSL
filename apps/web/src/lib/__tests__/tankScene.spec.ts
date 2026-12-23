import { describe, expect, it } from 'vitest'
import { GRENADES, TANK_AWAY_X, TANK_LOOP_MS, TANK_X, tankSceneAt } from '../tankScene'

describe('tankSceneAt', () => {
  it('throws the grenade from his hand', () => {
    expect(tankSceneAt(360)).toMatchObject({ ammo: GRENADES, grenade: null, hero: { arm: { grenade: true } } })
    const thrown = tankSceneAt(371)
    expect(thrown).toMatchObject({ ammo: GRENADES - 1, hero: { arm: { grenade: false } } })
    expect(thrown.grenade).not.toBeNull()
    expect(tankSceneAt(700).alarm).toBe(true)
  })

  it('blows up the tank and scores', () => {
    const f = tankSceneAt(1100)
    expect(f).toMatchObject({ grenade: null, tank: { wrecked: true }, commander: { pose: { out: true } } })
    expect(f.blast).not.toBeNull()
    expect(f.score).not.toBeNull()
  })

  it('swaps the wreck for a new tank only while it is out of sight', () => {
    for (let t = 1001; t < TANK_LOOP_MS; t++) {
      if (tankSceneAt(t).tank.wrecked !== tankSceneAt(t - 1).tank.wrecked) expect(tankSceneAt(t).tank.x).toBe(TANK_AWAY_X)
    }
    expect(tankSceneAt(3600).tank).toMatchObject({ x: TANK_X, wrecked: false })
  })

  it('keeps our guy down while the tank fires', () => {
    for (const t of [3800, 3900, 4050]) {
      const f = tankSceneAt(t)
      expect(f.shell).not.toBeNull()
      expect(f.hero.y).toBeCloseTo(52)
    }
  })

  it('loops without a jump', () => {
    const end = tankSceneAt(TANK_LOOP_MS - 1)
    const start = tankSceneAt(TANK_LOOP_MS)
    expect(start).toEqual(tankSceneAt(0))
    expect(end.hero.y).toBeCloseTo(start.hero.y)
    expect(end.hero.arm?.angle).toBeCloseTo(start.hero.arm?.angle ?? NaN)
    expect(end.tank.x).toBeCloseTo(start.tank.x)
    expect(end.tank.recoil).toBeCloseTo(start.tank.recoil)
    expect(end.commander.y).toBeCloseTo(start.commander.y)
    expect(end.ammo).toBe(start.ammo)
  })
})
