import { describe, expect, it } from 'vitest'
import { slantedPanels } from '../mapArt'

describe('slantedPanels', () => {
  it('fills the box with one straight panel for a single map', () => {
    expect(slantedPanels(1)).toEqual([{ left: 0, width: 100, clip: 'polygon(0% 0, 100% 0, 100% 100%, 0% 100%)' }])
    expect(slantedPanels(0)).toEqual([])
  })
  it('overlaps neighbors by the slant and reaches both edges', () => {
    const [a, b, c] = slantedPanels(3, 6, 0)
    expect(a!.left).toBe(0)
    expect(a!.left + a!.width - b!.left).toBeCloseTo(6)
    expect(c!.left + c!.width).toBeCloseTo(100)
  })
})
