import { describe, expect, it } from 'vitest'
import { isAnimatedWebp, webpInfo } from '../webp'
import {
  animatedCardFileName,
  animatedCardProblem,
  isAnimatedCardSrc,
  MAX_CARD_BYTES,
} from '../callingCardArt'

/** One RIFF chunk: fourcc, little-endian size, data, pad byte when odd. */
function chunk(tag: string, data: number[]): number[] {
  const n = data.length
  const out = [...tag].map((c) => c.charCodeAt(0))
  out.push(n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, (n >> 24) & 0xff, ...data)
  if (n % 2) out.push(0)
  return out
}
function riff(...chunks: number[][]): Uint8Array {
  const body = [...'WEBP'].map((c) => c.charCodeAt(0)).concat(...chunks)
  const n = body.length
  return new Uint8Array([...[...'RIFF'].map((c) => c.charCodeAt(0)), n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, (n >> 24) & 0xff, ...body])
}
const u24 = (v: number) => [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff]
/** VP8X: flags byte, 3 reserved, canvas width - 1, height - 1 (24-bit each). */
const vp8x = (flags: number, w: number, h: number) => chunk('VP8X', [flags, 0, 0, 0, ...u24(w - 1), ...u24(h - 1)])
/** Lossy VP8 key frame header: frame tag, start code, 14-bit width/height. */
const vp8 = (w: number, h: number) => chunk('VP8 ', [0x30, 0x01, 0x00, 0x9d, 0x01, 0x2a, w & 0xff, (w >> 8) & 0x3f, h & 0xff, (h >> 8) & 0x3f])
/** Lossless VP8L: signature, then width - 1 and height - 1 in 14 bits each. */
function vp8l(w: number, h: number): number[] {
  const bits = ((w - 1) | ((h - 1) << 14)) >>> 0
  return chunk('VP8L', [0x2f, bits & 0xff, (bits >> 8) & 0xff, (bits >> 16) & 0xff, (bits >>> 24) & 0xff])
}

describe('webpInfo', () => {
  it('rejects non-WebP bytes', () => {
    expect(webpInfo(new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))).toBeNull()
    expect(webpInfo(new Uint8Array(4))).toBeNull()
    expect(isAnimatedWebp(new Uint8Array(0))).toBe(false)
  })
  it('reads a simple lossy WebP as still', () => {
    expect(webpInfo(riff(vp8(1920, 512)))).toEqual({ width: 1920, height: 512, animated: false, frames: 0 })
  })
  it('reads a simple lossless WebP as still', () => {
    expect(webpInfo(riff(vp8l(960, 256)))).toEqual({ width: 960, height: 256, animated: false, frames: 0 })
  })
  it('reads an extended still WebP (alpha flag only)', () => {
    const info = webpInfo(riff(vp8x(0x10, 1920, 512), chunk('ALPH', [0]), vp8(1920, 512)))
    expect(info).toEqual({ width: 1920, height: 512, animated: false, frames: 0 })
  })
  it('detects the VP8X animation flag', () => {
    expect(webpInfo(riff(vp8x(0x02, 1920, 512)))?.animated).toBe(true)
  })
  it('detects ANIM and counts ANMF frames, skipping odd-sized chunks', () => {
    const frame = chunk('ANMF', [1, 2, 3, 4, 5])
    const info = webpInfo(riff(vp8x(0x00, 1500, 400), chunk('ANIM', [0, 0, 0, 0, 0, 0]), frame, frame, frame))
    expect(info).toEqual({ width: 1500, height: 400, animated: true, frames: 3 })
  })
  it('treats ANMF frames without the flag as animated', () => {
    expect(isAnimatedWebp(riff(vp8x(0, 1920, 512), chunk('ANMF', [0, 0])))).toBe(true)
  })
  it('survives a truncated file', () => {
    const full = riff(vp8x(0x02, 1920, 512), chunk('ANIM', [0, 0, 0, 0, 0, 0]))
    expect(webpInfo(full.slice(0, 24))?.animated).toBe(false)
    expect(webpInfo(full.slice(0, 32))?.animated).toBe(true)
  })
})

describe('animated calling cards', () => {
  it('accepts 15:4 within 1%', () => {
    expect(animatedCardProblem(1920, 512, 1_500_000)).toBeNull()
    expect(animatedCardProblem(1000, 267, 100_000)).toBeNull()
  })
  it('refuses other shapes, since they are not cropped', () => {
    expect(animatedCardProblem(1920, 1080, 100_000)).toMatch(/15:4.*1920 × 1080/)
    expect(animatedCardProblem(0, 0, 100)).toMatch(/size/)
  })
  it('refuses files over the bucket limit', () => {
    expect(animatedCardProblem(1920, 512, MAX_CARD_BYTES)).toBeNull()
    expect(animatedCardProblem(1920, 512, MAX_CARD_BYTES + 1)).toMatch(/2 MB/)
  })
  it('marks animated originals by file name', () => {
    const name = animatedCardFileName(1733500000000)
    expect(name).toBe('card-1733500000000-anim.webp')
    const base = 'https://x.supabase.co/storage/v1/object/public/calling-cards/0b6c5c55-0000-4000-8000-000000000000/'
    expect(isAnimatedCardSrc(base + name)).toBe(true)
    expect(isAnimatedCardSrc(base + name + '?v=2')).toBe(true)
    expect(isAnimatedCardSrc(base + 'card-1733500000000.webp')).toBe(false)
    expect(isAnimatedCardSrc(base + 'card-1733500000000-sm.webp')).toBe(false)
  })
})
