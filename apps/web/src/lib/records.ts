/** League records (public.league_records): what the /records page reads, and how each list is shown. */

export interface RecordPlayer {
  ord: number
  player_key: string
  user_id: string | null
  name: string
  avatar_url: string | null
}
export interface MapRecord extends RecordPlayer {
  kills: number
  deaths: number
  map_name: string
  mode_name: string
  match_id: string
  scheduled_at: string
  team_tag: string | null
  opponent_tag: string | null
  season_name: string | null
}
export interface MatchRecord extends RecordPlayer {
  kills: number
  deaths: number
  maps: number
  kd?: number
  match_id: string
  scheduled_at: string
  team_tag: string | null
  opponent_tag: string | null
  season_name: string | null
}
export interface TotalRecord extends RecordPlayer {
  kills?: number
  deaths?: number
  maps: number
  kd?: number
  map_wins?: number
  seasons?: number
  season_name?: string | null
}
export interface TeamRecord {
  ord: number
  team_id: string
  team_name: string
  team_tag: string
  team_logo_url: string | null
  season_name: string | null
  wins: number
  losses?: number
  maps_won?: number
  maps_lost?: number
  started_at?: string
  ended_at?: string
}

export interface LeagueRecords {
  season_id: string | null
  min_kd_maps: number
  kills_map: MapRecord[]
  kills_match: MatchRecord[]
  kd_match: MatchRecord[]
  kills_season: TotalRecord[]
  kills_total: TotalRecord[]
  kd_total: TotalRecord[]
  map_wins: TotalRecord[]
  maps_played: TotalRecord[]
  win_streak: TeamRecord[]
  team_season: TeamRecord[]
}

export const EMPTY_RECORDS: LeagueRecords = {
  season_id: null,
  min_kd_maps: 0,
  kills_map: [],
  kills_match: [],
  kd_match: [],
  kills_season: [],
  kills_total: [],
  kd_total: [],
  map_wins: [],
  maps_played: [],
  win_streak: [],
  team_season: [],
}

/** One line of a record list, ready to draw. */
export interface RecordLine {
  key: string
  rank: number
  name: string
  /** Player or team page; null for people without an account. */
  to: string | null
  avatarUrl: string | null
  /** A team's logo instead of an avatar. */
  team?: { tag: string; name: string; logoUrl: string | null }
  /** The big number. */
  value: string
  /** What happened, under the name ("Lotus · Hijack vs SNT"). */
  detail: string
  /** The match it happened in, when there is one. */
  matchId: string | null
}

export interface RecordBoard {
  key: string
  title: string
  unit: string
  /** True for lists that only make sense across seasons. */
  allTimeOnly?: boolean
  lines: RecordLine[]
}

const kd = (k: number, d: number) => (k / Math.max(d, 1)).toFixed(2)
const vs = (r: { team_tag: string | null; opponent_tag: string | null }) =>
  r.opponent_tag ? `${r.team_tag ? `${r.team_tag} ` : ''}vs ${r.opponent_tag}` : ''
const join = (...parts: (string | null | undefined | false | 0)[]) => parts.filter(Boolean).join(' · ')
const playerTo = (r: RecordPlayer) => (r.user_id ? `/players/${r.user_id}` : null)
const base = (r: RecordPlayer, i: number) => ({ key: `${r.player_key}:${i}`, rank: r.ord, name: r.name, to: playerTo(r), avatarUrl: r.avatar_url })

