import { GROUND, HERO_X, during, ease, ramp, upBetween, type SoldierPose } from './loaderScene'

/**
 * The second loading cartoon's timeline: our operator against a tank, commander in the hatch. Pure,
 * LoaderTank only draws it. It opens on the throw, because most loads are over within a second:
 *   0.0s  he winds up and lobs a grenade
 *   1.0s  it lands in the hatch: boom, +500, the commander takes off
 *   1.3s  he cheers, the wreck rolls away
 *   2.8s  the next tank rolls in
 *   3.8s  it fires over his head, then around again
 * Same box as loaderScene.ts: 320 × 190 SVG units, angles in degrees.
 */
export const TANK_LOOP_MS = 4700
export const GRENADES = 2
export const TANK_X = 240
/** Far enough right that the tank is completely faded out. */
export const TANK_AWAY_X = 425
/** The free arm: the shoulder it turns on, relative to the feet, and its length. */
export const SHOULDER = { x: 0, y: -43 }
export const ARM = 30

const THROW = 300
const THROW_END = 430
const RELEASE = 370
const LAND = 950
const BOOM = 1000
const RESTOCK = 2600
const FIRE = 3800
/** Arm angles: at rest in front of him, and wound back (going down and around, so the throw is overhand). */
const REST = 20
const WOUND = 210
/** The hatch and the muzzle, relative to the tank's middle on the ground. */
const HATCH = { x: 6, y: -66 }
const MUZZLE = { x: -82, y: -56 }

interface Spot {
  x: number
  y: number
}
export interface TankFrame {
  hero: SoldierPose
  tank: {
    x: number
    wrecked: boolean
    /** Degrees the road wheels have turned. */
    wheels: number
    /** How far the barrel has kicked back. */
    recoil: number
    flash: boolean
    turret: Spot & { spin: number }
  }
  commander: Spot & { spin: number; pose: SoldierPose }
  grenade: (Spot & { spin: number }) | null
  shell: Spot | null
  /** 0–1 through the explosion and the "+500"; null = not showing. */
  blast: number | null
  score: number | null
  debris: (Spot & { spin: number })[]
  smoke: (Spot & { r: number; opacity: number })[]
  shake: Spot
  ammo: number
  alarm: boolean
}

function armAngle(t: number) {
  if (t < THROW) return REST + (WOUND - REST) * ease(ramp(t, 0, 230))
  if (t < THROW_END) return WOUND + (REST + 360 - WOUND) * ramp(t, THROW, THROW_END)
  const cheer = upBetween(t, 1200, 1350, 1950, 2150)
  // Fist up behind his head, so it never covers his face.
  return REST + cheer * (205 + 14 * Math.sin(t / 55))
}

function hand(angle: number): Spot {
  const a = (angle * Math.PI) / 180
  return { x: HERO_X + SHOULDER.x + ARM * Math.cos(a), y: GROUND + SHOULDER.y + ARM * Math.sin(a) }
}

function tankX(t: number) {
  if (t < 2700) return TANK_X + (TANK_AWAY_X - TANK_X) * ramp(t, 2050, 2700) ** 2
  return TANK_AWAY_X + (TANK_X - TANK_AWAY_X) * ease(ramp(t, 2750, 3550))
}

