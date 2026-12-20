/**
 * The weekly recap in #announcements: last week's results, the biggest upset, win streaks, top players,
 * standings movers and this week's match to watch. Regular season only, no pings. Pure (tested in
 * recap_messages_test.ts); recap_flow.ts loads the data and sends it.
 */
import { escapeMarkdown } from './audit_feed.ts'
import type { Embed, MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import { addDays, dayLabel, mondayOf, zonedDate, zonedToUtc } from './time.ts'

export interface RecapWindow {
  /** Last week: Monday 12 AM to this Monday 12 AM, league time. */
  from: string
  to: string
  /** The end of this week. */
  next: string
  /** Last week's Monday (YYYY-MM-DD). */
  monday: string
}

/** Due from noon to midnight league time on Mondays, so a late start never posts an old recap midweek. */
export function recapWindow(now: Date): RecapWindow | null {
  const today = zonedDate(now)
  if (mondayOf(today) !== today || now < zonedToUtc(today, '12:00')) return null
  const at = (date: string) => zonedToUtc(date, '00:00').toISOString()
  const monday = addDays(today, -7)
  return { from: at(monday), to: at(today), next: at(addDays(today, 7)), monday }
}

export interface RecapTeam {
  id: string
  name: string
  divisionId: string | null
  banned: boolean
}
/** One team's side of a counted, settled regular-season match (match_results_v). */
export interface RecapResult {
  teamId: string
  opponentId: string
  scheduledAt: string
  won: boolean
  mapsWon: number
  mapsLost: number
  decidingDiff: number
}
export interface RecapMatch {
  id: string
  week: number
  status: string
  scheduledAt: string
  timeTbd: boolean
  counted: boolean
  homeId: string
  awayId: string
  homeSeries: number | null
  awaySeries: number | null
  winnerId: string | null
  doubleForfeit: boolean
}
export interface RecapPlayer {
  name: string
  teamTag: string | null
  maps: number
  kills: number
  deaths: number
  kd: number
}
export interface Standing {
  rank: number
  played: number
  wins: number
  losses: number
}

const before = (iso: string, limit: string) => Date.parse(iso) < Date.parse(limit)

/**
 * Standings from the results up to a moment, ranked within each division: the order of
 * division_standings() (rule 5.5), which only knows today's.
 */
export function standingsAt(teams: readonly RecapTeam[], results: readonly RecapResult[], until: string): Map<string, Standing> {
  const past = results.filter((r) => before(r.scheduledAt, until))
  const rows = teams.map((team) => {
    const mine = past.filter((r) => r.teamId === team.id)
    const sum = (f: (r: RecapResult) => number) => mine.reduce((n, r) => n + f(r), 0)
    const wins = mine.filter((r) => r.won).length
    return {
      team,
      mine,
      played: mine.length,
      wins,
      pct: mine.length ? Math.round((wins * 1000) / mine.length) / 10 : 0,
      diff: sum((r) => r.mapsWon - r.mapsLost),
      deciding: sum((r) => r.decidingDiff),
    }
  })
  type Row = (typeof rows)[number]
  // Series won against the teams tied with it on win % and map differential.
  const headToHead = new Map(
    rows.map((r) => {
      const tied = new Set(
        rows.filter((x) => x !== r && x.team.divisionId === r.team.divisionId && x.pct === r.pct && x.diff === r.diff).map((x) => x.team.id),
      )
      return [r.team.id, r.mine.filter((m) => m.won && tied.has(m.opponentId)).length]
    }),
  )
  const h2h = (r: Row) => headToHead.get(r.team.id) ?? 0
  rows.sort(
    (a, b) =>
      b.pct - a.pct || b.diff - a.diff || h2h(b) - h2h(a) || b.deciding - a.deciding || b.wins - a.wins || a.team.name.localeCompare(b.team.name),
  )
  const out = new Map<string, Standing>()
  const ranked = new Map<string | null, number>()
  for (const r of rows) {
    const rank = (ranked.get(r.team.divisionId) ?? 0) + 1
    ranked.set(r.team.divisionId, rank)
    out.set(r.team.id, { rank, played: r.played, wins: r.wins, losses: r.played - r.wins })
  }
  return out
}

/** Places between the teams that make a win an upset, and places moved that are worth a line. */
const MIN_PLACES = 2
const MIN_STREAK = 3
const MAX_STREAK_TEAMS = 3
const MAX_MOVERS = 3
/** Room for the results in an embed's description (Discord allows 4096 characters). */
const RESULTS_MAX = 3500

const ordinal = (n: number) => {
  const tens = n % 100
  return `${n}${tens >= 11 && tens <= 13 ? 'th' : (['th', 'st', 'nd', 'rd'][n % 10] ?? 'th')}`
}

export interface RecapData {
  seasonName: string
  window: RecapWindow
  /** Top division first. Only named when there are several. */
  divisions: { id: string; name: string }[]
  /** The teams in the standings. */
  teams: RecapTeam[]
  /** Teams no longer in the season: only their names, for old results. */
  otherTeams?: { id: string; name: string }[]
  results: RecapResult[]
  /** Regular-season matches of last week and this week. */
  matches: RecapMatch[]
  /** Last week's best K/D, 2+ maps. */
  players: RecapPlayer[]
}

/** Null when nothing was settled last week. */
export function recapMessage(d: RecapData, siteUrl: string): MessagePayload | null {
  const { from, to, next } = d.window
  const inWeek = (m: RecapMatch, start: string, end: string) => !before(m.scheduledAt, start) && before(m.scheduledAt, end)
  const last = d.matches
    .filter((m) => inWeek(m, from, to) && m.counted && m.status !== 'cancelled')
    .sort((a, b) => Date.parse(a.scheduledAt) - Date.parse(b.scheduledAt))
  const settled = last.filter((m) => m.status === 'confirmed' || m.status === 'forfeit')
  if (!settled.length) return null

  const teams = new Map(d.teams.map((t) => [t.id, t]))
  const names = new Map([...(d.otherTeams ?? []), ...d.teams].map((t) => [t.id, t.name]))
  const name = (id: string) => escapeMarkdown(names.get(id) ?? 'Unknown team')
  const several = d.divisions.length > 1
  const divisionOf = (id: string) => d.divisions.find((x) => x.id === teams.get(id)?.divisionId) ?? null
  const inDivision = (id: string) => (several && divisionOf(id) ? ` in ${escapeMarkdown(divisionOf(id)!.name)}` : '')
  const was = standingsAt(d.teams, d.results, from)
  const now = standingsAt(d.teams, d.results, to)
  const active = d.teams.filter((t) => !t.banned)

  // ---- Results -----------------------------------------------------------------
  const score = (m: RecapMatch) => {
    if (m.doubleForfeit) return `${name(m.homeId)} vs ${name(m.awayId)}: both teams forfeited`
    const homeWon = m.winnerId === m.homeId
    const [winner, loser] = homeWon ? [m.homeId, m.awayId] : [m.awayId, m.homeId]
    if (m.status === 'forfeit') return `**${name(winner)}** beat ${name(loser)} by forfeit`
    const [w, l] = homeWon ? [m.homeSeries, m.awaySeries] : [m.awaySeries, m.homeSeries]
    return `**${name(winner)}** ${w ?? 0}–${l ?? 0} ${name(loser)}`
  }
  const groups = several
    ? [...d.divisions, null].map((x) => ({ heading: x?.name ?? 'Other matches', matches: settled.filter((m) => (divisionOf(m.homeId)?.id ?? null) === (x?.id ?? null)) }))
    : [{ heading: null, matches: settled }]
  const lines: string[] = []
  let length = 0
  let left = settled.length
  for (const g of groups) {
    if (!g.matches.length || length > RESULTS_MAX) continue
    if (g.heading) lines.push(`${lines.length ? '\n' : ''}__${escapeMarkdown(g.heading)}__`)
    for (const m of g.matches) {
      const line = score(m)
      length += line.length + 1
      if (length > RESULTS_MAX) break
      lines.push(line)
      left--
    }
  }
  if (left) lines.push(`…and ${left} more on the site.`)
  const open = last.length - settled.length
  if (open) lines.push(`\n${open} ${open === 1 ? 'match is' : 'matches are'} still waiting for a result.`)

  const fields: NonNullable<Embed['fields']> = []
  const add = (title: string, value: string[]) => {
    if (value.length) fields.push({ name: title, value: value.join('\n').slice(0, 1024) })
  }

  // ---- Biggest upset: the winner was furthest below the loser when the week began ---
  const upset = settled
    .filter((m) => m.status === 'confirmed' && m.winnerId && teams.get(m.homeId)?.divisionId === teams.get(m.awayId)?.divisionId)
    .map((m) => {
      const winnerId = m.winnerId!
      const loserId = winnerId === m.homeId ? m.awayId : m.homeId
      const [w, l] = [was.get(winnerId), was.get(loserId)]
      return { winnerId, loserId, w: w?.rank ?? 0, l: l?.rank ?? 0, gap: w?.played && l?.played ? w.rank - l.rank : 0 }
    })
    .filter((x) => x.gap >= MIN_PLACES)
    .sort((a, b) => b.gap - a.gap)[0]
  if (upset) {
    add('Biggest upset', [`**${name(upset.winnerId)}** (${ordinal(upset.w)}) beat ${name(upset.loserId)} (${ordinal(upset.l)})${inDivision(upset.loserId)}`])
  }

  // ---- Longest active win streak ---------------------------------------------------
  const streaks = active.map((t) => {
    const mine = d.results
      .filter((r) => r.teamId === t.id && before(r.scheduledAt, to))
      .sort((a, b) => Date.parse(b.scheduledAt) - Date.parse(a.scheduledAt))
    const lost = mine.findIndex((r) => !r.won)
    return { id: t.id, streak: lost < 0 ? mine.length : lost }
  })
  const longest = Math.max(0, ...streaks.map((s) => s.streak))
  const hottest = streaks.filter((s) => s.streak === longest)
  if (longest >= MIN_STREAK && hottest.length <= MAX_STREAK_TEAMS) {
    add('Longest win streak', [`${hottest.map((s) => `**${name(s.id)}**`).join(', ')}: ${longest} series in a row`])
  }

  // ---- Top players -----------------------------------------------------------------
  add(
    'Top players',
    d.players.map(
      (p, i) =>
        `${i + 1}. **${escapeMarkdown(p.name.replace(/#\d+$/, ''))}**${p.teamTag ? ` [${p.teamTag}]` : ''} · ${p.kd.toFixed(2)} K/D · ${p.kills}–${p.deaths} in ${p.maps} maps`,
    ),
  )

  // ---- Standings movers --------------------------------------------------------------
  const moves = active
    .map((t) => ({ id: t.id, from: was.get(t.id)!, to: now.get(t.id)! }))
    .filter((x) => x.from.played > 0)
    .map((x) => ({ ...x, by: x.from.rank - x.to.rank }))
    .filter((x) => Math.abs(x.by) >= MIN_PLACES)
    .sort((a, b) => Math.abs(b.by) - Math.abs(a.by) || a.to.rank - b.to.rank)
  const moveLine = (x: (typeof moves)[number]) => `${x.by > 0 ? '▲' : '▼'} **${name(x.id)}** ${ordinal(x.from.rank)} → ${ordinal(x.to.rank)}${inDivision(x.id)}`
  add('Standings movers', [
    ...moves.filter((x) => x.by > 0).slice(0, MAX_MOVERS).map(moveLine),
    ...moves.filter((x) => x.by < 0).slice(0, MAX_MOVERS).map(moveLine),
  ])

  // ---- Match to watch: the two highest-placed teams that meet this week ------------------
  const watch = d.matches
    .filter((m) => inWeek(m, to, next) && m.counted && ['scheduled', 'checkin_open', 'live'].includes(m.status))
    .flatMap((m) => {
      const [h, a] = [now.get(m.homeId), now.get(m.awayId)]
      const banned = teams.get(m.homeId)?.banned || teams.get(m.awayId)?.banned
      return h?.played && a?.played && !banned ? [{ m, h, a }] : []
    })
    .sort(
      (x, y) =>
        x.h.rank + x.a.rank - (y.h.rank + y.a.rank) ||
        Math.abs(x.h.rank - x.a.rank) - Math.abs(y.h.rank - y.a.rank) ||
        Date.parse(x.m.scheduledAt) - Date.parse(y.m.scheduledAt),
    )[0]
  if (watch) {
    const side = (id: string, s: Standing) => `**${name(id)}** (${ordinal(s.rank)}, ${s.wins}–${s.losses})`
    add('Match to watch this week', [
      `${side(watch.m.homeId, watch.h)} vs ${side(watch.m.awayId, watch.a)}${inDivision(watch.m.homeId)}`,
      `${watch.m.timeTbd ? 'No time agreed yet' : discordTime(watch.m.scheduledAt)} · [Match page](${siteUrl}/matches/${watch.m.id})`,
    ])
  }

  const week = settled[0]!.week
  const oneWeek = settled.every((m) => m.week === week)
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: `${d.seasonName}: ${oneWeek ? `Week ${week} recap` : `recap for the week of ${dayLabel(d.window.monday)}`}`,
        url: `${siteUrl}/matches`,
        description: `${lines.join('\n')}\n\n[Standings](${siteUrl}/standings) · [Leaderboard](${siteUrl}/leaderboard)`,
        fields,
      }),
    ],
  }
}
