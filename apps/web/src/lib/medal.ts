/**
 * Geometry for AchievementMedal: a stone medal struck from flat facets, each shaded by how it faces
 * a light at the top left. Pure numbers, so every medal draws the same way every time.
 */
import type { Rarity } from '@/lib/achievements'

export const MEDAL_SIZE = 120
const CX = 60
const SIDES = 48
const LIGHT = (-3 * Math.PI) / 4

/** Rarer medals get a smaller disc, because blades and a crown take up the room around it. */
export const MEDAL_SHAPE: Record<Rarity, { r: number; cy: number; notches: number }> = {
  common: { r: 48, cy: 60, notches: 0 },
  rare: { r: 50, cy: 60, notches: 8 },
  epic: { r: 40, cy: 60, notches: 8 },
  legendary: { r: 38, cy: 66, notches: 8 },
}

const DARK = [58, 53, 46]
const BONE = [243, 238, 228]
const mix = (t: number) => `rgb(${DARK.map((c, i) => Math.round(c + (BONE[i]! - c) * t)).join(' ')})`

/** Repeatable roughness, -1 to 1, so the rim looks hewn rather than turned on a lathe. */
const rough = (i: number) => {
  const x = Math.sin(i * 127.1 + 11.7) * 43758.5453
  return (x - Math.floor(x)) * 2 - 1
}

export interface Facet {
  points: string
  fill: string
}

/** The rim's facets, and the radius of the face inside it. */
export function rimFacets(rarity: Rarity): { facets: Facet[]; face: number } {
  const { r, cy, notches } = MEDAL_SHAPE[rarity]
  const angle = (i: number) => (i / SIDES) * 2 * Math.PI - Math.PI / 2
  const at = (i: number, radius: number) =>
    `${(CX + radius * Math.cos(angle(i))).toFixed(2)},${(cy + radius * Math.sin(angle(i))).toFixed(2)}`
  const every = notches ? SIDES / notches : 0
  // Notches sit between the compass points, so the top and bottom edges stay whole.
  const outer = (i: number) => {
    const n = i % SIDES
    return every && (n + every / 2) % every === 0 ? r * 0.86 : r + rough(n) * r * 0.012
  }
  const ridge = r * 0.84
  const face = r * 0.74
  const shade = (v: number, seed: number) => mix(Math.min(1, Math.max(0, v + rough(seed) * 0.07)))
  const facets: Facet[] = []
  for (let i = 0; i < SIDES; i++) {
    const lit = Math.cos(angle(i + 0.5) - LIGHT)
    facets.push({ points: [at(i, outer(i)), at(i + 1, outer(i + 1)), at(i + 1, ridge), at(i, ridge)].join(' '), fill: shade(0.52 + 0.42 * lit, i) })
    // The inner slope faces the other way.
    facets.push({ points: [at(i, ridge), at(i + 1, ridge), at(i + 1, face), at(i, face)].join(' '), fill: shade(0.34 - 0.3 * lit, i + 99) })
  }
  return { facets, face }
}
