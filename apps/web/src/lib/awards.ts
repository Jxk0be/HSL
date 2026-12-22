/** Season awards: the categories, the ballot's rules and how a nominee reads. The database enforces all of it again. */

export type AwardCategory = 'mvp' | 'best_captain' | 'most_improved' | 'best_sub' | 'all_hsl' | 'caster'

/** In ballot order; `spots` = how many win (and how many you can pick), as award_spots() in the database. */
export const AWARDS: readonly { key: AwardCategory; label: string; about: string; spots: number }[] = [
  { key: 'mvp', label: 'MVP', about: 'The best player of the season. Nominees are the top 5 in K/D.', spots: 1 },
  { key: 'best_captain', label: 'Best Captain', about: 'The captain you would want running your team.', spots: 1 },
  { key: 'most_improved', label: 'Most Improved', about: 'Whose second half of the season beat their first half? Everyone here raised their K/D.', spots: 1 },
  { key: 'best_sub', label: 'Best Sub', about: 'The sub who made the difference when called on.', spots: 1 },
  { key: 'all_hsl', label: 'All-HSL Team', about: 'Build the best four of the season. Pick up to 4.', spots: 4 },
  { key: 'caster', label: 'Caster of the Season', about: 'The voice of the season.', spots: 1 },
]
export const awardLabel = (category: string) => AWARDS.find((a) => a.key === category)?.label ?? 'Award'

export interface AwardFacts {
  maps?: number
  kills?: number
  deaths?: number
  kd?: number
  win_pct?: number
  early?: number
  late?: number
  wins?: number
  losses?: number
  casts?: number
}
export interface AwardNominee {
  id: string
  category: AwardCategory
  division_id: string | null
  /** Null for people without a profile page. */
  user_id: string | null
  name: string
  avatar_url: string | null
  team: { id: string; name: string; tag: string; logo_url: string | null } | null
  facts: AwardFacts
  /** Both null until voting closes. */
  votes: number | null
  result: 'winner' | 'tied' | 'none' | null
  /** Only Staff are sent removed nominees. */
  removed_reason: string | null
}
export interface AwardsPage {
  season_id: string
  season_name: string
  status: 'draft' | 'open' | 'closed'
  closes_at: string | null
  ballots: number
  divisions: { id: string; name: string }[]
  nominees: AwardNominee[]
}
export type AwardBlock = 'self' | 'teammate' | 'division'
export interface MyBallot {
  /** Why this person can't vote; null = they can. */
  problem: string | null
  division_id: string | null
  saved_at: string | null
  votes: string[]
  blocked: Record<string, AwardBlock>
}

export interface AwardGroup {
  key: string
  category: AwardCategory
  label: string
  about: string
  spots: number
  divisionName: string | null
  nominees: AwardNominee[]
}

/** The awards in ballot order, one per division where the season has several. Awards nobody is up for are left out. */
export function awardGroups(page: Pick<AwardsPage, 'nominees' | 'divisions'>, division?: string | null): AwardGroup[] {
  const live = page.nominees.filter((n) => !n.removed_reason)
  return AWARDS.flatMap((a) => {
    const mine = live.filter((n) => n.category === a.key)
    const divisions = [...page.divisions.map((d) => d.id), null].filter((d) => d === null || !division || d === division)
    return divisions.flatMap((d) => {
      const nominees = mine.filter((n) => n.division_id === d)
      if (!nominees.length) return []
      const divisionName = page.divisions.find((x) => x.id === d)?.name ?? null
      return [{ key: `${a.key}:${d ?? ''}`, category: a.key, label: a.label, about: a.about, spots: a.spots, divisionName, nominees }]
    })
  })
}

/** Tapping a nominee: picks them, unpicks them, or (one spot) swaps the pick. A full All-HSL team stays as it is. */
export function togglePick(picks: readonly string[], group: AwardGroup, id: string): string[] {
  if (picks.includes(id)) return picks.filter((p) => p !== id)
  const ids = new Set(group.nominees.map((n) => n.id))
  if (group.spots === 1) return [...picks.filter((p) => !ids.has(p)), id]
  return picks.filter((p) => ids.has(p)).length >= group.spots ? [...picks] : [...picks, id]
}

