/**
 * Tournaments: one-off single-elimination events apart from the season. Shapes of tournaments_list() and
 * tournament_page(), and the pure rules the pages share. The database decides everything again.
 */
import { rankLabel, type CodRank } from './validation/profile'

export type TournamentStatus = 'draft' | 'open' | 'live' | 'complete' | 'canceled'

export interface TournamentRules {
  team_size: number
  max_subs: number
  max_teams: number
  min_rank: CodRank | null
  max_rank: CodRank | null
}

/** The mode of every map, in order: three names = a best of 3. */
export interface TournamentFormat {
  /** Every round before the semifinals. */
  modes: string[]
  semifinal_modes: string[]
  final_modes: string[]
}

/** Free text, null = free / no prize. Paid by hand (site.tournamentMoney). */
export interface TournamentMoney {
  entry_fee: string | null
  prize_pool: string | null
}

export interface TournamentSummary extends TournamentRules, TournamentFormat, TournamentMoney {
  id: string
  name: string
  status: TournamentStatus
  starts_at: string
  registration_closes_at: string
  /** Teams with enough players. */
  ready_teams: number
  winner: { name: string; tag: string; logo_url: string | null } | null
}

export interface Tournament extends TournamentRules, TournamentFormat, TournamentMoney {
  id: string
  name: string
  description: string | null
  status: TournamentStatus
  starts_at: string
  registration_closes_at: string
  winner_entry_id: string | null
  canceled_reason: string | null
}

export interface TournamentPlayer {
  id: string
  name: string
  avatar_url: string | null
  rank: CodRank | null
  /** False = invited, hasn't answered (only sent to the team, the player and Staff). */
  joined: boolean
}

export interface TournamentEntry {
  id: string
  name: string
  tag: string
  logo_url: string | null
  captain_id: string | null
  seed: number | null
  ready_at: string | null
  players: TournamentPlayer[]
}

export interface TournamentMatch {
  id: string
  round: number
  slot: number
  modes: string[]
  best_of: number
  status: 'waiting' | 'ready' | 'disputed' | 'done' | 'bye'
  home_entry_id: string | null
  away_entry_id: string | null
  home_score: number | null
  away_score: number | null
  winner_entry_id: string | null
  forfeit: boolean
  home_reported: boolean
  away_reported: boolean
  /** [home maps, away maps]; only your own team's, or both for Staff. */
  home_report: [number, number] | null
  away_report: [number, number] | null
}

export interface TournamentPage {
  tournament: Tournament
  can_staff: boolean
  my_entry_id: string | null
  /** Why the viewer can't play in this one. */
  my_problem: string | null
  /** Entry ids of open invites. */
  my_invites: string[]
  entries: TournamentEntry[]
  matches: TournamentMatch[]
}

/** 'closed' = registration is over and there's no bracket yet. */
export type TournamentPhase = TournamentStatus | 'closed'
export function phaseOf(t: Pick<Tournament, 'status' | 'registration_closes_at'>, now = Date.now()): TournamentPhase {
  return t.status === 'open' && new Date(t.registration_closes_at).getTime() <= now ? 'closed' : t.status
}
export const PHASE_LABELS: Record<TournamentPhase, string> = {
  draft: 'Draft',
  open: 'Registration open',
  closed: 'Registration closed',
  live: 'Bracket is out',
  complete: 'Finished',
  canceled: 'Canceled',
}

/** "4v4", with subs: "4v4 · up to 2 subs". */
export const sizeText = (t: TournamentRules) =>
  `${t.team_size}v${t.team_size}${t.max_subs ? ` · up to ${t.max_subs} ${t.max_subs === 1 ? 'sub' : 'subs'}` : ''}`

export function rankText(t: Pick<TournamentRules, 'min_rank' | 'max_rank'>): string {
  if (!t.min_rank && !t.max_rank) return 'Any rank'
  if (!t.max_rank) return `${rankLabel(t.min_rank)} and above`
  if (!t.min_rank) return `${rankLabel(t.max_rank)} and below`
  return t.min_rank === t.max_rank ? `${rankLabel(t.min_rank)} only` : `${rankLabel(t.min_rank)} to ${rankLabel(t.max_rank)}`
}

export const SERIES_LENGTHS = [1, 3, 5, 7] as const
const oneMode = (modes: readonly string[]) => new Set(modes).size === 1

/** "Best of 3 Hijack", or "Best of 3: Hardpoint, Hijack, Hardpoint" when the maps differ. Mirrors tournament_format_text(). */
export const formatText = (modes: readonly string[]) => `Best of ${modes.length}${oneMode(modes) ? ` ${modes[0]}` : `: ${modes.join(', ')}`}`

/** The format per part of the bracket; neighbors that play the same share a line. Four teams start in the semifinals. */
export function formatLines(t: TournamentFormat & Pick<TournamentRules, 'max_teams'>): { label: string; text: string }[] {
  const parts: { names: string[]; text: string }[] = []
  const all = [['early rounds', t.modes], ['semifinals', t.semifinal_modes], ['final', t.final_modes]] as const
  for (const [name, modes] of t.max_teams > 4 ? all : all.slice(1)) {
    const text = formatText(modes)
    const last = parts.at(-1)
    if (last?.text === text) last.names.push(name)
    else parts.push({ names: [name], text })
  }
  return parts.map(({ names, text }) => {
    const label = parts.length === 1 ? 'every round' : names.join(' and ')
    return { label: label[0]!.toUpperCase() + label.slice(1), text }
  })
}

