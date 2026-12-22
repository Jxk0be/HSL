/**
 * /team, /next, /bracket and /compare replies. Pure (tested in league_messages_test.ts); the reads are
 * in discord-interactions/league.ts. Public replies: no pings, no Discord ids.
 */
import { escapeMarkdown } from './audit_feed.ts'
import type { Embed, MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { discordTime, weekLabel } from './match_messages.ts'
import { slotTitle } from './playoff_channels.ts'
import type { StatLine } from './stats_messages.ts'

const gamertag = (name: string) => escapeMarkdown(name.replace(/#\d+$/, ''))
const reply = (embed: Parameters<typeof halEmbed>[0]): MessagePayload => ({ allowed_mentions: { parse: [] }, embeds: [halEmbed(embed)] })

// ---- Matches ---------------------------------------------------------------------
export interface LeagueTeam {
  id: string
  name: string
  tag: string
}
export interface LeagueMatch {
  id: string
  week: number
  stage: string
  slot: string | null
  round: number | null
  status: string
  scheduledAt: string
  timeTbd: boolean
  playBy: string | null
  /** The teams agree on a time by then; after it Staff set it. */
  scheduleBy?: string | null
  home: LeagueTeam
  away: LeagueTeam
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  live: boolean
  streamUrl: string | null
  /** Who claimed the cast, and their channel. */
  caster: { name: string; streamUrl: string | null } | null
}

const UPCOMING = ['scheduled', 'checkin_open', 'live']
/** A match this long past its start has been played and waits on reports (not playoff matches: that night runs late and staff score them). */
const OVER_AFTER_MS = 3 * 3600_000

/** What a team plays next: a live match, else the earliest one. Matches past their deadline with no time come last. */
export function nextMatch(matches: readonly LeagueMatch[], teamId: string, now: number): LeagueMatch | null {
  const start = (m: LeagueMatch) => Date.parse((m.timeTbd && m.playBy) || m.scheduledAt)
  const rank = (m: LeagueMatch) => (m.live || m.status === 'live' ? 0 : m.timeTbd && start(m) < now ? 2 : 1)
  return (
    matches
      .filter((m) => (m.home.id === teamId || m.away.id === teamId) && UPCOMING.includes(m.status))
      .filter((m) => rank(m) !== 1 || m.timeTbd || m.stage === 'playoff' || start(m) > now - OVER_AFTER_MS)
      .sort((a, b) => rank(a) - rank(b) || start(a) - start(b))[0] ?? null
  )
}

const stageLabel = (m: LeagueMatch) => (m.stage === 'playoff' ? slotTitle(m.slot, m.round) : weekLabel(m.week))
const opponent = (m: LeagueMatch, teamId: string) => (m.home.id === teamId ? m.away : m.home)

function whenLine(m: LeagueMatch, now: number): string {
  if (m.live || m.status === 'live') return '**Live now**'
  if (!m.timeTbd) return `${discordTime(m.scheduledAt)} (${discordTime(m.scheduledAt, 'R')})`
  if (!m.playBy) return 'No time agreed yet.'
  if (m.scheduleBy) {
    return Date.parse(m.scheduleBy) > now
      ? `No time agreed yet. The teams have until ${discordTime(m.scheduleBy)} (${discordTime(m.scheduleBy, 'R')}).`
      : 'No time agreed. Staff are setting it.'
  }
  return Date.parse(m.playBy) > now
    ? `No time agreed yet. It has to start by ${discordTime(m.playBy)} (${discordTime(m.playBy, 'R')}).`
    : `No time was agreed by the deadline (${discordTime(m.playBy)}).`
}

function streamLine(m: LeagueMatch): string | null {
  if (m.live && m.streamUrl) return `[Watch the stream](${m.streamUrl})`
  if (!m.caster) return null
  const name = gamertag(m.caster.name)
  return `Cast by ${m.caster.streamUrl ? `[${name}](${m.caster.streamUrl})` : name}`
}

export function nextMessage(team: LeagueTeam, m: LeagueMatch | null, siteUrl: string, now = Date.now()): MessagePayload {
  if (!m) {
    return reply({
      title: `${team.name}: no match coming up`,
      url: `${siteUrl}/teams/${team.id}`,
      description: `Nothing on the schedule for **${escapeMarkdown(team.name)}** right now. [All matches](${siteUrl}/matches)`,
    })
  }
  const opp = opponent(m, team.id)
  return reply({
    title: `${team.name} vs ${opp.name}`,
    url: `${siteUrl}/matches/${m.id}`,
    description: [`**${stageLabel(m)}**`, whenLine(m, now), streamLine(m)].filter(Boolean).join('\n'),
  })
}

// ---- /team -----------------------------------------------------------------------
export interface TeamPlayer {
  name: string
  role: string
  captain: boolean
  coCaptain: boolean
}
export interface TeamStanding {
  rank: number
  of: number
  wins: number
  losses: number
  winPct: number
  mapsWon: number
  mapsLost: number
  /** 'W' / 'L', newest first. */
  last5: string[]
}

export function teamMessage(
  d: {
    team: LeagueTeam & { logoUrl: string | null; pending: boolean; banned: boolean }
    seasonName: string
    /** Only named when the season has several. */
    division: string | null
    /** Null until the team has played a series. */
    standing: TeamStanding | null
    players: TeamPlayer[]
    next: LeagueMatch | null
  },
  siteUrl: string,
  now = Date.now(),
): MessagePayload {
  const order = (p: TeamPlayer) => (p.captain ? 0 : p.coCaptain ? 1 : 2)
  const list = (role: string) =>
    d.players
      .filter((p) => p.role === role)
      .sort((a, b) => order(a) - order(b))
      .map((p) => `${gamertag(p.name)}${p.captain ? ' · **Captain**' : p.coCaptain ? ' · Co-captain' : ''}`)
      .join('\n')
  const s = d.standing
  const fields: NonNullable<Embed['fields']> = []
  if (s) {
    fields.push({
      name: 'Record',
      value:
        `**${s.wins}–${s.losses}** (${s.winPct.toFixed(1)}%) · **#${s.rank}** of ${s.of}\n` +
        `Maps ${s.mapsWon}–${s.mapsLost}` +
        (s.last5.length ? `\nLast ${s.last5.length}, newest first: ${s.last5.join(' ')}` : ''),
    })
  }
  const roles = [['starter', 'Starters'], ['sub', 'Subs'], ['manager', 'Manager']] as const
  for (const [role, label] of roles) {
    const value = list(role)
    if (value) fields.push({ name: label, value, inline: true })
  }
  if (d.next) {
    const opp = opponent(d.next, d.team.id)
    fields.push({
      name: 'Next match',
      value: `[${stageLabel(d.next)} vs ${escapeMarkdown(opp.name)}](${siteUrl}/matches/${d.next.id})\n${whenLine(d.next, now)}`,
    })
  }
  const notes = [
    [d.seasonName, d.division].filter((x): x is string => Boolean(x)).map(escapeMarkdown).join(' · '),
    d.team.banned ? '**Banned from the league.**' : null,
    d.team.pending ? 'Waiting for Staff to approve the team.' : null,
    s || d.team.pending ? null : 'No series played yet.',
  ]
  return reply({
    title: `[${d.team.tag}] ${d.team.name}`,
    url: `${siteUrl}/teams/${d.team.id}`,
    thumbnail: d.team.logoUrl ? { url: d.team.logoUrl } : undefined,
    description: notes.filter(Boolean).join('\n'),
    fields,
  })
}

// ---- /bracket --------------------------------------------------------------------
/** The bracket's layout (mirrors SLOTS in apps/web/src/lib/bracket.ts and playoff_slots()). */
const ROUNDS = [
  ['Quarterfinals', [['QF1', 'seed:1', 'seed:8'], ['QF2', 'seed:4', 'seed:5'], ['QF3', 'seed:2', 'seed:7'], ['QF4', 'seed:3', 'seed:6']]],
  ['Semifinals', [['SF1', 'W:QF1', 'W:QF2'], ['SF2', 'W:QF3', 'W:QF4']]],
  ['Final', [['F', 'W:SF1', 'W:SF2']]],
] as const
const BRACKET_TEAMS = 8

const isSettled = (m: LeagueMatch) => (m.status === 'confirmed' || m.status === 'forfeit') && Boolean(m.winnerTeamId)
const winnerOf = (m: LeagueMatch) => (m.winnerTeamId === m.home.id ? m.home : m.away)

export function bracketMessage(
  d: { seasonName: string; seeds: LeagueTeam[]; matches: readonly LeagueMatch[] },
  siteUrl: string,
  now = Date.now(),
): MessagePayload {
  const live = new Map(d.matches.filter((m) => m.slot && m.status !== 'cancelled').map((m) => [m.slot!, m]))
  const seedOf = (t: LeagueTeam) => {
    const i = d.seeds.findIndex((s) => s.id === t.id)
    return i < 0 ? '' : `(${i + 1}) `
  }
  const team = (t: LeagueTeam) => `${seedOf(t)}${escapeMarkdown(t.name)}`
  /** The higher seed of a quarterfinal whose lower seed doesn't exist (fewer than 8 teams). */
  const bye = (slot: string): LeagueTeam | null => {
    const def = ROUNDS[0][1].find(([s]) => s === slot)
    return def && Number(def[2].slice(5)) > d.seeds.length ? (d.seeds[Number(def[1].slice(5)) - 1] ?? null) : null
  }
  const source = (src: string) => {
    const [kind, ref] = src.split(':') as [string, string]
    if (kind === 'seed') {
      const t = d.seeds[Number(ref) - 1]
      return t ? team(t) : `Seed ${ref}`
    }
    const through = bye(ref)
    if (through) return team(through)
    const from = live.get(ref)
    return from && isSettled(from) ? team(winnerOf(from)) : `Winner of ${ref.replace(/(\d)/, ' $1')}`
  }
  const line = ([slot, home, away]: readonly [string, string, string]) => {
    const m = live.get(slot)
    const through = bye(slot)
    if (through) return `${team(through)} · bye`
    if (!m) return `${source(home)} vs ${source(away)}`
    if (isSettled(m)) {
      const bold = (t: LeagueTeam) => (t.id === m.winnerTeamId ? `**${team(t)}**` : team(t))
      if (m.status !== 'forfeit') return `${bold(m.home)} **${m.homeSeries ?? 0}–${m.awaySeries ?? 0}** ${bold(m.away)}`
      return `**${team(winnerOf(m))}** beat (forfeit) ${team(m.winnerTeamId === m.home.id ? m.away : m.home)}`
    }
    const when = m.live || m.status === 'live' ? '**live**' : Date.parse(m.scheduledAt) > now ? discordTime(m.scheduledAt, 'f') : 'up now'
    return `${team(m.home)} vs ${team(m.away)} · ${when}`
  }
  const final = live.get('F')
  return reply({
    title: `${d.seasonName} playoffs`,
    url: `${siteUrl}/playoffs`,
    description: final && isSettled(final) ? `Champions: **${escapeMarkdown(winnerOf(final).name)}**` : undefined,
    fields: ROUNDS.map(([name, slots]) => ({ name, value: slots.map(line).join('\n') })),
  })
}

/** Before there's a bracket: who would play whom if the season ended today. Teams in standings order. */
export function projectedBracketMessage(
  d: { seasonName: string; groups: { name: string | null; teams: LeagueTeam[] }[] },
  siteUrl: string,
): MessagePayload {
  const fields = d.groups
    .filter((g) => g.teams.length)
    .map((g) => {
      const t = (n: number) => (g.teams[n - 1] ? `(${n}) ${escapeMarkdown(g.teams[n - 1]!.name)}` : `(${n}) open`)
      const pairs = ROUNDS[0][1].map(([, home, away]) => `${t(Number(home.slice(5)))} vs ${t(Number(away.slice(5)))}`)
      const out = g.teams.slice(BRACKET_TEAMS, BRACKET_TEAMS + 2).map((x) => escapeMarkdown(x.name))
      return { name: g.name ?? 'Quarterfinals', value: [...pairs, out.length ? `Just outside: ${out.join(', ')}` : null].filter(Boolean).join('\n') }
    })
  return reply({
    title: `${d.seasonName}: if the playoffs started today`,
    url: `${siteUrl}/standings`,
    description: fields.length
      ? `The top ${BRACKET_TEAMS} in the standings make it. The real bracket is set once every regular-season match is settled.`
      : 'No series played yet. Once there are standings, this shows who would be in.',
    fields: fields.length ? fields : undefined,
  })
}

// ---- /compare --------------------------------------------------------------------
export interface CareerLine {
  maps: number
  kills: number
  deaths: number
  mapWins: number
}
export interface HistoryLine {
  matchId: string
  won: boolean | null
  kills: number
  deaths: number
}
export interface ComparePlayer {
  name: string
  /** Null for someone without an account on the site. */
  profileId: string | null
  season: StatLine | null
  career: CareerLine | null
  history: HistoryLine[]
}

export interface HeadToHead {
  against: number
  together: number
  winsA: number
  winsB: number
  a: { kills: number; deaths: number }
  b: { kills: number; deaths: number }
}

/** Matches both have stats in: different results mean opposite teams (headToHead on the site). */
export function headToHead(a: readonly HistoryLine[], b: readonly HistoryLine[]): HeadToHead {
  const theirs = new Map(b.map((l) => [l.matchId, l]))
  const out: HeadToHead = { against: 0, together: 0, winsA: 0, winsB: 0, a: { kills: 0, deaths: 0 }, b: { kills: 0, deaths: 0 } }
  for (const mine of a) {
    const other = theirs.get(mine.matchId)
    if (!other || mine.won === null || other.won === null) continue
    if (mine.won === other.won) {
      out.together++
      continue
    }
    out.against++
    if (mine.won) out.winsA++
    else out.winsB++
    for (const [side, l] of [[out.a, mine], [out.b, other]] as const) {
      side.kills += l.kills
      side.deaths += l.deaths
    }
  }
  return out
}

const ratio = (kills: number, deaths: number) => (deaths === 0 ? kills : kills / deaths).toFixed(2)
const NAME_WIDTH = 12

/** A monospace table that fits a phone: label, player 1, player 2. */
function compareTable(names: [string, string], a: CareerLine | null, b: CareerLine | null): string {
  const cell = (s: string) => s.slice(0, NAME_WIDTH).padStart(NAME_WIDTH)
  const row = (label: string, value: (l: CareerLine) => string) => `${label.padEnd(6)} ${cell(a ? value(a) : '-')} ${cell(b ? value(b) : '-')}`
  // Backticks would end the code block.
  const head = names.map((n) => cell(n.replace(/#\d+$/, '').replace(/`/g, "'"))).join(' ')
  return [
    '```',
    `${' '.repeat(6)} ${head}`,
    row('K/D', (l) => ratio(l.kills, l.deaths)),
    row('Kills', (l) => String(l.kills)),
    row('Deaths', (l) => String(l.deaths)),
    row('Maps', (l) => String(l.maps)),
    row('Win %', (l) => `${((l.mapWins / Math.max(l.maps, 1)) * 100).toFixed(1)}%`),
    '```',
  ].join('\n')
}

export function compareMessage(d: { seasonName: string; a: ComparePlayer; b: ComparePlayer }, siteUrl: string): MessagePayload {
  const { a, b } = d
  const names: [string, string] = [a.name, b.name]
  const title = `${a.name.replace(/#\d+$/, '')} vs ${b.name.replace(/#\d+$/, '')}`
  const line = (s: StatLine | null): CareerLine | null => s && { maps: s.maps_played, kills: s.kills, deaths: s.deaths, mapWins: s.map_wins }
  const career = (p: ComparePlayer) => (p.career?.maps ? p.career : null)
  const url = a.profileId && b.profileId ? `${siteUrl}/compare?a=${a.profileId}&b=${b.profileId}` : undefined

  const fields: NonNullable<Embed['fields']> = []
  if (a.season || b.season) fields.push({ name: d.seasonName, value: compareTable(names, line(a.season), line(b.season)) })
  if (career(a) || career(b)) fields.push({ name: 'Career', value: compareTable(names, career(a), career(b)) })
  if (!fields.length) return reply({ title, url, description: 'No stats for either player yet. They show up once casters enter a confirmed match.' })

  const h = headToHead(a.history, b.history)
  if (h.against || h.together) {
    const series = (n: number) => `${n} ${n === 1 ? 'match' : 'matches'}`
    fields.push({
      name: 'Head to head',
      value: [
        h.against
          ? `**${gamertag(a.name)} ${h.winsA}–${h.winsB} ${gamertag(b.name)}** in series against each other\n` +
            `K/D in those: ${ratio(h.a.kills, h.a.deaths)} vs ${ratio(h.b.kills, h.b.deaths)}`
          : 'Never played against each other.',
        h.together ? `Teammates in ${series(h.together)}.` : null,
      ].filter(Boolean).join('\n'),
    })
  }
  return reply({ title, url, description: 'Caster stats from confirmed matches. Head to head includes the playoffs.', fields })
}
