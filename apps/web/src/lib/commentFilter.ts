/**
 * The match comment word filter, for instant feedback while typing. Mirrors `comment_tokens()`,
 * `comment_term_pattern()` and `comment_blocked()` in the `match_comments` migration; the database
 * has the final say. Terms come from the public `comment_blocked_terms` table.
 */
export interface BlockedTerm {
  term: string
  /** Only as a whole word (plus s/z/es); otherwise anywhere once spaces and symbols are gone. */
  wholeWord: boolean
}

/** Letters Unicode doesn't split into a plain letter and an accent, plus Cyrillic lookalikes. */
const PLAIN: Record<string, string> = {
  ø: 'o', ł: 'l', đ: 'd', ħ: 'h', ŧ: 't', ı: 'i',
  а: 'a', е: 'e', о: 'o', р: 'p', с: 'c', х: 'x', у: 'y', і: 'i', ј: 'j', ԁ: 'd', ɡ: 'g',
}
/** Numbers and symbols that stand in for letters inside a word (`translate(…, '0134578@$!|l', 'oieastbasiii')`). */
const LOOKALIKES: Record<string, string> = {
  0: 'o', 1: 'i', 3: 'e', 4: 'a', 5: 's', 7: 't', 8: 'b', '@': 'a', $: 's', '!': 'i', '|': 'i', l: 'i',
}
const foldLookalikes = (s: string) => s.replace(/[0134578@$!|l]/g, (c) => LOOKALIKES[c] ?? c)

/** The words of a text as the filter reads them (see `comment_tokens()`). */
export function filterTokens(text: string): string[] {
  const plain = text
    .normalize('NFKD')
    .toLowerCase()
    .replace(/[̀-ͯ]/g, '')
    .replace(/ß/g, 'ss')
    .replace(/æ/g, 'ae')
    .replace(/œ/g, 'oe')
    .replace(/[øłđħŧıаеорсхуіјԁɡ]/g, (c) => PLAIN[c] ?? c)
  const out: string[] = []
  let run = ''
  for (const raw of plain.split(/\s+/)) {
    const word = foldLookalikes(raw.replace(/^[^a-z0-9@$]+|[^a-z0-9@$]+$/g, '')).replace(/[^a-z]/g, '')
    if (!word) continue
    if (word.length === 1) {
      run += word
    } else {
      if (run) out.push(run)
      run = ''
      out.push(word)
    }
  }
  if (run) out.push(run)
  return out
}

/** "nigger" → "n+i+g+g+e+r+" (each letter may repeat). */
export function termPattern(term: string): string {
  return foldLookalikes(term.toLowerCase())
    .replace(/[^a-z]/g, '')
    .replace(/[a-z]/g, '$&+')
}

/** The first blocked term in the text, or null. */
export function findBlockedTerm(text: string, terms: readonly BlockedTerm[]): string | null {
  const tokens = filterTokens(text)
  const all = tokens.join('')
  for (const t of terms) {
    const pattern = termPattern(t.term)
    if (!pattern) continue
    if (t.wholeWord) {
      const re = new RegExp(`^${pattern}(s|z|es)?$`)
      if (tokens.some((w) => re.test(w))) return t.term
    } else if (new RegExp(pattern).test(all)) {
      return t.term
    }
  }
  return null
}
