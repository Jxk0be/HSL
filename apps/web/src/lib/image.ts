import { CARD_RATIO } from './callingCardArt'

/**
 * Shrinks an image in the browser before upload: longest side at most `maxSide` px, re-encoded as
 * WebP (JPEG where the browser can't encode WebP). Scoreboards stay readable at 1920px and drop
 * from several MB to a few hundred KB.
 */
export async function compressImage(file: File, maxSide = 1920, quality = 0.85): Promise<{ blob: Blob; ext: string }> {
  const bitmap = await createImageBitmap(file)
  const scale = Math.min(1, maxSide / Math.max(bitmap.width, bitmap.height))
  const width = Math.round(bitmap.width * scale)
  const height = Math.round(bitmap.height * scale)

  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('Canvas is not available')
  ctx.drawImage(bitmap, 0, 0, width, height)
  bitmap.close()

  const encode = (type: string) =>
    new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, quality))
  const webp = await encode('image/webp')
  if (webp && webp.type === 'image/webp') return { blob: webp, ext: 'webp' }
  const jpeg = await encode('image/jpeg')
  if (!jpeg) throw new Error('Could not encode the image')
  return { blob: jpeg, ext: 'jpg' }
}

/**
 * Like compressImage, but smaller and rougher until the file fits in `maxBytes` (browsers that can't make
 * a WebP save a much bigger JPEG).
 */
export async function compressToFit(file: File, maxBytes: number): Promise<{ blob: Blob; ext: string }> {
  for (const [side, quality] of [[1600, 0.85], [1400, 0.75], [1100, 0.65]] as const) {
    const out = await compressImage(file, side, quality)
    if (out.blob.size <= maxBytes) return out
  }
  throw new Error('The image is too large')
}

export const ACCEPTED_IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/webp']

/**
 * Calling card sizes (15:4, like the SVG cards' 600×160 viewBox). The large file covers the widest
 * place a card shows (the full-bleed player page hero, 1280–1920 CSS px under a dark wash) and the
 * card frame on retina screens; the small one is for list rows, the account menu and phones at 1×–2×.
 * Both are WebP at q 0.82: about 120–250 KB and 35–70 KB for photo-like art.
 */
export const CARD_SIZES = { large: { width: 1920, height: 512 }, small: { width: 960, height: 256 } } as const

async function encodeCanvas(canvas: HTMLCanvasElement, quality: number): Promise<{ blob: Blob; ext: string }> {
  const encode = (type: string) => new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, quality))
  const webp = await encode('image/webp')
  if (webp && webp.type === 'image/webp') return { blob: webp, ext: 'webp' }
  const jpeg = await encode('image/jpeg')
  if (!jpeg) throw new Error('Could not encode the image')
  return { blob: jpeg, ext: 'jpg' }
}

/** The 15:4 crop of a `w`×`h` image, centered, with `focusY` (0 top … 1 bottom) for tall images. */
export function bannerCrop(w: number, h: number, focusY = 0.5): { sx: number; sy: number; sw: number; sh: number } {
  if (w / h > CARD_RATIO) {
    const sw = Math.round(h * CARD_RATIO)
    return { sx: Math.round((w - sw) / 2), sy: 0, sw, sh: h }
  }
  const sh = Math.round(w / CARD_RATIO)
  const f = Math.min(1, Math.max(0, focusY))
  return { sx: 0, sy: Math.round((h - sh) * f), sw: w, sh }
}

/**
 * Turns an upload into a calling card: crops it to 15:4 (centered; `focusY` picks the band of a tall
 * image), then renders the large and small WebP files. Never upscales past the source; `soft` is true
 * when the source crop is narrower than the large size, so the form can warn about blur.
 */
export async function renderCallingCard(
  file: File,
  focusY = 0.5,
): Promise<{ large: { blob: Blob; ext: string }; small: { blob: Blob; ext: string }; soft: boolean }> {
  const bitmap = await createImageBitmap(file)
  const crop = bannerCrop(bitmap.width, bitmap.height, focusY)
  try {
    const large = await encodeCanvas(drawCard(bitmap, crop, CARD_SIZES.large.width), 0.82)
    const small = await encodeCanvas(drawCard(bitmap, crop, CARD_SIZES.small.width), 0.8)
    return { large, small, soft: crop.sw < CARD_SIZES.large.width }
  } finally {
    bitmap.close()
  }
}

/**
 * The still small file for an animated card: its first frame (all the canvas sees) at 960×256.
 * Lists (`still`) and reduced motion show it; the animated original is uploaded untouched.
 */
export async function renderCardPoster(file: File): Promise<{ blob: Blob; ext: string }> {
  const bitmap = await createImageBitmap(file)
  try {
    return await encodeCanvas(drawCard(bitmap, bannerCrop(bitmap.width, bitmap.height), CARD_SIZES.small.width), 0.8)
  } finally {
    bitmap.close()
  }
}

function drawCard(bitmap: ImageBitmap, crop: ReturnType<typeof bannerCrop>, maxWidth: number): HTMLCanvasElement {
  const width = Math.min(maxWidth, crop.sw)
  const height = Math.round(width / CARD_RATIO)
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('Canvas is not available')
  ctx.imageSmoothingQuality = 'high'
  ctx.drawImage(bitmap, crop.sx, crop.sy, crop.sw, crop.sh, 0, 0, width, height)
  return canvas
}

/** The side of an achievement picture, in px. */
export const ART_SIZE = 512

/**
 * An achievement picture: the whole image centered in a 512×512 square. Anything see-through stays
 * see-through, so browsers that can't make a WebP (Safari) save a PNG, never a JPEG.
 */
export async function renderAchievementArt(file: File): Promise<{ blob: Blob; ext: string }> {
  const bitmap = await createImageBitmap(file)
  try {
    const canvas = document.createElement('canvas')
    canvas.width = canvas.height = ART_SIZE
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('Canvas is not available')
    const scale = ART_SIZE / Math.max(bitmap.width, bitmap.height)
    const w = bitmap.width * scale
    const h = bitmap.height * scale
    ctx.imageSmoothingQuality = 'high'
    ctx.drawImage(bitmap, (ART_SIZE - w) / 2, (ART_SIZE - h) / 2, w, h)
    // Asked for a type it can't make, the canvas gives a PNG instead.
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/webp', 0.9))
    if (!blob) throw new Error('Could not encode the image')
    return { blob, ext: blob.type === 'image/webp' ? 'webp' : 'png' }
  } finally {
    bitmap.close()
  }
}
