/**
 * Link previews: the data behind each preview, read from Supabase's public API with the publishable
 * key (anon: no Discord names or ids, same as a signed-out visitor). Shared by the og-image
 * Function (Node) and the og-meta Edge Function (Deno), so it only uses fetch.
 */

export interface Env {
  supabaseUrl: string
  supabaseKey: string
}

export type PreviewKind =
  | { kind: 'match'; id: string }
  | { kind: 'team'; id: string }
  | { kind: 'player'; id: string }
  | { kind: 'player-recap'; seasonId: string; id: string }
  | { kind: 'team-recap'; seasonId: string; id: string }

const UUID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

/** Which preview a site path gets (null = the site-wide one). Paths only: no query, no hash. */
export function previewFor(path: string): PreviewKind | null {
  const clean = path.replace(/\/+$/, '').toLowerCase()
  let m = clean.match(new RegExp(`^/matches/(${UUID})$`))
  if (m) return { kind: 'match', id: m[1]! }
  m = clean.match(new RegExp(`^/teams/(${UUID})$`))
  if (m) return { kind: 'team', id: m[1]! }
  m = clean.match(new RegExp(`^/players/(${UUID})$`))
  if (m) return { kind: 'player', id: m[1]! }
  m = clean.match(new RegExp(`^/recap/(${UUID})/player/(${UUID})$`))
  if (m) return { kind: 'player-recap', seasonId: m[1]!, id: m[2]! }
  m = clean.match(new RegExp(`^/recap/(${UUID})/team/(${UUID})$`))
  if (m) return { kind: 'team-recap', seasonId: m[1]!, id: m[2]! }
  return null
}

/** The image path for a preview: /og/<kind>/<ids>.png. */
export function imagePath(p: PreviewKind): string {
  return p.kind === 'player-recap' || p.kind === 'team-recap' ? `/og/${p.kind}/${p.seasonId}/${p.id}.png` : `/og/${p.kind}/${p.id}.png`
}

/** The preview an image path asks for, or null. */
export function previewForImage(path: string): PreviewKind | null {
  const m = path.toLowerCase().match(new RegExp(`^/og/(match|team|player|player-recap|team-recap)/(?:(${UUID})/)?(${UUID})\\.png$`))
  if (!m) return null
  const [, kind, season, id] = m
  if (kind === 'player-recap' || kind === 'team-recap') return season ? { kind, seasonId: season, id: id! } : null
  return season ? null : { kind: kind as 'match' | 'team' | 'player', id: id! }
}

async function rest<T>(env: Env, path: string, init?: RequestInit): Promise<T | null> {
  const res = await fetch(`${env.supabaseUrl}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: env.supabaseKey, Authorization: `Bearer ${env.supabaseKey}`, 'Content-Type': 'application/json', ...(init?.headers ?? {}) },
    signal: AbortSignal.timeout(4000),
  })
  if (!res.ok) return null
  return (await res.json()) as T
}
const rpc = <T>(env: Env, fn: string, args: Record<string, unknown>) => rest<T>(env, `rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) })

export interface OgTeam {
  id: string
  name: string
  tag: string
  logoUrl: string | null
}
export interface OgMatch {
  id: string
  stage: string
  week: number
  bracketSlot: string | null
  status: string
  scheduledAt: string
  timeTbd: boolean
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  forfeitTeamId: string | null
  doubleForfeit: boolean
  bestOf: number
  home: OgTeam
  away: OgTeam
}
export interface OgStanding {
  rank: number
  wins: number
  losses: number
  mapDiff: number
  teams: number
}
export interface OgTeamCard {
  team: OgTeam & { bannerUrl: string | null }
  seasonName: string | null
  standing: OgStanding | null
  champion: boolean
}
export interface OgStatLine {
  kills: number
  deaths: number
  maps: number
  mapWins: number
  seasonName: string
  teamTag: string | null
}
export interface OgPlayerCard {
  id: string
  name: string
  avatarUrl: string | null
  team: { tag: string; name: string; logoUrl: string | null } | null
  line: OgStatLine | null
}

type TeamRow = { id: string; name: string; tag: string; logo_url: string | null }
const team = (t: TeamRow): OgTeam => ({ id: t.id, name: t.name, tag: t.tag, logoUrl: t.logo_url })

export async function loadMatch(env: Env, id: string): Promise<OgMatch | null> {
  const cols =
    'id, stage, week, bracket_slot, status, scheduled_at, time_tbd, home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit, best_of, home:teams!matches_home_team_id_fkey(id, name, tag, logo_url), away:teams!matches_away_team_id_fkey(id, name, tag, logo_url)'
  const rows = await rest<Array<Record<string, unknown>>>(env, `matches?id=eq.${id}&select=${encodeURIComponent(cols)}`)
  const m = rows?.[0]
  if (!m || !m.home || !m.away) return null
  return {
    id: m.id as string,
    stage: m.stage as string,
    week: m.week as number,
    bracketSlot: (m.bracket_slot as string | null) ?? null,
    status: m.status as string,
    scheduledAt: m.scheduled_at as string,
    timeTbd: Boolean(m.time_tbd),
    homeSeries: (m.home_series as number | null) ?? null,
    awaySeries: (m.away_series as number | null) ?? null,
    winnerTeamId: (m.winner_team_id as string | null) ?? null,
    forfeitTeamId: (m.forfeit_team_id as string | null) ?? null,
    doubleForfeit: Boolean(m.double_forfeit),
    bestOf: (m.best_of as number) ?? 3,
    home: team(m.home as TeamRow),
    away: team(m.away as TeamRow),
  }
}

