/**
 * The 8-team double-elimination playoff bracket. SLOTS mirrors public.playoff_slots(): the
 * database creates each match once both its teams are known (playoff_advance), so a slot with no
 * match yet shows where its teams come from ("Winner of WQF 1", "Seed 3").
 */

export type BracketSide = 'winners' | 'losers' | 'final'
/** The deadline keys staff set in the playoff setup (playoff_brackets.deadlines). */
export type StageKey = 'WQF' | 'WSF' | 'LR1' | 'LR2' | 'WF' | 'LR3' | 'LF' | 'GF' | 'GF2'

export interface SlotDef {
  slot: string
  round: number
  bracket: BracketSide
  name: string
  short: string
  home: string
  away: string
  bestOf: 3 | 5
  stage: StageKey
}

const s = (slot: string, round: number, bracket: BracketSide, name: string, short: string, home: string, away: string, stage: StageKey, bestOf: 3 | 5 = 3): SlotDef => ({
  slot,
  round,
  bracket,
  name,
  short,
  home,
  away,
  bestOf,
  stage,
})

export const SLOTS: SlotDef[] = [
  s('WQF1', 1, 'winners', 'Winners quarterfinal 1', 'WQF 1', 'seed:1', 'seed:8', 'WQF'),
  s('WQF2', 1, 'winners', 'Winners quarterfinal 2', 'WQF 2', 'seed:4', 'seed:5', 'WQF'),
  s('WQF3', 1, 'winners', 'Winners quarterfinal 3', 'WQF 3', 'seed:2', 'seed:7', 'WQF'),
  s('WQF4', 1, 'winners', 'Winners quarterfinal 4', 'WQF 4', 'seed:3', 'seed:6', 'WQF'),
  s('WSF1', 2, 'winners', 'Winners semifinal 1', 'WSF 1', 'W:WQF1', 'W:WQF2', 'WSF'),
  s('WSF2', 2, 'winners', 'Winners semifinal 2', 'WSF 2', 'W:WQF3', 'W:WQF4', 'WSF'),
  s('LR1A', 2, 'losers', 'Losers round 1, match 1', 'LR1 1', 'L:WQF1', 'L:WQF2', 'LR1'),
  s('LR1B', 2, 'losers', 'Losers round 1, match 2', 'LR1 2', 'L:WQF3', 'L:WQF4', 'LR1'),
  s('LR2A', 3, 'losers', 'Losers round 2, match 1', 'LR2 1', 'L:WSF2', 'W:LR1A', 'LR2'),
  s('LR2B', 3, 'losers', 'Losers round 2, match 2', 'LR2 2', 'L:WSF1', 'W:LR1B', 'LR2'),
  s('WF', 4, 'winners', 'Winners final', 'WF', 'W:WSF1', 'W:WSF2', 'WF'),
  s('LR3', 4, 'losers', 'Losers round 3', 'LR3', 'W:LR2A', 'W:LR2B', 'LR3'),
  s('LF', 5, 'losers', 'Losers final', 'LF', 'L:WF', 'W:LR3', 'LF'),
  s('GF', 6, 'final', 'Grand final', 'GF', 'W:WF', 'W:LF', 'GF', 5),
  s('GF2', 7, 'final', 'Grand final reset', 'Reset', 'W:WF', 'W:LF', 'GF2', 5),
]

export const slotDef = (slot: string | null | undefined): SlotDef | undefined => SLOTS.find((d) => d.slot === slot)

/** "Grand final", "Winners semifinal 1", … for a match's bracket slot; null outside the bracket. */
export const slotName = (slot: string | null | undefined): string | null => slotDef(slot)?.name ?? null

/** The stages in the order their deadlines fall, with what the setup form calls them. */
export const STAGES: { key: StageKey; label: string; hint: string }[] = [
  { key: 'WQF', label: 'Winners quarterfinals', hint: '4 matches: 1v8, 4v5, 2v7, 3v6' },
  { key: 'WSF', label: 'Winners semifinals', hint: '2 matches' },
  { key: 'LR1', label: 'Losers round 1', hint: 'Quarterfinal losers, 2 matches' },
  { key: 'LR2', label: 'Losers round 2', hint: 'Semifinal losers join, 2 matches' },
  { key: 'WF', label: 'Winners final', hint: '1 match' },
  { key: 'LR3', label: 'Losers round 3', hint: '1 match' },
  { key: 'LF', label: 'Losers final', hint: 'Winners-final loser joins' },
  { key: 'GF', label: 'Grand final', hint: 'Best of 5' },
  { key: 'GF2', label: 'Grand final reset', hint: 'Best of 5, only if the losers-bracket team wins the grand final' },
]

