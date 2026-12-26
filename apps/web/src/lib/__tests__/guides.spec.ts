import { describe, expect, it, vi } from 'vitest'
import rulebook from '../../../../../rules/rulebook.md?raw'
import { navGroups, site } from '@/config/site'
import { findGuide, formatLength, guideLength, guidePoster, guides, guideVideo, nextGuide } from '@/content/guides'
import { parseRulebook } from '@/lib/rulebook'
import { router } from '@/router'

// The router pulls in the auth store, and CI has no Supabase keys.
vi.mock('@/lib/supabase', () => ({ supabase: {} }))

const files = Object.keys(import.meta.glob('../../../public/guides/*')).map((f) => f.replace('../../../public', ''))

const filmed = guides.filter((g) => !g.written)

describe('guides', () => {
  it.each(filmed.map((g) => [g.slug, g] as const))('%s has its video, its picture and a length', (_, g) => {
    expect(files).toContain(guideVideo(g))
    expect(files).toContain(guidePoster(g))
    expect(guideLength(g)).not.toBe('0:00')
  })

  it('has no video without a guide', () => {
    expect(files.length).toBe(filmed.length * 2)
  })

  it('has a guide or rulebook section behind every link in the Rules menu', () => {
    const sections = new Set(parseRulebook(rulebook).sections.map((s) => s.number))
    const links = navGroups.flatMap((g) => g.lists ?? []).flatMap((l) => l.links)
    expect(links.length).toBeGreaterThan(0)
    for (const { to } of links) {
      const ok = to.startsWith('/rules#') ? sections.has(to.slice(7)) : findGuide(to.replace('/guides/', '')) !== null
      expect(ok, to).toBe(true)
    }
  })

  it('links to rules that exist', () => {
    const sections = new Set(parseRulebook(rulebook).sections.map((s) => s.number))
    for (const r of guides.flatMap((g) => g.rules)) expect(r.includes('.') ? rulebook.includes(`**${r}**`) : sections.has(r), r).toBe(true)
  })

  it('has working links in every guide without a video', () => {
    for (const g of guides.filter((x) => x.written)) {
      for (const s of g.steps) expect(s.links?.length, `${g.slug}: ${s.title}`).toBeGreaterThan(0)
      for (const { to } of g.steps.flatMap((s) => s.links ?? [])) {
        // The Discord invite isn't a page (and isn't set in CI).
        if (to === site.discordInviteUrl) continue
        const { matched, hash } = router.resolve(to)
        expect(matched.length > 0 && !matched.some((m) => m.path.includes('(.*)')), to).toBe(true)
        if (hash) expect(rulebook.includes(hash.includes('.') ? `**${hash.slice(1)}**` : `## ${hash.slice(1)}. `), to).toBe(true)
      }
    }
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
