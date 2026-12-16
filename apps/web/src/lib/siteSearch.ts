/**
 * Loose matching for the site search (SiteSearch): ignores case, spaces, symbols and accents, reads
 * stylized letters (𝗣𝗼𝗽𝘇) and number-for-letter spellings (p0pz), and forgives a typo or two.
 */
export interface SearchTeam {
  id: string
  name: string
  tag: string
  logoUrl: string | null
  seasonId: string
  /** Set for teams from a season that isn't running. */
  pastSeason: string | null
}
export interface SearchPlayer {
  id: string
  name: string
  discordUsername: string | null
  activisionId: string | null
  avatarUrl: string | null
  callingCard: string | null
  team: { name: string; tag: string } | null
}
export interface SearchResults {
  teams: SearchTeam[]
  players: SearchPlayer[]
}

export const MAX_TEAMS = 5
export const MAX_PLAYERS = 8

/** Letters Unicode doesn't split into a plain letter and an accent. */
const PLAIN: Record<string, string> = { ø: 'o', ł: 'l', đ: 'd', ħ: 'h', ŧ: 't', ı: 'i', ß: 'ss', æ: 'ae', œ: 'oe' }

/** Letters and digits only, lower case, plain forms (Øki and ÜŁTRÎX become oki and ultrix). */
export function normalize(s: string): string {
  return s
    .normalize('NFKD')
    .toLowerCase()
    .replace(/[øłđħŧıßæœ]/g, (c) => PLAIN[c] ?? c)
    .replace(/[^\p{L}\p{N}]/gu, '')
}

const LOOKALIKES: Record<string, string> = { 0: 'o', 1: 'i', l: 'i', 3: 'e', 4: 'a', 5: 's', 7: 't', 8: 'b' }
const fold = (s: string) => s.replace(/[01l34578]/g, (c) => LOOKALIKES[c] ?? c)

/** Fewest edits (a swap of neighbors counts as one) that turn `q` into some part of `text`. */
export function partialDistance(q: string, text: string): number {
  let before: number[] = []
  let prev = new Array<number>(text.length + 1).fill(0)
  for (let i = 1; i <= q.length; i++) {
    const row = [i]
    for (let j = 1; j <= text.length; j++) {
      const same = q[i - 1] === text[j - 1]
      let d = Math.min(prev[j]! + 1, row[j - 1]! + 1, prev[j - 1]! + (same ? 0 : 1))
      if (i > 1 && j > 1 && q[i - 1] === text[j - 2] && q[i - 2] === text[j - 1]) d = Math.min(d, before[j - 2]! + 1)
      row.push(d)
    }
    before = prev
    prev = row
  }
  return Math.min(...prev)
}

const typosAllowed = (length: number) => (length < 4 ? 0 : length < 7 ? 1 : 2)

/** How well a query fits one piece of text: 0 (no) to 100 (the same). */
export function matchScore(query: string, text: string | null | undefined): number {
  const q = normalize(query)
  const t = normalize(text ?? '')
  if (!q || !t) return 0
  if (t === q) return 100
  if (t.startsWith(q)) return 85
  // One letter would match nearly everything, so it only counts at the start.
  if (q.length === 1) return 0
  const words = (text ?? '').split(/[^\p{L}\p{N}]+/u).map(normalize)
  if (words.some((w) => w.startsWith(q))) return 75
  if (t.includes(q)) return 65
  if (fold(t).includes(fold(q))) return 55
  // "reapers carolina" finds Carolina Reapers.
  const parts = query.split(/\s+/).map(normalize).filter(Boolean)
  if (parts.length > 1 && parts.every((p) => t.includes(p))) return 50
  const allowed = typosAllowed(q.length)
  if (allowed) {
    const d = partialDistance(fold(q), fold(t))
    if (d <= allowed) return 40 - d * 8
  }
  return 0
}

const best = (query: string, texts: (string | null | undefined)[]) => Math.max(0, ...texts.map((t) => matchScore(query, t)))

function rank<T extends { name: string }>(items: T[], score: (item: T) => number, max: number): T[] {
  return items
    .map((item) => ({ item, score: score(item) }))
    .filter((r) => r.score > 0)
    .sort((a, b) => b.score - a.score || a.item.name.localeCompare(b.item.name))
    .slice(0, max)
    .map((r) => r.item)
}

/** How well a team fits a query (name or tag). */
export function scoreTeam(query: string, t: Pick<SearchTeam, 'name' | 'tag'>): number {
  return best(query, [t.tag, t.name])
}

/** How well a player fits a query: their own name first; a team's name also finds its players. */
export function scorePlayer(query: string, p: Pick<SearchPlayer, 'discordUsername' | 'activisionId' | 'team'>): number {
  const own = best(query, [p.discordUsername, p.activisionId?.replace(/#\d+$/, ''), p.activisionId])
  // Below anyone whose own name fits.
  const viaTeam = p.team ? best(query, [p.team.name, p.team.tag]) : 0
  return Math.max(own, viaTeam >= 65 ? viaTeam / 4 : 0)
}

export function searchSite(query: string, index: SearchResults): SearchResults {
  return {
    // This season's teams come before a past season's at the same score.
    teams: rank(index.teams, (t) => best(query, [t.name, t.tag]) - (t.pastSeason ? 0.5 : 0), MAX_TEAMS),
    players: rank(index.players, (p) => scorePlayer(query, p), MAX_PLAYERS),
  }
}
