/**
 * The first loading cartoon's timeline (the other is tankScene.ts): a looping gunfight between our operator (left) and a
 * rival (right). Pure, so the component only draws it. One loop:
 *   0.0s  our guy sprays while the rival pops up over his crate
 *   0.8s  the rival is hit: helmet off, +100
 *   1.0s  reload
 *   2.0s  the rival is back and returns fire over our guy's head
 *   3.2s  our guy pops back up, and around again
 * Coordinates are SVG units in a 320 × 190 box; angles are degrees (negative = gun up).
 */
export const LOADER_SCENES = ['gunfight', 'tank'] as const
export type LoaderSceneName = (typeof LOADER_SCENES)[number]

export const LOOP_MS = 3600
export const LINE_MS = 2400
export const MAG = 30
export const GROUND = 165
export const HERO_X = 70
export const RIVAL_X = 250

const HERO_SHOTS = Array.from({ length: 8 }, (_, i) => 20 + i * 110)
const RIVAL_SHOTS = Array.from({ length: 6 }, (_, i) => 2280 + i * 100)
const HIT = 800
const TRACER_MS = 110
const SHELL_MS = 480
/** The muzzle and the shoulder the gun turns on, relative to a soldier's feet. */
const MUZZLE = { x: 58, y: -42 }
const SHOULDER = { x: 4, y: -40 }

export interface SoldierPose {
  /** How far he has sunk behind cover. */
  y: number
  lean: number
  gun: number
  recoil: number
  flash: boolean
  out: boolean
  /** Where the helmet is, relative to the head. */
  helmet: { x: number; y: number; spin: number }
  /** How far the magazine has dropped out of the gun; null = no magazine in it. */
  mag: number | null
  /** Rifle slung on his back, one arm free: the arm's angle and whether there's a grenade in the hand. */
  arm?: { angle: number; grenade: boolean }
}
export interface SceneFrame {
  hero: SoldierPose
  rival: SoldierPose
  tracers: { x: number; y: number; angle: number; ours: boolean }[]
  shells: { x: number; y: number; spin: number }[]
  ammo: number
  /** 0–1 through the hitmarker and the "+100"; null = not showing. */
  hit: number | null
  score: number | null
  /** The rival has just seen what's coming. */
  alarm: boolean
}

export const ramp = (t: number, from: number, to: number) => Math.min(1, Math.max(0, (t - from) / (to - from)))
export const ease = (p: number) => 1 - (1 - p) ** 3
export const during = (t: number, from: number, to: number) => (t >= from && t < to ? (t - from) / (to - from) : null)
/** Up at 1, down at 0: rises over [a, b] and drops over [c, d]. */
export const upBetween = (t: number, a: number, b: number, c: number, d: number) => ease(ramp(t, a, b)) * (1 - ease(ramp(t, c, d)))

function sinceShot(t: number, shots: number[]) {
  let since = Infinity
  for (const s of shots) if (t >= s) since = t - s
  return since
}

function muzzle(gun: number) {
  const a = (gun * Math.PI) / 180
  const dx = MUZZLE.x - SHOULDER.x
  const dy = MUZZLE.y - SHOULDER.y
  return { x: SHOULDER.x + dx * Math.cos(a) - dy * Math.sin(a), y: SHOULDER.y + dx * Math.sin(a) + dy * Math.cos(a) }
}

export function sceneAt(elapsedMs: number): SceneFrame {
  const t = Math.max(0, elapsedMs) % LOOP_MS

  // Our guy: down behind the sandbags while the rival shoots, gun tipped up to reload.
  const down = upBetween(t, 2030, 2200, 3150, 3380)
  const reloading = upBetween(t, 1000, 1150, 1750, 1900)
  const heroSince = sinceShot(t, HERO_SHOTS)
  const hero: SoldierPose = {
    y: 52 * down,
    lean: -4 * reloading,
    gun: -28 * reloading - 62 * down,
    recoil: 5 * (1 - ramp(heroSince, 0, 90)),
    flash: heroSince < 55,
    out: false,
    helmet: { x: 0, y: 0, spin: 0 },
    mag: t < 1150 || t >= 1600 ? 0 : t < 1330 ? 70 * ramp(t, 1150, 1330) ** 2 : t < 1450 ? null : 26 * (1 - ramp(t, 1450, 1600)),
  }

  // The rival: up, hit, gone; then up again to shoot back.
  const dying = during(t, HIT, HIT + 600)
  const firstUp = ease(ramp(t, 150, 330))
  const secondUp = upBetween(t, 1960, 2140, 2960, 3140)
  const rivalSince = sinceShot(t, RIVAL_SHOTS)
  const up = t < HIT ? firstUp : secondUp
  const rival: SoldierPose = {
    y: dying === null ? 62 * (1 - up) : 110 * dying ** 2 - 34 * dying * (1 - dying) * 2,
    lean: dying === null ? 0 : -38 * ease(dying),
    gun: dying === null ? -62 * (1 - up) - (t > 1900 ? 8 * up : 0) : 55 * ease(dying),
    recoil: 5 * (1 - ramp(rivalSince, 0, 90)),
    flash: rivalSince < 50,
    out: dying !== null,
    helmet: dying === null ? { x: 0, y: 0, spin: 0 } : { x: -26 * dying, y: -150 * dying * (1 - dying * 0.7), spin: -420 * dying },
    mag: 0,
  }

  const tracers: SceneFrame['tracers'] = []
  for (const s of HERO_SHOTS) {
    const p = during(t, s, s + TRACER_MS)
    const from = muzzle(0)
    if (p !== null) tracers.push({ x: HERO_X + from.x + 8 + p * 112, y: GROUND + from.y, angle: 0, ours: true })
  }
  for (const s of RIVAL_SHOTS) {
    const p = during(t, s, s + TRACER_MS * 1.6)
    const from = muzzle(-8)
    if (p !== null) tracers.push({ x: RIVAL_X - from.x - 8 - p * 190, y: GROUND + from.y - p * 190 * Math.tan((8 * Math.PI) / 180), angle: 8, ours: false })
  }

  const shells = HERO_SHOTS.flatMap((s, i) => {
    const p = during(t, s, s + SHELL_MS)
    return p === null ? [] : [{ x: HERO_X + 16 - (24 + (i % 3) * 8) * p, y: GROUND - 46 - 110 * p + 150 * p * p, spin: 540 * p }]
  })

  const fired = HERO_SHOTS.filter((s) => t >= s).length
  return {
    hero,
    rival,
    tracers,
    shells,
    ammo: t >= 1600 ? MAG : MAG - fired,
    hit: during(t, HIT, HIT + 260),
    score: during(t, HIT + 40, HIT + 1000),
    alarm: t >= 330 && t < HIT,
  }
}

/** Which one-liner to show: a new one every LINE_MS, starting from `seed`. */
export function lineIndex(elapsedMs: number, seed: number, count: number): number {
  return (seed + Math.floor(Math.max(0, elapsedMs) / LINE_MS)) % count
}