/** The record boards in page order. `allTime` adds the season name to each line. */
export function recordBoards(r: LeagueRecords, allTime: boolean): RecordBoard[] {
  const season = (s: string | null | undefined) => (allTime ? s : null)
  return [
    {
      key: 'kills_map',
      title: 'Most kills in a map',
      unit: 'kills',
      lines: r.kills_map.map((x, i) => ({
        ...base(x, i),
        value: String(x.kills),
        detail: join(`${x.map_name} ${x.mode_name}`, vs(x), `${x.deaths} deaths`, season(x.season_name)),
        matchId: x.match_id,
      })),
    },
    {
      key: 'kills_match',
      title: 'Most kills in a match',
      unit: 'kills',
      lines: r.kills_match.map((x, i) => ({
        ...base(x, i),
        value: String(x.kills),
        detail: join(vs(x), `${x.maps} ${x.maps === 1 ? 'map' : 'maps'}`, `${x.deaths} deaths`, season(x.season_name)),
        matchId: x.match_id,
      })),
    },
    {
      key: 'kd_match',
      title: 'Best K/D in a match',
      unit: 'K/D',
      lines: r.kd_match.map((x, i) => ({
        ...base(x, i),
        value: kd(x.kills, x.deaths),
        detail: join(vs(x), `${x.kills}–${x.deaths} over ${x.maps} maps`, season(x.season_name)),
        matchId: x.match_id,
      })),
    },
    {
      key: 'kd_total',
      title: allTime ? 'Best career K/D' : 'Best K/D',
      unit: 'K/D',
      lines: r.kd_total.map((x, i) => ({
        ...base(x, i),
        value: kd(x.kills ?? 0, x.deaths ?? 0),
        detail: join(`${x.kills}–${x.deaths}`, `${x.maps} maps`),
        matchId: null,
      })),
    },
    {
      key: 'kills_total',
      title: allTime ? 'Most career kills' : 'Most kills',
      unit: 'kills',
      lines: r.kills_total.map((x, i) => ({
        ...base(x, i),
        value: String(x.kills),
        detail: join(`${x.maps} maps`, allTime && x.seasons && x.seasons > 1 && `${x.seasons} seasons`),
        matchId: null,
      })),
    },
    {
      key: 'kills_season',
      title: 'Most kills in a season',
      unit: 'kills',
      allTimeOnly: true,
      lines: r.kills_season.map((x, i) => ({
        ...base(x, i),
        value: String(x.kills),
        detail: join(x.season_name, `${x.maps} maps`),
        matchId: null,
      })),
    },
    {
      key: 'map_wins',
      title: 'Most map wins',
      unit: 'wins',
      lines: r.map_wins.map((x, i) => ({
        ...base(x, i),
        value: String(x.map_wins),
        detail: `of ${x.maps} maps played`,
        matchId: null,
      })),
    },
    {
      key: 'maps_played',
      title: 'Most maps played',
      unit: 'maps',
      lines: r.maps_played.map((x, i) => ({
        ...base(x, i),
        value: String(x.maps),
        detail: join(allTime && x.seasons && x.seasons > 1 && `${x.seasons} seasons`),
        matchId: null,
      })),
    },
  ].filter((b) => allTime || !b.allTimeOnly)
}

/** The team boards: longest win streak and best season record. */
export function teamBoards(r: LeagueRecords, allTime: boolean): RecordBoard[] {
  const line = (x: TeamRecord, i: number, value: string, detail: string): RecordLine => ({
    key: `${x.team_id}:${i}`,
    rank: x.ord,
    name: x.team_name,
    to: `/teams/${x.team_id}`,
    avatarUrl: null,
    team: { tag: x.team_tag, name: x.team_name, logoUrl: x.team_logo_url },
    value,
    detail,
    matchId: null,
  })
  return [
    {
      key: 'win_streak',
      title: 'Longest win streak',
      unit: 'series',
      lines: r.win_streak.map((x, i) => line(x, i, String(x.wins), join(`${x.wins} series won in a row`, allTime && x.season_name))),
    },
    {
      key: 'team_season',
      title: allTime ? 'Best season record' : 'Best record',
      unit: 'series',
      lines: r.team_season.map((x, i) =>
        line(x, i, `${x.wins}–${x.losses}`, join(`maps ${x.maps_won}–${x.maps_lost}`, allTime && x.season_name)),
      ),
    },
  ]
}
