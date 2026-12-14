import { slotDef } from './bracket'
import { weekLabel } from './preseason'

/** What the matches list is showing: everything, preseason, one regular week ("w3") or the playoffs. */
export type MatchView = 'all' | 'pre' | 'po' | `w${number}`

interface Groupable {
  id: string
  week: number
  stage: 'regular' | 'playoff' | 'preseason'
  status: string
  timeTbd: boolean
  scheduledAt: string
  bracketSlot?: string | null
}

export interface MatchGroup<M> {
  key: string
  /** Null when the list is a single week: the pill already says which. */
  title: string | null
  /** The playoff round (1–3), for bracket matches. */
  round: number | null
  matches: M[]
}

const ROUNDS = ['Quarterfinals', 'Semifinals', 'Final'] as const
const STAGE = { preseason: 0, regular: 1, playoff: 2 } as const

/** Playing order: by stage and week, then time; no time yet goes after, canceled last; a round follows the bracket. */
export function byPlay(a: Groupable, b: Groupable): number {
  return (
    STAGE[a.stage] - STAGE[b.stage] ||
    (slotDef(a.bracketSlot)?.round ?? 0) - (slotDef(b.bracketSlot)?.round ?? 0) ||
    (a.stage === 'playoff' ? 0 : a.week - b.week) ||
    Number(a.status === 'cancelled') - Number(b.status === 'cancelled') ||
    Number(a.timeTbd) - Number(b.timeTbd) ||
    a.scheduledAt.localeCompare(b.scheduledAt) ||
    (a.bracketSlot ?? '').localeCompare(b.bracketSlot ?? '')
  )
}

/** The matches of a view, in playing order: one untitled group for a single week, else a group per week or round. */
export function groupMatches<M extends Groupable>(matches: readonly M[], view: MatchView): MatchGroup<M>[] {
  const shown = matches.filter((m) =>
    view === 'all' ? true
    : view === 'pre' ? m.stage === 'preseason'
    : view === 'po' ? m.stage === 'playoff'
    : m.stage === 'regular' && `w${m.week}` === view,
  )
  const groups = new Map<string, MatchGroup<M>>()
  for (const m of shown.sort(byPlay)) {
    const round = m.stage === 'playoff' ? (slotDef(m.bracketSlot)?.round ?? null) : null
    const title = m.stage === 'playoff' ? (round ? ROUNDS[round - 1]! : 'Playoffs') : weekLabel(m.week)
    const group = groups.get(title) ?? { key: title, title: view === 'all' || view === 'po' ? title : null, round, matches: [] }
    group.matches.push(m)
    groups.set(title, group)
  }
  return [...groups.values()]
}