/**
 * Default deadlines in days after the first playoff Monday: two rounds a week (a Thursday and a
 * Sunday deadline) for three weeks; the reset is due the same Sunday as the grand final.
 */
const DEFAULT_DAYS: Record<StageKey, number> = { WQF: 3, WSF: 6, LR1: 6, LR2: 10, WF: 13, LR3: 13, LF: 17, GF: 20, GF2: 20 }
export function defaultStageDates(firstMonday: string, addDays: (date: string, n: number) => string): Record<StageKey, string> {
  return Object.fromEntries(STAGES.map((st) => [st.key, addDays(firstMonday, DEFAULT_DAYS[st.key])])) as Record<StageKey, string>
}

export interface BracketTeam {
  id: string
  tag: string
  name: string
  logoUrl: string | null
}

export interface BracketMatchIn {
  id: string
  slot: string | null
  scheduledAt: string
  timeTbd: boolean
  status: string
  bestOf: number
  home: BracketTeam
  away: BracketTeam
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  forfeitTeamId: string | null
}

export interface BracketSlot {
  def: SlotDef
  match: BracketMatchIn | null
  /** Shown while the match doesn't exist yet: "Winner of WQF 1", "Seed 3". */
  homeLabel: string
  awayLabel: string
}

export interface BracketColumn {
  title: string
  slots: BracketSlot[]
}

function sourceLabel(src: string, seeds: BracketTeam[]): string {
  const [kind, ref] = src.split(':') as [string, string]
  if (kind === 'seed') return seeds[Number(ref) - 1]?.name ?? `Seed ${ref}`
  const def = slotDef(ref)
  return `${kind === 'W' ? 'Winner' : 'Loser'} of ${def?.short ?? ref}`
}

/** The live match in each slot (a canceled one is replaced when the slot is filled again). */
function bySlot(matches: BracketMatchIn[]): Map<string, BracketMatchIn> {
  const out = new Map<string, BracketMatchIn>()
  for (const m of matches) {
    if (!m.slot || m.status === 'cancelled') continue
    out.set(m.slot, m)
  }
  return out
}

/**
 * Columns for the bracket view. `seeds` are the teams in seed order (playoff_brackets.seeds).
 * The reset column only appears once the reset is being played.
 */
export function buildDoubleBracket(matches: BracketMatchIn[], seeds: BracketTeam[]): { winners: BracketColumn[]; losers: BracketColumn[]; final: BracketColumn[] } {
  const live = bySlot(matches)
  const slot = (def: SlotDef): BracketSlot => ({
    def,
    match: live.get(def.slot) ?? null,
    homeLabel: def.bracket === 'final' ? 'Winners-bracket champion' : sourceLabel(def.home, seeds),
    awayLabel: def.bracket === 'final' ? 'Losers-bracket champion' : sourceLabel(def.away, seeds),
  })
  const col = (title: string, ids: string[]): BracketColumn => ({ title, slots: ids.map((id) => slot(slotDef(id)!)) })
  const final = [col('Grand final', ['GF'])]
  if (live.has('GF2')) final.push(col('Reset', ['GF2']))
  return {
    winners: [col('Quarterfinals', ['WQF1', 'WQF2', 'WQF3', 'WQF4']), col('Semifinals', ['WSF1', 'WSF2']), col('Winners final', ['WF'])],
    losers: [col('Round 1', ['LR1A', 'LR1B']), col('Round 2', ['LR2A', 'LR2B']), col('Round 3', ['LR3']), col('Losers final', ['LF'])],
    final,
  }
}

const settled = (m: BracketMatchIn | undefined) => Boolean(m && (m.status === 'confirmed' || m.status === 'forfeit') && m.winnerTeamId)
const winnerOf = (m: BracketMatchIn): BracketTeam => (m.winnerTeamId === m.home.id ? m.home : m.away)

/**
 * The champion: the grand final winner when the winners-bracket team (home) wins it, otherwise
 * the reset's winner. Null while undecided.
 */
export function champion(matches: BracketMatchIn[]): BracketTeam | null {
  const live = bySlot(matches)
  const gf = live.get('GF')
  if (!gf || !settled(gf)) return null
  if (gf.winnerTeamId === gf.home.id) return gf.home
  const reset = live.get('GF2')
  return reset && settled(reset) ? winnerOf(reset) : null
}
