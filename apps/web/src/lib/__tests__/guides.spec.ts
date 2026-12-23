import { describe, expect, it } from 'vitest'
import rulebook from '../../../../../rules/rulebook.md?raw'
import { findGuide, formatLength, guideLength, guidePoster, guides, guideVideo, nextGuide } from '@/content/guides'
import { parseRulebook } from '@/lib/rulebook'

const files = Object.keys(import.meta.glob('../../../public/guides/*')).map((f) => f.replace('../../../public', ''))

describe('guides', () => {
  it.each(guides.map((g) => [g.slug, g] as const))('%s has its video, its picture and a length', (_, g) => {
    expect(files).toContain(guideVideo(g))
    expect(files).toContain(guidePoster(g))
    expect(guideLength(g)).not.toBe('0:00')
  })

  it('has no video without a guide', () => {
    expect(files.length).toBe(guides.length * 2)
  })

  it('links to rules that exist', () => {
    const sections = new Set(parseRulebook(rulebook).sections.map((s) => s.number))
    for (const r of guides.flatMap((g) => g.rules)) expect(r.includes('.') ? rulebook.includes(`**${r}**`) : sections.has(r), r).toBe(true)
  })

  it('goes through every guide and back to the first', () => {
    expect(new Set(guides.map((g) => g.slug)).size).toBe(guides.length)
    expect(nextGuide(guides[0]!.slug)).toBe(guides[1])
    expect(nextGuide(guides.at(-1)!.slug)).toBe(guides[0])
    expect(nextGuide('nope')).toBeNull()
    expect(findGuide('nope')).toBeNull()
  })

  it('writes lengths as minutes and seconds', () => {
    expect(formatLength(47)).toBe('0:47')
    expect(formatLength(65)).toBe('1:05')
  })
})
