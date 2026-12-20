/**
 * End of season (Control center → Season → End season). Mirrors admin_end_season /
 * season_end_preview: the preview's shape, the confirm-name rule and the "What happens" lines.
 */

export interface EndSeasonPreview {
  seasonId: string
  name: string
  status: string
  /** Every division's champion (one without divisions); empty until all are decided. */
  champions: { id: string; name: string; tag: string; logoUrl: string | null; division: string | null }[]
  championProblem: string | null
  unplayedMatches: number
  disputedMatches: number
  teamRoles: number
  teamChannels: number
  matchChannels: number
  preseasonChannels: number
  players: number
}

export interface CleanupStatus {
  requestedAt: string
  finishedAt: string | null
  running: boolean
  attempts: number
  lastError: string | null
  counts: { teams?: number; channels?: number; categories?: number; players?: number; errors?: number }
}

type Raw = Record<string, unknown>
const num = (v: unknown) => (typeof v === 'number' ? v : Number(v ?? 0) || 0)
const str = (v: unknown) => (typeof v === 'string' ? v : null)

export function parsePreview(raw: unknown): EndSeasonPreview | null {
  if (!raw || typeof raw !== 'object') return null
  const r = raw as Raw
  // `champion` is only set once every division has one.
  const top = r.champion && typeof r.champion === 'object' ? (r.champion as Raw) : null
  const all = Array.isArray(r.champions) && r.champions.length ? (r.champions as Raw[]) : [top]
  return {
    seasonId: String(r.season_id ?? ''),
    name: String(r.name ?? ''),
    status: String(r.status ?? ''),
    champions: top
      ? all.flatMap((c) => (c ? [{ id: String(c.id), name: String(c.name), tag: String(c.tag), logoUrl: str(c.logo_url), division: str(c.division) }] : []))
      : [],
    championProblem: str(r.champion_problem),
    unplayedMatches: num(r.unplayed_matches),
    disputedMatches: num(r.disputed_matches),
    teamRoles: num(r.team_roles),
    teamChannels: num(r.team_channels),
    matchChannels: num(r.match_channels),
    preseasonChannels: num(r.preseason_channels),
    players: num(r.players),
  }
}

export function parseCleanup(raw: unknown): CleanupStatus | null {
  if (!raw || typeof raw !== 'object') return null
  const r = raw as Raw
  return {
    requestedAt: String(r.requested_at ?? ''),
    finishedAt: str(r.finished_at),
    running: r.running === true,
    attempts: num(r.attempts),
    lastError: str(r.last_error),
    counts: (r.counts && typeof r.counts === 'object' ? r.counts : {}) as CleanupStatus['counts'],
  }
}

/** Same rule as admin_end_season: the season name, ignoring case and outer spaces. */
export function confirmMatches(typed: string, name: string): boolean {
  return typed.trim().toLowerCase() === name.trim().toLowerCase() && name.trim() !== ''
}

/** Only a running season (regular season or playoffs) can be ended. */
export function canEndStatus(status: string): boolean {
  return status === 'regular' || status === 'playoffs'
}

const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`

/** Plain lines for the drawer's "What happens" box. */
export function endSeasonLines(p: EndSeasonPreview): string[] {
  const lines: string[] = []
  for (const c of p.champions) lines.push(`${c.name} [${c.tag}] is saved as the ${c.division ? `${p.name} ${c.division}` : p.name} champion (Hall of Champions).`)
  lines.push(`${p.name} is marked complete. Results, standings, stats and team pages stay as history.`)
  if (p.unplayedMatches) lines.push(`${plural(p.unplayedMatches, 'unplayed match', 'unplayed matches')} will be canceled.`)
  if (p.disputedMatches) lines.push(`${plural(p.disputedMatches, 'disputed match', 'disputed matches')} stay as they are.`)
  lines.push(`${plural(p.players, 'rostered player')} become free agents again. Teams for next season are created from scratch.`)
  const discord: string[] = []
  if (p.teamRoles) discord.push(plural(p.teamRoles, 'team role'))
  if (p.teamChannels) discord.push(plural(p.teamChannels, 'team text/voice channel'))
  if (p.matchChannels) discord.push(plural(p.matchChannels, 'match channel'))
  if (p.preseasonChannels) discord.push(plural(p.preseasonChannels, 'preseason channel'))
  lines.push(
    discord.length
      ? `Discord: the bot deletes ${joinList(discord)} (archived ones included), plus empty match categories, and takes Captain and Player roles off.`
      : 'Discord: the bot takes Captain and Player roles off and deletes empty match categories.',
  )
  return lines
}

function joinList(items: string[]): string {
  if (items.length <= 1) return items.join('')
  return `${items.slice(0, -1).join(', ')} and ${items.at(-1)}`
}

/** One line for the cleanup's state after the season ended. */
export function cleanupLabel(c: CleanupStatus | null): string {
  if (!c) return 'No Discord cleanup has run for this season.'
  const n = c.counts
  const done = `${plural(n.teams ?? 0, 'team')}, ${plural(n.channels ?? 0, 'channel')}, ${plural(n.players ?? 0, 'player')} resynced`
  if (c.finishedAt) return `Discord cleanup finished: ${done}.`
  if (c.running) return `Discord cleanup is running: ${done} so far.`
  if (c.lastError) return `Discord cleanup stopped with an error: ${c.lastError}`
  return `Discord cleanup is queued: ${done} so far.`
}