/** Picks that can still be sent (a nominee may have been removed, or be off limits for this voter). */
export function validPicks(picks: readonly string[], nominees: readonly AwardNominee[], blocked: MyBallot['blocked']): string[] {
  const ok = new Set(nominees.filter((n) => !n.removed_reason && !blocked[n.id]).map((n) => n.id))
  return picks.filter((p) => ok.has(p))
}

export const samePicks = (a: readonly string[], b: readonly string[]) => a.length === b.length && a.every((x) => b.includes(x))

const count = (n: number, word: string, plural = `${word}s`) => `${n} ${n === 1 ? word : plural}`

/** The one line of numbers under a nominee's name. */
export function factLine(n: Pick<AwardNominee, 'category' | 'facts'>): string {
  const f = n.facts
  if (n.category === 'caster') return `${count(f.casts ?? 0, 'match', 'matches')} cast`
  if (n.category === 'best_captain') return `${f.wins ?? 0}–${f.losses ?? 0} in series`
  if (n.category === 'most_improved') return `${(f.early ?? 0).toFixed(2)} → ${(f.late ?? 0).toFixed(2)} K/D`
  return `${(f.kd ?? 0).toFixed(2)} K/D · ${count(f.maps ?? 0, 'map')}`
}

export const voteText = (n: number) => count(n, 'vote')

/** Admins only (admin_award_ballots): the running count and everyone's ballot. */
export interface AwardBallots {
  /** Votes per nominee; nominees without any are left out. */
  votes: Record<string, number>
  /** People who picked anyone in an award, by AwardGroup key. */
  voted: Record<string, number>
  voters: AwardVoter[]
}
export interface AwardVoter {
  user_id: string
  name: string
  avatar_url: string | null
  team_tag: string | null
  saved_at: string
  /** Null: sent before voters were told Admins can see ballots. */
  votes: string[] | null
}

export interface AwardStanding {
  nominee: AwardNominee
  votes: number
  /** Share of the people who voted in this award who picked them (All-HSL adds up to more than 100). */
  percent: number
  /** In a winning spot right now; tied for the last one counts. */
  leading: boolean
}
/** How one award stands, most votes first. */
export function awardStandings(group: AwardGroup, data: Pick<AwardBallots, 'votes' | 'voted'>): AwardStanding[] {
  const voted = data.voted[group.key] ?? 0
  const rows = group.nominees.map((nominee) => ({ nominee, votes: data.votes[nominee.id] ?? 0 })).sort((a, b) => b.votes - a.votes)
  const bar = Math.max(1, rows[group.spots - 1]?.votes ?? 1)
  return rows.map((r) => ({ ...r, percent: voted ? Math.round((r.votes / voted) * 100) : 0, leading: r.votes >= bar }))
}

export interface AwardWinner {
  season_id: string
  season_name: string
  category: string
  division_name: string | null
  user_id: string | null
  name: string
  avatar_url: string | null
  calling_card: string | null
  team_id: string | null
  team_name: string | null
  team_tag: string | null
  team_logo_url: string | null
}

/** Winners per award, in ballot order, for a season's list ("All-HSL Team" holds four). */
export function winnersByAward(winners: readonly AwardWinner[]): { key: string; label: string; winners: AwardWinner[] }[] {
  const out = new Map<string, { key: string; label: string; winners: AwardWinner[] }>()
  const order = (c: string) => AWARDS.findIndex((a) => a.key === c)
  for (const w of [...winners].sort((a, b) => order(a.category) - order(b.category))) {
    const key = `${w.category}:${w.division_name ?? ''}`
    const label = [w.division_name, awardLabel(w.category)].filter(Boolean).join(' ')
    const row = out.get(key) ?? { key, label, winners: [] }
    row.winners.push(w)
    out.set(key, row)
  }
  return [...out.values()]
}
