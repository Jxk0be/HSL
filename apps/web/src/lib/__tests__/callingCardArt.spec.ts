import { describe, expect, it } from 'vitest'
import { cardArtLayout, isUploadedCardId } from '../callingCardArt'
import { bannerCrop } from '../image'

describe('cardArtLayout', () => {
  it('waits for a measurement', () => {
    expect(cardArtLayout(0, 0, true)).toEqual({ mode: 'fill', drawWidth: 0 })
  })
  it('fills the 15:4 card frame', () => {
    expect(cardArtLayout(343, 91.5, false)).toEqual({ mode: 'fill', drawWidth: 343 })
  })
  it('covers wide backdrops (list rows, desktop hero)', () => {
    expect(cardArtLayout(320, 40, true)).toEqual({ mode: 'fill', drawWidth: 320 })
    expect(cardArtLayout(1280, 260, true)).toEqual({ mode: 'fill', drawWidth: 1280 })
  })
  it('draws wider than the box when the box is taller than 15:4', () => {
    expect(cardArtLayout(300, 100, true)).toEqual({ mode: 'fill', drawWidth: 375 })
  })
  it('uses a top banner in tall boxes (phone hero, stacked podium)', () => {
    expect(cardArtLayout(375, 420, true)).toEqual({ mode: 'banner', drawWidth: 375 })
    expect(cardArtLayout(343, 170, true)).toEqual({ mode: 'banner', drawWidth: 343 })
  })
  it('never crops the card in page heroes', () => {
    expect(cardArtLayout(2000, 317, true, true)).toEqual({ mode: 'side', drawWidth: 1189 })
    expect(cardArtLayout(1200, 320, true, true)).toEqual({ mode: 'side', drawWidth: 1200 })
    expect(cardArtLayout(1280, 450, true, true)).toEqual({ mode: 'banner', drawWidth: 1280 })
    expect(cardArtLayout(375, 600, true, true)).toEqual({ mode: 'banner', drawWidth: 375 })
  })
})

describe('bannerCrop', () => {
  it('crops the sides of a wide image', () => {
    expect(bannerCrop(1920, 400)).toEqual({ sx: 210, sy: 0, sw: 1500, sh: 400 })
  })
  it('crops a 16:9 screenshot to a centered band', () => {
    expect(bannerCrop(1920, 1080)).toEqual({ sx: 0, sy: 284, sw: 1920, sh: 512 })
  })
  it('moves the band with focusY', () => {
    expect(bannerCrop(1920, 1080, 0).sy).toBe(0)
    expect(bannerCrop(1920, 1080, 1).sy).toBe(568)
  })
  it('keeps an exact 15:4 image whole', () => {
    expect(bannerCrop(1920, 512)).toEqual({ sx: 0, sy: 0, sw: 1920, sh: 512 })
  })
})

describe('isUploadedCardId', () => {
  it('tells uploaded ids from built-in ones', () => {
    expect(isUploadedCardId('3f2b8c1e-0a4d-4e7b-9c1a-2b3c4d5e6f70')).toBe(true)
    expect(isUploadedCardId('the-order')).toBe(false)
    expect(isUploadedCardId(null)).toBe(false)
  })
})
