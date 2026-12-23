/**
 * The 8-team single-elimination playoff bracket, played in one night. SLOTS mirrors
 * public.playoff_slots(): the database creates each match once both its teams are known
 * (playoff_advance), so a slot with no match yet shows where its teams come from
 * ("Winner of QF 1", a seed's team). With 2+ divisions each division has its own bracket; one with
 * 4 to 7 teams uses the same slots, and a seed without an opponent has a bye.
 */
import { toZoned } from './time'

export type BracketRound = 1 | 2 | 3

export interface SlotDef {
  slot: string
  round: BracketRound
  name: string
  short: string
  home: string
  away: string
  /** For a match that doesn't exist yet; a match has its own (Season 1's quarterfinals were best of 3). */
  bestOf: 5 | 7
}

const s = (slot: string, round: BracketRound, name: string, short: string, home: string, away: string, bestOf: 5 | 7 = 5): SlotDef => ({
  slot,
  round,
  name,
  short,
  home,
  away,
  bestOf,
})

export const SLOTS: SlotDef[] = [
  s('QF1', 1, 'Quarterfinal 1', 'QF 1', 'seed:1', 'seed:8'),
  s('QF2', 1, 'Quarterfinal 2', 'QF 2', 'seed:4', 'seed:5'),
  s('QF3', 1, 'Quarterfinal 3', 'QF 3', 'seed:2', 'seed:7'),
  s('QF4', 1, 'Quarterfinal 4', 'QF 4', 'seed:3', 'seed:6'),
  s('SF1', 2, 'Semifinal 1', 'SF 1', 'W:QF1', 'W:QF2'),
  s('SF2', 2, 'Semifinal 2', 'SF 2', 'W:QF3', 'W:QF4'),
  s('F', 3, 'Final', 'Final', 'W:SF1', 'W:SF2', 7),
]

/** Older brackets (double elimination, before Dec 10, 2026) only need their names. */
const LEGACY_NAMES: Record<string, string> = {
  WQF1: 'Winners quarterfinal 1',
  WQF2: 'Winners quarterfinal 2',
  WQF3: 'Winners quarterfinal 3',
  WQF4: 'Winners quarterfinal 4',
  WSF1: 'Winners semifinal 1',
  WSF2: 'Winners semifinal 2',
  LR1A: 'Losers round 1, match 1',
  LR1B: 'Losers round 1, match 2',
  LR2A: 'Losers round 2, match 1',
  LR2B: 'Losers round 2, match 2',
  WF: 'Winners final',
  LR3: 'Losers round 3',
  LF: 'Losers final',
  GF: 'Grand final',
  GF2: 'Grand final reset',
}

export const slotDef = (slot: string | null | undefined): SlotDef | undefined => SLOTS.find((d) => d.slot === slot)

/** "Final", "Semifinal 1", … for a match's bracket slot; null outside the bracket. */
export const slotName = (slot: string | null | undefined): string | null =>
  slotDef(slot)?.name ?? (slot ? (LEGACY_NAMES[slot] ?? null) : null)

/** playoff_brackets.deadlines: when round 1 starts and the time it must start by (ISO). */
export interface PlayoffTimes {
  start?: string
  start_by?: string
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
  /** The latest time the two teams can agree on (rounds 1 and 2). */
  playBy?: string | null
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
  /** Shown while the match doesn't exist yet: "Winner of QF 1", a seed's team name. */
  homeLabel: string
  awayLabel: string
  /** A side's team once it's known before the match exists (a seed, or the winner of a finished match). */
  homeTeam: BracketTeam | null
  awayTeam: BracketTeam | null
}

export interface BracketColumn {
  title: string
  slots: BracketSlot[]
}

function sourceLabel(src: string, seeds: BracketTeam[]): string {
  const [kind, ref] = src.split(':') as [string, string]
  if (kind === 'seed') return seeds[Number(ref) - 1]?.name ?? (seeds.length ? 'Bye' : `Seed ${ref}`)
  return `Winner of ${slotDef(ref)?.short ?? ref}`
}

const settled = (m: BracketMatchIn | undefined) => Boolean(m && (m.status === 'confirmed' || m.status === 'forfeit') && m.winnerTeamId)

