import { describe, expect, it } from 'vitest'
import { shortGamertag } from '../players'

describe('shortGamertag', () => {
  it('drops the #number', () => {
    expect(shortGamertag('cowboy27#8440967')).toBe('cowboy27')
  })
  it('leaves other names alone', () => {
    expect(shortGamertag('LH Guest')).toBe('LH Guest')
    expect(shortGamertag('a#b')).toBe('a#b')
    expect(shortGamertag('#123')).toBe('#123')
  })
})
