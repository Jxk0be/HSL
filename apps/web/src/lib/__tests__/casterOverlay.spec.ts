import { describe, expect, it } from 'vitest'
import { cleanOverlayName, DEFAULT_OVERLAY, fitText, overlayOptions, overlayPath, parseSavedOverlay, type OverlayOptions } from '@/lib/casterOverlay'

const roundTrip = (o: OverlayOptions) => overlayOptions(Object.fromEntries(new URL(overlayPath('u1', o), 'https://x.test').searchParams))

describe('overlay link', () => {
  it('leaves the defaults out', () => {
    expect(overlayPath('u1', DEFAULT_OVERLAY)).toBe('/overlay/caster/u1')
  })
  it('carries every option there and back', () => {
    const o: OverlayOptions = { name: 'Jay & Co #1', showTeam: false, size: 'compact' }
    expect(roundTrip(o)).toEqual(o)
    expect(roundTrip(DEFAULT_OVERLAY)).toEqual(DEFAULT_OVERLAY)
  })
  it('falls back on odd values', () => {
    expect(overlayOptions({ name: ['a', 'b'], size: 'huge', team: 'x' })).toEqual(DEFAULT_OVERLAY)
  })
})

describe('cleanOverlayName', () => {
  it('keeps one line of at most 24 characters', () => {
    expect(cleanOverlayName('  a\n\tb  ')).toBe('a b')
    expect([...cleanOverlayName('🔥'.repeat(30))]).toHaveLength(24)
  })
})

describe('parseSavedOverlay', () => {
  it('reads saved choices and survives junk', () => {
    expect(parseSavedOverlay('{"name":"Jay","showTeam":false,"size":"compact"}')).toEqual({ name: 'Jay', showTeam: false, size: 'compact' })
    for (const raw of [null, '', '{', 'null', '3']) expect(parseSavedOverlay(raw)).toEqual(DEFAULT_OVERLAY)
  })
})

describe('fitText', () => {
  const measure = (t: string, px: number) => [...t].length * px * 0.5
  it('keeps short text, shrinks long text, then shortens it', () => {
    expect(fitText('ABCD', 60, 40, 500, measure)).toEqual({ text: 'ABCD', px: 60, width: 120 })
    expect(fitText('A'.repeat(20), 60, 40, 500, measure)).toMatchObject({ text: 'A'.repeat(20), px: 50 })
    const cut = fitText('A'.repeat(40), 60, 40, 500, measure)
    expect(cut.px).toBe(40)
    expect(cut.text.endsWith('…')).toBe(true)
    expect(cut.width).toBeLessThanOrEqual(500)
  })
})
