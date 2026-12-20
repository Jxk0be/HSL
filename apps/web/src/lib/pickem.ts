/**
 * Pick'em rules shared by the /pickem page. A playoff bracket is one pick per slot; a pick can only
 * come from the two teams that reach that match in your own bracket, so changing an early pick drops
 * the later ones that needed it. The database (pickem_save_bracket) checks all of it again.
 */
import { SLOTS, isBye, slotDef, type BracketMatchIn, type BracketTeam, type SlotDef } from './bracket'

/** Slot → team id. */
export type Picks = Record<string, string>

export const FINAL_MAPS = [4, 5, 6, 7] as const

/** 1 for a quarterfinal, 2 for a semifinal, 4 for the final. */
export const slotPoints = (def: SlotDef) => 2 ** (def.round - 1)
export const MAX_POINTS = SLOTS.reduce((n, d) => n + slotPoints(d), 0)

function sourceTeam(src: string, seeds: readonly BracketTeam[], picks: Picks): BracketTeam | null {
  const [kind, ref] = src.split(':') as [string, string]
  if (kind === 'seed') return seeds[Number(ref) - 1] ?? null
  return seeds.find((t) => t.id === picks[ref]) ?? null
}

/** The two teams in a match according to these picks; null where the round before isn't picked yet. */
export const sides = (def: SlotDef, seeds: readonly BracketTeam[], picks: Picks) =>
  [sourceTeam(def.home, seeds, picks), sourceTeam(def.away, seeds, picks)] as const

/** "Winner of QF 1" for an empty side. */
export const sourceName = (src: string) => `Winner of ${slotDef(src.split(':')[1])?.short ?? 'the round before'}`

/** Only the picks that still make sense: every team reaches the match it's picked to win. */
export function cleanPicks(picks: Picks, seeds: readonly BracketTeam[]): Picks {
  const out: Picks = {}
  for (const def of SLOTS) {
    // A bye needs no pick: the only team there goes through.
    const id = isBye(def, seeds) ? sides(def, seeds, out)[0]?.id : picks[def.slot]
    if (id && sides(def, seeds, out).some((t) => t?.id === id)) out[def.slot] = id
  }
  return out
}

export const withPick = (picks: Picks, slot: string, teamId: string, seeds: readonly BracketTeam[]) =>
  cleanPicks({ ...picks, [slot]: teamId }, seeds)

export const picksLeft = (picks: Picks) => SLOTS.filter((d) => !picks[d.slot]).length

const settled = (m: { status: string; winnerTeamId: string | null }) =>
  (m.status === 'confirmed' || m.status === 'forfeit') && m.winnerTeamId !== null

export type Verdict = 'right' | 'wrong' | 'pending'

/** How a bracket pick turned out. A team that's knocked out can't win a later match, so that's wrong already. */
export function verdict(slot: string, teamId: string | undefined, matches: readonly BracketMatchIn[]): Verdict {
  const done = matches.filter((m) => m.slot && settled(m))
  const here = done.find((m) => m.slot === slot)
  if (here) return here.winnerTeamId === teamId ? 'right' : 'wrong'
  const out = done.some((m) => (m.home.id === teamId || m.away.id === teamId) && m.winnerTeamId !== teamId)
  return out ? 'wrong' : 'pending'
}

/** Points so far and the most a bracket can still reach. A bye is worth nothing. */
export function bracketScore(picks: Picks, matches: readonly BracketMatchIn[], seeds: readonly BracketTeam[]) {
  let points = 0
  let possible = 0
  for (const d of SLOTS.filter((x) => !isBye(x, seeds))) {
    const v = verdict(d.slot, picks[d.slot], matches)
    if (v === 'right') points += slotPoints(d)
    if (v !== 'wrong') possible += slotPoints(d)
  }
  return { points, possible }
}

interface WeeklyMatch {
  stage: string
  counted: boolean
  status: string
  scheduledAt: string
  winnerTeamId: string | null
  week: number
}

/** Mirrors pickem_match_open: until the start, or the deadline while no time is agreed. */
export const isMatchOpen = (m: WeeklyMatch, now = Date.now()) =>
  m.stage === 'regular' && m.counted && (m.status === 'scheduled' || m.status === 'checkin_open') && now < Date.parse(m.scheduledAt)

export function matchVerdict(m: WeeklyMatch, teamId: string | undefined): Verdict | null {
  if (!teamId || !settled(m) || !m.counted) return teamId ? 'pending' : null
  return m.winnerTeamId === teamId ? 'right' : 'wrong'
}

/** The week to open on: the first with something left to pick, else the last one. */
export function weekToShow(matches: readonly WeeklyMatch[], now = Date.now()): number | null {
  const weeks = matches.filter((m) => m.stage === 'regular')
  const open = weeks.filter((m) => isMatchOpen(m, now)).map((m) => m.week)
  if (open.length) return Math.min(...open)
  return weeks.length ? Math.max(...weeks.map((m) => m.week)) : null
}

/** Counts brackets into the same rows as pickem_crowd (Admins, while that is still hidden). */
export function crowdOf(brackets: readonly Picks[]): { pick: string; team_id: string; picks: number }[] {
  return SLOTS.flatMap(({ slot }) => {
    const teams = brackets.map((b) => b[slot]).filter((id): id is string => !!id)
    return [...new Set(teams)].map((id) => ({ pick: slot, team_id: id, picks: teams.filter((t) => t === id).length }))
  })
}

/** Share of everyone's picks for a match, 0 to 100; null while it's hidden or nobody picked. */
export function crowdShare(crowd: readonly { pick: string; team_id: string; picks: number }[], pick: string, teamId: string): number | null {
  const rows = crowd.filter((c) => c.pick === pick)
  const total = rows.reduce((n, r) => n + r.picks, 0)
  return total ? Math.round(((rows.find((r) => r.team_id === teamId)?.picks ?? 0) / total) * 100) : null
}
