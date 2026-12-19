/**
 * How calling card art sits in its box (pure, tested in __tests__/callingCardArt.spec.ts).
 *
 * Cards are 15:4. As a backdrop the box can be any shape: a wide list row, a hero, a podium entry
 * stacked on a phone. Covering a tall box would zoom a 15:4 banner in until only a third of it
 * shows, so below `TALL_RATIO` the art is drawn as a 15:4 banner across the top instead (it fades
 * out; image cards get a blurred copy of themselves underneath).
 *
 * Page heroes pass `whole`: the card is never zoomed or cropped. Wider than 15:4 it stands on the
 * right at the hero's full height and fades out to the left; narrower, it's the top banner.
 */
export const CARD_RATIO = 15 / 4
/** Boxes narrower than this (width / height) get the banner layout. Covering a 2.4:1 box still shows 64% of the card's width. */
export const TALL_RATIO = 2.4

/** An uploaded card's files: `src` 1920×512, `small` 960×256 (both WebP). */
export interface CardImage {
  src: string
  small: string
  /**
   * `src` is an animated WebP (uploaded as is; `small` is a still first frame). Shown animated
   * everywhere except `still` lists and under prefers-reduced-motion, which get `small`.
   */
  animated?: boolean
}

/** Largest file the calling-cards bucket takes (its file_size_limit, migration uploaded_calling_cards). */
export const MAX_CARD_BYTES = 2 * 1024 * 1024
/** How far an animated upload's shape may be from 15:4 (it isn't cropped). */
export const ANIMATED_RATIO_TOLERANCE = 0.01

/** Animated cards keep the original file, stored as `card-<ts>-anim.webp`. */
export function animatedCardFileName(stamp: number): string {
  return `card-${stamp}-anim.webp`
}

/** Whether a stored card URL is an animated original (see animatedCardFileName). */
export function isAnimatedCardSrc(url: string): boolean {
  return /\/card-\d+-anim\.webp(?:[?#]|$)/.test(url)
}

/**
 * Why an animated WebP can't be a calling card as is, or null. It is uploaded unchanged (the canvas
 * can't re-encode animation), so it must already be 15:4 and fit the bucket's limit.
 */
export function animatedCardProblem(width: number, height: number, bytes: number): string | null {
  if (width <= 0 || height <= 0) return 'Could not read the size of that animated WebP.'
  if (Math.abs(width / height - CARD_RATIO) / CARD_RATIO > ANIMATED_RATIO_TOLERANCE) {
    return `Animated WebPs aren't cropped: export it at 15:4 (e.g. 1920 × 512). This one is ${width} × ${height}.`
  }
  if (bytes > MAX_CARD_BYTES) {
    return `Animated WebPs must be under 2 MB. This one is ${(bytes / 1024 / 1024).toFixed(1)} MB: cut frames, size or quality.`
  }
  return null
}

export interface CardArtLayout {
  mode: 'fill' | 'banner' | 'side'
  /** The width (CSS px) the art is drawn at, for `sizes`; 0 until measured. */
  drawWidth: number
}

export function cardArtLayout(width: number, height: number, backdrop: boolean, whole = false): CardArtLayout {
  if (width <= 0) return { mode: 'fill', drawWidth: 0 }
  if (!backdrop || height <= 0) return { mode: 'fill', drawWidth: Math.ceil(width) }
  if (whole && width / height >= CARD_RATIO) return { mode: 'side', drawWidth: Math.ceil(height * CARD_RATIO) }
  if (whole || width / height < TALL_RATIO) return { mode: 'banner', drawWidth: Math.ceil(width) }
  // object-fit: cover — the art is as wide as the box, or wider when the box is taller than 15:4.
  return { mode: 'fill', drawWidth: Math.ceil(Math.max(width, height * CARD_RATIO)) }
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

/** profiles.calling_card holds a built-in id or an uploaded card's uuid. */
export function isUploadedCardId(v: unknown): v is string {
  return typeof v === 'string' && UUID.test(v)
}
