import { describe, expect, it } from 'vitest'
import { filterTokens, findBlockedTerm, termPattern, type BlockedTerm } from '../commentFilter'

// A few of the seeded terms (the same cases as supabase/tests/match_comments_test.sql).
const terms: BlockedTerm[] = [
  { term: 'nigger', wholeWord: false },
  { term: 'nigga', wholeWord: false },
  { term: 'faggot', wholeWord: false },
  { term: 'fag', wholeWord: true },
  { term: 'spic', wholeWord: true },
  { term: 'coon', wholeWord: true },
  { term: 'paki', wholeWord: true },
]
const blocked = (s: string) => findBlockedTerm(s, terms) !== null

describe('filterTokens', () => {
  it('lowers, strips accents and symbols, folds lookalikes and joins spaced letters', () => {
    // l reads as i (like 1 and |), so "hello" becomes "heiio".
    expect(filterTokens('Héllo,  W0RLD!')).toEqual(['heiio', 'worid'])
    expect(filterTokens('f a g')).toEqual(['fag'])
    expect(filterTokens('a b cd e f')).toEqual(['ab', 'cd', 'ef'])
    expect(filterTokens('$pic!')).toEqual(['spic'])
    expect(filterTokens('6-2 GG')).toEqual(['gg'])
  })
})

describe('termPattern', () => {
  it('lets each letter repeat', () => {
    expect(termPattern('coon')).toBe('c+o+o+n+')
  })
})

describe('findBlockedTerm', () => {
  it('catches slurs in disguise', () => {
    for (const s of ['N i g g e r', 'n1gg3r lol', 'you f.a.g', '$pic!', 'ＦＡＧ', 'nіgger', 'niiiiggggaaa', '𝗳𝗮𝗴𝗴𝗼𝘁', 'fags', 'n1gg@']) {
      expect(blocked(s), s).toBe(true)
    }
  })
  it('lets swearing and innocent words through', () => {
    for (const s of ['what the fuck, that was shit', 'spicy food in Niger and Nigeria', 'capture the flag', 'Pakistan', 'GG ez 6-2', 'raccoon city']) {
      expect(blocked(s), s).toBe(false)
    }
  })
  it('names the term it found', () => {
    expect(findBlockedTerm('dirty spics', terms)).toBe('spic')
    expect(findBlockedTerm('nothing here', [])).toBeNull()
  })
})