type StandingRow = { team_id: string; rank: number; wins: number; losses: number; map_diff: number }

async function seasonInfo(env: Env, seasonId: string) {
  const [season, table, final] = await Promise.all([
    rest<Array<{ name: string; champion_team_id: string | null }>>(env, `seasons?id=eq.${seasonId}&select=name,champion_team_id`),
    rpc<StandingRow[]>(env, 'division_standings', { p_season_id: seasonId }),
    rest<Array<{ winner_team_id: string | null }>>(env, `matches?season_id=eq.${seasonId}&bracket_slot=eq.F&status=in.(confirmed,forfeit)&select=winner_team_id`),
  ])
  return {
    name: season?.[0]?.name ?? null,
    // One per division.
    championIds: [season?.[0]?.champion_team_id, ...(final ?? []).map((m) => m.winner_team_id)],
    table: table ?? [],
  }
}

export async function loadTeam(env: Env, id: string): Promise<OgTeamCard | null> {
  const rows = await rest<Array<TeamRow & { banner_url: string | null; season_id: string }>>(env, `teams?id=eq.${id}&select=id,name,tag,logo_url,banner_url,season_id`)
  const t = rows?.[0]
  if (!t) return null
  const s = await seasonInfo(env, t.season_id)
  const row = s.table.find((r) => r.team_id === id)
  return {
    team: { ...team(t), bannerUrl: t.banner_url },
    seasonName: s.name,
    standing: row && row.wins + row.losses > 0 ? { rank: row.rank, wins: row.wins, losses: row.losses, mapDiff: row.map_diff, teams: s.table.length } : null,
    champion: s.championIds.includes(id),
  }
}

type SeasonLine = { season_id: string; season_name: string; team_tag: string | null; kills: number; deaths: number; maps_played: number; map_wins: number }

/** A player with their latest season's line (or one season's, for a recap). */
export async function loadPlayer(env: Env, id: string, seasonId?: string): Promise<OgPlayerCard | null> {
  const [dir, seasons] = await Promise.all([
    rpc<Array<{ id: string; activision_id: string | null; avatar_url: string | null; team_name: string | null; team_tag: string | null; team_logo_url: string | null }>>(
      env,
      'player_directory',
      { p_player_id: id, p_limit: 1 },
    ),
    rpc<SeasonLine[]>(env, 'player_seasons', { p_user_id: id }),
  ])
  const p = dir?.[0]
  if (!p) return null
  const l = seasonId ? seasons?.find((s) => s.season_id === seasonId) : seasons?.[0]
  return {
    id,
    name: p.activision_id?.replace(/#\d+$/, '') || 'Player',
    avatarUrl: p.avatar_url,
    team: p.team_tag ? { tag: p.team_tag, name: p.team_name ?? p.team_tag, logoUrl: p.team_logo_url } : null,
    line: l ? { kills: l.kills, deaths: l.deaths, maps: l.maps_played, mapWins: l.map_wins, seasonName: l.season_name, teamTag: l.team_tag } : null,
  }
}

// ---- Words shared by the image and the meta tags ------------------------------------------

const SLOTS: Record<string, string> = { QF1: 'Quarterfinal 1', QF2: 'Quarterfinal 2', QF3: 'Quarterfinal 3', QF4: 'Quarterfinal 4', SF1: 'Semifinal 1', SF2: 'Semifinal 2', F: 'Final' }
export const matchLabel = (m: OgMatch) =>
  m.stage === 'playoff' ? `Playoffs · ${(m.bracketSlot && SLOTS[m.bracketSlot]) ?? 'Playoffs'}` : m.stage === 'preseason' || m.week === 0 ? 'Preseason' : `Week ${m.week}`

/** Series score from each side; a forfeit counts as the full series. */
export function seriesScore(m: OgMatch): [number, number] | null {
  if (m.status === 'forfeit') {
    const need = Math.floor(m.bestOf / 2) + 1
    if (m.doubleForfeit) return [0, 0]
    return m.forfeitTeamId === m.home.id ? [0, need] : [need, 0]
  }
  if (m.status !== 'confirmed') return null
  return [m.homeSeries ?? 0, m.awaySeries ?? 0]
}

export function leagueTime(iso: string): string {
  return new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }).format(new Date(iso)) + ' ET'
}

export function matchStatusLine(m: OgMatch): string {
  const score = seriesScore(m)
  if (m.status === 'forfeit') return m.doubleForfeit ? 'Double forfeit' : `${m.forfeitTeamId === m.home.id ? m.home.tag : m.away.tag} forfeited`
  if (score) return 'Final'
  if (m.status === 'cancelled') return 'Canceled'
  if (m.status === 'live') return 'Live now'
  if (m.timeTbd) return `Time TBD · play by ${leagueTime(m.scheduledAt)}`
  return leagueTime(m.scheduledAt)
}

export const ordinal = (n: number) => {
  const teen = n % 100 >= 11 && n % 100 <= 13
  return `${n}${teen ? 'th' : (['th', 'st', 'nd', 'rd'][n % 10] ?? 'th')}`
}
export const kd = (k: number, d: number) => (k / Math.max(d, 1)).toFixed(2)
