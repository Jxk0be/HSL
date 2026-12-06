/**
 * Reads a WebP file's header without decoding it (pure, tested in __tests__/webp.spec.ts).
 *
 * A WebP is a RIFF container: "RIFF" <size> "WEBP", then chunks of <fourcc> <size LE> <data>
 * (padded to an even length). Animated files carry a "VP8X" chunk with the animation flag (0x02)
 * plus an "ANIM" chunk and one "ANMF" chunk per frame. The canvas only ever sees the first frame,
 * so the calling card upload needs this to keep animated cards as they are.
 */
export interface WebpInfo {
  width: number
  height: number
  animated: boolean
  /** ANMF chunks found (0 for a still image). */
  frames: number
}

const ascii = (b: Uint8Array, at: number) => String.fromCharCode(b[at] ?? 0, b[at + 1] ?? 0, b[at + 2] ?? 0, b[at + 3] ?? 0)
const u24 = (b: Uint8Array, at: number) => (b[at] ?? 0) | ((b[at + 1] ?? 0) << 8) | ((b[at + 2] ?? 0) << 16)
const u32 = (b: Uint8Array, at: number) => (u24(b, at) | ((b[at + 3] ?? 0) << 24)) >>> 0

/** Header facts for a WebP, or null when the bytes aren't a WebP. */
export function webpInfo(bytes: Uint8Array): WebpInfo | null {
  if (bytes.length < 20 || ascii(bytes, 0) !== 'RIFF' || ascii(bytes, 8) !== 'WEBP') return null
  let width = 0
  let height = 0
  let animated = false
  let frames = 0
  let at = 12
  while (at + 8 <= bytes.length) {
    const tag = ascii(bytes, at)
    const size = u32(bytes, at + 4)
    const data = at + 8
    if (tag === 'VP8X' && data + 10 <= bytes.length) {
      if (((bytes[data] ?? 0) & 0x02) !== 0) animated = true
      width = u24(bytes, data + 4) + 1
      height = u24(bytes, data + 7) + 1
    } else if (tag === 'ANIM') {
      animated = true
    } else if (tag === 'ANMF') {
      frames++
    } else if (tag === 'VP8 ' && !width && data + 10 <= bytes.length) {
      // Lossy: 3-byte frame tag, start code 9d 01 2a, then 14-bit width and height.
      width = ((bytes[data + 6] ?? 0) | ((bytes[data + 7] ?? 0) << 8)) & 0x3fff
      height = ((bytes[data + 8] ?? 0) | ((bytes[data + 9] ?? 0) << 8)) & 0x3fff
    } else if (tag === 'VP8L' && !width && data + 5 <= bytes.length) {
      // Lossless: signature 0x2f, then 14 bits width - 1 and 14 bits height - 1.
      const bits = u32(bytes, data + 1)
      width = (bits & 0x3fff) + 1
      height = ((bits >>> 14) & 0x3fff) + 1
    }
    at = data + size + (size % 2)
  }
  if (frames > 0) animated = true
  return { width, height, animated, frames }
}

/** True for an animated WebP (ANIM / ANMF chunk or the VP8X animation flag). */
export function isAnimatedWebp(bytes: Uint8Array): boolean {
  return webpInfo(bytes)?.animated ?? false
}