/** Every mode in turn: the rotation cut or repeated to the series length. */
export const allModes = (rotation: readonly string[], length: number) => Array.from({ length }, (_, i) => rotation[i % rotation.length]!)

/** How a format reads in the form: one mode's name, every mode in turn ('all'), or picked map by map ('custom'). */
export function formatKind(modes: readonly string[], rotation: readonly string[]): { kind: 'one'; mode: string } | { kind: 'all' } | { kind: 'custom' } {
  if (oneMode(modes)) return { kind: 'one', mode: modes[0]! }
  return modes.join('|') === allModes(rotation, modes.length).join('|') ? { kind: 'all' } : { kind: 'custom' }
}

/** Another series length for the same kind of format: new maps repeat the one mode, or carry on the rotation. */
export function resizeFormat(modes: readonly string[], length: number, rotation: readonly string[]): string[] {
  const more = modes.length > 1 && !oneMode(modes) ? allModes(rotation, length) : allModes([modes[0]!], length)
  return more.map((m, i) => modes[i] ?? m)
}

/** Upcoming and running ones soonest first, finished ones newest first. */
export function splitTournaments<T extends Pick<TournamentSummary, 'status' | 'starts_at'>>(list: readonly T[]): { current: T[]; past: T[] } {
  const at = (t: T) => new Date(t.starts_at).getTime()
  const over = (t: T) => t.status === 'complete' || t.status === 'canceled'
  return {
    current: list.filter((t) => !over(t)).sort((a, b) => at(a) - at(b)),
    past: list.filter(over).sort((a, b) => at(b) - at(a)),
  }
}

/**
 * Who has a spot before the bracket exists: ready teams in the order they became ready (the server's order),
 * then the waitlist, then teams still short of players.
 */
export function splitEntries(entries: readonly TournamentEntry[], maxTeams: number) {
  const ready = entries
    .filter((e) => e.ready_at)
    .sort((a, b) => new Date(a.ready_at!).getTime() - new Date(b.ready_at!).getTime())
  return { inside: ready.slice(0, maxTeams), waitlist: ready.slice(maxTeams), short: entries.filter((e) => !e.ready_at) }
}

export const joinedCount = (e: TournamentEntry) => e.players.filter((p) => p.joined).length

/** "Final", "Semifinals", "Quarterfinals", else "Round 1". */
export function roundName(round: number, rounds: number): string {
  return ['Final', 'Semifinals', 'Quarterfinals'][rounds - round] ?? `Round ${round}`
}

export interface TournamentRound {
  round: number
  name: string
  matches: TournamentMatch[]
}
export function bracketRounds(matches: readonly TournamentMatch[]): TournamentRound[] {
  const rounds = Math.max(0, ...matches.map((m) => m.round))
  return Array.from({ length: rounds }, (_, i) => ({
    round: i + 1,
    name: roundName(i + 1, rounds),
    matches: matches.filter((m) => m.round === i + 1).sort((a, b) => a.slot - b.slot),
  }))
}

/** Every finished score of a series, home first: 2–0, 2–1, 1–2, 0–2. */
export function finishedScores(bestOf: number): [number, number][] {
  const need = Math.floor(bestOf / 2) + 1
  const wins = Array.from({ length: need }, (_, lost): [number, number] => [need, lost])
  return [...wins, ...wins.map(([w, l]): [number, number] => [l, w]).reverse()]
}
export const scoreKey = (s: readonly [number, number]) => `${s[0]}-${s[1]}`
export function scoreOptions(m: TournamentMatch, home: string, away: string) {
  return finishedScores(m.best_of).map((s) => ({
    value: scoreKey(s),
    label: s[0] > s[1] ? `${home} won ${s[0]}–${s[1]}` : `${away} won ${s[1]}–${s[0]}`,
  }))
}
export function parseScore(key: string): [number, number] | null {
  const m = /^(\d)-(\d)$/.exec(key)
  return m ? [Number(m[1]), Number(m[2])] : null
}

/** A team's match that can be played now. */
export const nextMatchOf = (matches: readonly TournamentMatch[], entryId: string | null) =>
  entryId
    ? (matches.find((m) => (m.status === 'ready' || m.status === 'disputed') && (m.home_entry_id === entryId || m.away_entry_id === entryId)) ?? null)
    : null

/** A bracket can be made again until a score comes in. */
export const bracketStarted = (matches: readonly TournamentMatch[]) =>
  matches.some((m) => m.status === 'done' || m.status === 'disputed' || m.home_reported || m.away_reported)

/** Move one item up or down; out of range changes nothing. */
export function moveItem<T>(list: readonly T[], from: number, by: -1 | 1): T[] {
  const next = [...list]
  const to = from + by
  if (from < 0 || from >= next.length || to < 0 || to >= next.length) return next
  ;[next[from], next[to]] = [next[to]!, next[from]!]
  return next
}

export function shuffled<T>(list: readonly T[], random: () => number = Math.random): T[] {
  const next = [...list]
  for (let i = next.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1))
    ;[next[i], next[j]] = [next[j]!, next[i]!]
  }
  return next
}

/** Keep the order someone picked while teams come and go: gone ones drop out, new ones go last. */
export function mergeSeeds(order: readonly string[], ids: readonly string[]): string[] {
  return [...order.filter((id) => ids.includes(id)), ...ids.filter((id) => !order.includes(id))]
}
