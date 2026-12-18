/**
 * The caster stream overlay (/overlay/caster/:id): what the link carries and how the nameplate is laid
 * out. Pure; drawing is in lib/nameplateCanvas.ts, so the OBS page, the preview and the PNG are the same.
 */
export type OverlaySize = 'full' | 'compact'

export interface OverlayOptions {
  /** Typed name; empty = the caster's Activision ID without its number, kept up to date. */
  name: string
  showTeam: boolean
  size: OverlaySize
}

export interface NameplateTeam {
  name: string
  tag: string
  logoUrl: string | null
}

export const DEFAULT_OVERLAY: OverlayOptions = { name: '', showTeam: true, size: 'full' }
export const OVERLAY_NAME_MAX = 24
export const OVERLAY_PREFIX = '/overlay/'

/** The size to give the OBS Browser Source: room for the widest plate. */
export const SOURCE_SIZE: Record<OverlaySize, { width: number; height: number }> = {
  full: { width: 1200, height: 132 },
  compact: { width: 700, height: 80 },
}

/** One line, no control characters, at most OVERLAY_NAME_MAX characters (never half an emoji). */
export function cleanOverlayName(name: string): string {
  const oneLine = name.replace(/[\p{Cc}\p{Zl}\p{Zp}\s]+/gu, ' ').trim()
  return [...oneLine].slice(0, OVERLAY_NAME_MAX).join('').trim()
}

/** Only what differs from the defaults goes in the link. */
export function overlayPath(userId: string, o: OverlayOptions): string {
  const q = new URLSearchParams()
  const name = cleanOverlayName(o.name)
  if (name) q.set('name', name)
  if (!o.showTeam) q.set('team', '0')
  if (o.size === 'compact') q.set('size', 'compact')
  const query = q.toString()
  return `${OVERLAY_PREFIX}caster/${userId}${query ? `?${query}` : ''}`
}

/** The options in an overlay link; anything odd falls back to the default. */
export function overlayOptions(query: Record<string, unknown>): OverlayOptions {
  return {
    name: typeof query.name === 'string' ? cleanOverlayName(query.name) : '',
    showTeam: query.team !== '0',
    size: query.size === 'compact' ? 'compact' : 'full',
  }
}

/** Saved choices (localStorage JSON), or the defaults. */
export function parseSavedOverlay(raw: string | null): OverlayOptions {
  try {
    const v = JSON.parse(raw ?? '') as Partial<OverlayOptions> | null
    return {
      name: typeof v?.name === 'string' ? cleanOverlayName(v.name) : '',
      showTeam: v?.showTeam !== false,
      size: v?.size === 'compact' ? 'compact' : 'full',
    }
  } catch {
    return { ...DEFAULT_OVERLAY }
  }
}

/** Width of `text` at `px`, in the font it will be drawn with. */
export type Measure = (text: string, px: number) => number

/** Shrink to fit `max` down to `minPx`, then shorten with an ellipsis. */
export function fitText(text: string, px: number, minPx: number, max: number, measure: Measure): { text: string; px: number; width: number } {
  const size = Math.max(minPx, Math.min(px, Math.floor((px * max) / Math.max(1, measure(text, px)))))
  if (measure(text, size) <= max) return { text, px: size, width: measure(text, size) }
  const chars = [...text]
  while (chars.length > 1) {
    chars.pop()
    const short = `${chars.join('').trimEnd()}…`
    if (measure(short, size) <= max) return { text: short, px: size, width: measure(short, size) }
  }
  return { text: '…', px: size, width: measure('…', size) }
}

/** Sizes in CSS pixels for a 1920×1080 scene. */
export const PLATE = {
  full: { height: 132, emblem: 132, pad: 28, name: 62, nameMin: 40, nameMax: 520, label: 17, logo: 92, teamText: 34, teamMin: 24, teamMax: 260, cut: 22 },
  compact: { height: 80, emblem: 80, pad: 18, name: 38, nameMin: 26, nameMax: 320, label: 11, logo: 54, teamText: 26, teamMin: 18, teamMax: 110, cut: 14 },
} as const
