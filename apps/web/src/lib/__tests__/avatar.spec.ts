import { describe, expect, it } from 'vitest'
import { largeAvatar } from '@/lib/avatar'

describe('largeAvatar', () => {
  it('asks Discord for a bigger file', () => {
    expect(largeAvatar('https://cdn.discordapp.com/avatars/1/abc.png')).toBe('https://cdn.discordapp.com/avatars/1/abc.webp?size=512')
    expect(largeAvatar('https://cdn.discordapp.com/avatars/1/abc.png?size=64', 256)).toBe('https://cdn.discordapp.com/avatars/1/abc.webp?size=256')
  })
  it('keeps animated avatars animated', () => {
    expect(largeAvatar('https://cdn.discordapp.com/avatars/1/a_abc.gif')).toBe('https://cdn.discordapp.com/avatars/1/a_abc.gif?size=512')
  })
  it('leaves other URLs alone', () => {
    for (const u of ['https://cdn.discordapp.com/embed/avatars/0.png', 'https://example.com/a.png']) expect(largeAvatar(u)).toBe(u)
  })
})
