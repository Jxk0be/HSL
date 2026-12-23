import { describe, expect, it } from 'vitest'
import bundled from '../../../../../rules/rulebook.md?raw'
import summaryFile from '../../../../../rules/discord-summary.md?raw'
import { ruleChanges, rulesSummary, ruleText } from '@/lib/ruleChanges'
import { parseRulebook } from '@/lib/rulebook'

const book = (entries: string, rules = '**1.1** A rule.') => `# Rules\n\nIntro.\n\nRecent changes:\n\n${entries}\n\n## 1. General\n\n${rules}\n\n- **Bold** list item in a rule\n`

describe('ruleChanges', () => {
  it('reads each entry and leaves lists inside the rules alone', () => {
    const c = ruleChanges(book('- **Dec 23, 2026** Matches are best of 5 (5.3, 8.2).\n- **Dec 3, 2026** Rulebook adopted.'))
    expect(c).toEqual([
      { id: 'Dec 23, 2026|5.3,8.2', date: 'Dec 23, 2026', text: 'Matches are best of 5 (5.3, 8.2).' },
      { id: 'Dec 3, 2026|Rulebook adopted.', date: 'Dec 3, 2026', text: 'Rulebook adopted.' },
    ])
  })

  it('keeps the same id when the wording is fixed, and a new one for another rule', () => {
    const id = (t: string) => ruleChanges(book(`- **Dec 23, 2026** ${t}`))[0]!.id
    expect(id('Matchs are best of 5 (5.3).')).toBe(id('Matches are now best of 5 (5.3).'))
    expect(id('Changed (5.3).')).not.toBe(id('Changed (5.4).'))
  })

  it('joins wrapped lines, drops markdown and reads Windows line endings', () => {
    const c = ruleChanges(book('- **Dec 23, 2026** See the [Map pool](/maps) and\n  `/schedule` (6.3).').replace(/\n/g, '\r\n'))
    expect(c[0]!.text).toBe('See the Map pool and /schedule (6.3).')
  })

  it('finds the same entries in the real rulebook as the Rules page, each with its own id', () => {
    const c = ruleChanges(bundled)
    expect(c.map((x) => x.date)).toEqual(parseRulebook(bundled).changes.map((x) => x.date))
    expect(new Set(c.map((x) => x.id)).size).toBe(c.length)
  })
})

describe('ruleText', () => {
  it('changes with the rules but not with the change list, comments or spacing', () => {
    const a = ruleText(book('- **Dec 3, 2026** Adopted.'))
    expect(ruleText(book('- **Dec 4, 2026** Something else.', '**1.1**  A rule.\n\n<!-- TODO -->'))).toBe(a)
    expect(ruleText(book('- **Dec 3, 2026** Adopted.', '**1.1** Another rule.'))).not.toBe(a)
  })
})

describe('rulesSummary', () => {
  it('splits the file at its headings and drops comments', () => {
    expect(rulesSummary('<!-- # note -->\r\n# One\r\nText\r\n\r\n# Two\r\n**A**\r\n- b\r\n')).toEqual([
      { title: 'One', body: 'Text' },
      { title: 'Two', body: '**A**\n- b' },
    ])
  })

  it('quotes only rules the rulebook has, in messages Discord accepts', () => {
    const parts = rulesSummary(summaryFile)
    expect(parts.length).toBeGreaterThan(2)
    const numbers = new Set([...bundled.matchAll(/^\*\*(\d+\.\d+)\*\*/gm)].map((m) => m[1]))
    for (const p of parts) {
      expect(p.body.length, p.title).toBeLessThan(3000)
      // Rule numbers are in parentheses: "(6.1–6.3)".
      const cited = [...p.body.matchAll(/\(([^)]*\d+\.\d+[^)]*)\)/g)].flatMap((m) => m[1]!.match(/\d+\.\d+/g) ?? [])
      for (const n of cited) expect(numbers.has(n), `${p.title}: ${n}`).toBe(true)
    }
  })
})