/** A quarterfinal whose lower seed doesn't exist (fewer than 8 teams): the higher seed goes through. */
export const isBye = (def: SlotDef, seeds: readonly unknown[]) =>
  def.round === 1 && seeds.length > 0 && Number(def.away.slice('seed:'.length)) > seeds.length

/** The live match in each slot (a canceled one is replaced when the slot is filled again). */
function bySlot(matches: BracketMatchIn[]): Map<string, BracketMatchIn> {
  const out = new Map<string, BracketMatchIn>()
  for (const m of matches) {
    if (!m.slot || m.status === 'cancelled') continue
    out.set(m.slot, m)
  }
  return out
}

/** The team a source stands for once it's known: a seed's team, or a settled feeder match's winner. */
function sourceTeam(src: string, seeds: BracketTeam[], live: Map<string, BracketMatchIn>): BracketTeam | null {
  const [kind, ref] = src.split(':') as [string, string]
  if (kind === 'seed') return seeds[Number(ref) - 1] ?? null
  const feeder = slotDef(ref)
  if (feeder && isBye(feeder, seeds)) return sourceTeam(feeder.home, seeds, live)
  const m = live.get(ref)
  if (!m || !settled(m)) return null
  return m.winnerTeamId === m.home.id ? m.home : m.away
}

/** Columns for the bracket view: quarterfinals, semifinals, final. `seeds` are the teams in seed order. */
export function buildBracket(matches: BracketMatchIn[], seeds: BracketTeam[]): BracketColumn[] {
  const live = bySlot(matches)
  const col = (title: string, round: BracketRound): BracketColumn => ({
    title,
    slots: SLOTS.filter((d) => d.round === round).map((def) => ({
      def,
      match: live.get(def.slot) ?? null,
      homeLabel: sourceLabel(def.home, seeds),
      awayLabel: sourceLabel(def.away, seeds),
      homeTeam: sourceTeam(def.home, seeds, live),
      awayTeam: sourceTeam(def.away, seeds, live),
    })),
  })
  return [col('Quarterfinals', 1), col('Semifinals', 2), col('Final', 3)]
}

/** The champion: the final's winner. Null while undecided. */
export function champion(matches: BracketMatchIn[]): BracketTeam | null {
  const f = bySlot(matches).get('F')
  if (!f || !settled(f)) return null
  return f.winnerTeamId === f.home.id ? f.home : f.away
}

/**
 * When the bracket really starts: its earliest match (the two teams can agree on their own time),
 * else the night's start. Pick'em closes then (pickem_bracket_open).
 */
export function roundOneStart(matches: Pick<BracketMatchIn, 'slot' | 'status' | 'scheduledAt'>[], start?: string): string {
  const times = matches.filter((m) => m.slot && m.status !== 'cancelled').map((m) => Date.parse(m.scheduledAt))
  return times.length ? new Date(Math.min(...times)).toISOString() : (start ?? '')
}

/**
 * The default playoff night: the Saturday of the first week after the regular season
 * (`firstMonday` is that week's Monday), round 1 at 8:30 PM and starting by 10 PM ET. Season 1:
 * Saturday, Dec 19, 2026.
 */
export function defaultPlayoffNight(firstMonday: string, addDays: (date: string, n: number) => string) {
  return { date: firstMonday ? addDays(firstMonday, 5) : '', start: '20:30', startBy: '22:00' }
}

/**
 * The short status on the nav's Playoffs button: "6 days" (league calendar days), "Tonight", then
 * "Live now" from the start until the final is settled. Null without a start time or once decided.
 */
export function playoffCountdown(start: string | null | undefined, decided: boolean, now: Date): string | null {
  if (!start || decided) return null
  if (now.getTime() >= Date.parse(start)) return 'Live now'
  const day = (iso: string) => Date.parse(`${toZoned(iso).date}T00:00:00Z`)
  const days = Math.round((day(start) - day(now.toISOString())) / 86_400_000)
  if (days <= 0) return 'Tonight'
  return days === 1 ? '1 day' : `${days} days`
}