export function tankSceneAt(elapsedMs: number): TankFrame {
  const t = Math.max(0, elapsedMs) % TANK_LOOP_MS

  const down = upBetween(t, 3560, 3720, 4200, 4420)
  const cheer = upBetween(t, 1200, 1350, 1950, 2150)
  const windup = ramp(t, 0, 230) * (1 - ramp(t, THROW, THROW_END))
  const follow = upBetween(t, THROW, THROW_END, 520, 800)
  const hero: SoldierPose = {
    y: 52 * down - 8 * cheer * Math.abs(Math.sin(t / 110)),
    lean: -9 * windup + 8 * follow,
    gun: 0,
    recoil: 0,
    flash: false,
    out: false,
    helmet: { x: 0, y: 0, spin: 0 },
    mag: 0,
    arm: { angle: armAngle(t), grenade: t < RELEASE || t >= RESTOCK },
  }

  const x = tankX(t)
  const wrecked = t >= BOOM && t < 2725
  const jump = ramp(t, BOOM, BOOM + 550)
  const sinceFire = t >= FIRE ? ramp(t, FIRE, FIRE + 350) : 1

  // The commander sits in the hatch until the blast throws him up and over the back.
  const flying = wrecked ? ramp(t, BOOM, BOOM + 950) : 0
  const commander: TankFrame['commander'] = {
    x: x + HATCH.x + 75 * flying,
    y: GROUND - 40 - 620 * flying * (1 - flying) + 130 * flying,
    spin: 400 * flying,
    pose: {
      y: 0,
      lean: 0,
      gun: 0,
      recoil: 0,
      flash: false,
      out: wrecked,
      helmet: { x: -30 * flying, y: -90 * flying * (1 - flying * 0.7), spin: -300 * flying },
      mag: 0,
      // Points at our guy to give the order.
      arm: { angle: wrecked ? -50 : 25 - 35 * upBetween(t, 3450, 3650, 4000, 4300), grenade: false },
    },
  }

  const flight = during(t, RELEASE, LAND)
  const from = hand(armAngle(RELEASE))
  const grenade =
    flight === null
      ? null
      : {
          x: from.x + (TANK_X + HATCH.x - 14 - from.x) * flight,
          y: from.y + (GROUND + HATCH.y - from.y) * flight - 4 * 58 * flight * (1 - flight),
          spin: 540 * flight,
        }

  const shot = during(t, FIRE, FIRE + 260)
  const debrisAt = during(t, BOOM, BOOM + 800)
  const debris =
    debrisAt === null
      ? []
      : Array.from({ length: 8 }, (_, i) => ({
          x: TANK_X + 4 + (i - 3.5) * 26 * debrisAt,
          y: GROUND - 60 - (150 + (i % 3) * 45) * debrisAt + 290 * debrisAt ** 2,
          spin: (i % 2 ? 1 : -1) * 500 * debrisAt,
        }))
  const smoke = Array.from({ length: 8 }, (_, i) => during(t, BOOM + 80 + i * 170, BOOM + 980 + i * 170)).flatMap((p, i) =>
    p === null || !wrecked ? [] : [{ x: x + 4 + ((i % 3) - 1) * 10 + 8 * p, y: GROUND - 52 - 62 * p, r: 5 + 11 * p, opacity: 0.85 * (1 - p) }],
  )

  const jolt = t < FIRE ? 5 * (during(t, BOOM, BOOM + 300) === null ? 0 : 1 - ramp(t, BOOM, BOOM + 300)) : 2.5 * (1 - ramp(t, FIRE, FIRE + 200))

  return {
    hero,
    tank: {
      x,
      wrecked,
      wheels: ((x - TANK_X) / 8) * (180 / Math.PI),
      recoil: 12 * (1 - ease(sinceFire)),
      flash: t >= FIRE && t < FIRE + 80,
      turret: wrecked ? { x: 5 * jump, y: 3 * jump - 150 * jump * (1 - jump), spin: 13 * jump } : { x: 0, y: 0, spin: 0 },
    },
    commander,
    grenade,
    shell: shot === null ? null : { x: TANK_X + MUZZLE.x - 230 * shot, y: GROUND + MUZZLE.y },
    blast: during(t, BOOM, BOOM + 380),
    score: during(t, BOOM + 60, BOOM + 1100),
    debris,
    smoke,
    shake: { x: jolt * Math.sin(t / 11), y: jolt * Math.cos(t / 14) * 0.6 },
    ammo: t >= RELEASE && t < RESTOCK ? GRENADES - 1 : GRENADES,
    alarm: t >= 450 && t < BOOM,
  }
}
