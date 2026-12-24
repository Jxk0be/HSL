/**
 * /team, /next, /bracket and /compare: public, answered in the channel. Builders and rules in
 * _shared/league_messages.ts; the numbers come from the same functions the site reads.
 */
import { PLAYOFFS_TBD } from '../_shared/playoffs_tbd.ts'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import type { MessagePayload } from '../_shared/discord.ts'
import { noticeEmbed } from '../_shared/embeds.ts'
import { ephemeral, type Context, type DiscordUser, type Handler } from '../_shared/interactions.ts'
import {
  bracketMessage,
  compareMessage,
  nextMatch,
  nextMessage,
  projectedBracketMessage,
  teamMessage,
  type ComparePlayer,
  type LeagueMatch,
  type LeagueTeam,
} from '../_shared/league_messages.ts'
import { adminClient } from '../_shared/supabase.ts'
import { careerOf, playerKey, statsSeason, toLine } from './stats.ts'

const option = (ctx: Context, name: string): string | null => {
  const v = ctx.interaction.data?.options?.find((o) => o.name === name)?.value
  return typeof v === 'string' && v.trim() ? v.trim() : null
}
const notice = (text: string): MessagePayload => ({ embeds: [noticeEmbed(text)] })

// ---- Teams -----------------------------------------------------------------------
interface SeasonRow {
  id: string
  name: string
}
interface TeamRow extends LeagueTeam {
  status: string
}

/** The season teams are in now (signups included), else the latest that finished. */
async function teamSeason(db: SupabaseClient): Promise<SeasonRow | null> {
  const { data, error } = await db
    .from('seasons')
    .select('id, name')
    .in('status', ['signups', 'regular', 'playoffs'])
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle()
  if (error) throw error
  return (data as SeasonRow | null) ?? (await statsSeason(db))
}

async function seasonTeams(db: SupabaseClient, seasonId: string): Promise<TeamRow[]> {
  const { data, error } = await db.from('teams').select('id, name, tag, status').eq('season_id', seasonId).in('status', ['approved', 'pending']).order('name')
  if (error) throw error
  return (data ?? []) as TeamRow[]
}

const matchesTeam = (t: TeamRow, q: string) => t.name.toLowerCase().includes(q) || t.tag.toLowerCase().includes(q)

/** The picked team (an id from the list, or a typed tag or name), else the caller's own. A string says why not. */
async function findTeam(db: SupabaseClient, season: SeasonRow, picked: string | null, user: DiscordUser): Promise<TeamRow | string> {
  const teams = await seasonTeams(db, season.id)
  if (picked) {
    const q = picked.toLowerCase()
    const exact = teams.find((t) => t.id === picked || t.tag.toLowerCase() === q || t.name.toLowerCase() === q)
    const partial = teams.filter((t) => matchesTeam(t, q))
    return exact ?? (partial.length === 1 ? partial[0]! : "I couldn't find that team. Pick one from the list.")
  }
  const { data, error } = await db
    .from('team_members')
    .select('team_id, profile:profiles!inner(discord_id)')
    .eq('season_id', season.id)
    .eq('is_emergency', false)
    .is('left_at', null)
    .eq('profile.discord_id', user.id)
    .limit(1)
    .maybeSingle()
  if (error) throw error
  return teams.find((t) => t.id === data?.team_id) ?? "You're not on a team this season. Pick one with the `team` option."
}

export const teamAutocomplete: Handler = {
  public: true,
  async run(ctx) {
    const db = adminClient()
    const season = await teamSeason(db)
    if (!season) return { kind: 'autocomplete', choices: [] }
    const q = (option(ctx, 'team') ?? '').toLowerCase()
    const teams = (await seasonTeams(db, season.id)).filter((t) => matchesTeam(t, q))
    return { kind: 'autocomplete', choices: teams.map((t) => ({ name: `${t.name} [${t.tag}]`.slice(0, 100), value: t.id })) }
  },
}

// ---- Matches ---------------------------------------------------------------------
const MATCH_FIELDS =
  'id, week, stage, bracket_slot, playoff_round, status, scheduled_at, time_tbd, play_by, schedule_by, home_series, away_series, winner_team_id, broadcast_live, broadcast_url, ' +
  'home:teams!matches_home_team_id_fkey(id, name, tag), away:teams!matches_away_team_id_fkey(id, name, tag), ' +
  'caster:profiles!matches_broadcast_by_fkey(activision_id, discord_username, stream_url)'

// deno-lint-ignore no-explicit-any
const toMatch = (m: any): LeagueMatch => ({
  id: m.id,
  week: m.week,
  stage: m.stage,
  slot: m.bracket_slot,
  round: m.playoff_round,
  status: m.status,
  scheduledAt: m.scheduled_at,
  timeTbd: Boolean(m.time_tbd),
  playBy: m.play_by,
  scheduleBy: m.schedule_by,
  home: m.home,
  away: m.away,
  homeSeries: m.home_series,
  awaySeries: m.away_series,
  winnerTeamId: m.winner_team_id,
  live: Boolean(m.broadcast_live),
  streamUrl: m.broadcast_url,
  caster: m.caster ? { name: m.caster.activision_id ?? m.caster.discord_username ?? 'a caster', streamUrl: m.caster.stream_url } : null,
})

async function loadNext(db: SupabaseClient, teamId: string): Promise<LeagueMatch | null> {
  const { data, error } = await db
    .from('matches')
    .select(MATCH_FIELDS)
    .or(`home_team_id.eq.${teamId},away_team_id.eq.${teamId}`)
    .in('status', ['scheduled', 'checkin_open', 'live'])
  if (error) throw error
  return nextMatch((data ?? []).map(toMatch), teamId, Date.now())
}

export const nextCommand: Handler = {
  public: true,
  run(ctx) {
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await teamSeason(db)
        if (!season) return notice('No season is running yet.')
        const team = await findTeam(db, season, option(ctx, 'team'), ctx.user)
        if (typeof team === 'string') return notice(team)
        return nextMessage(team, await loadNext(db, team.id), ctx.deps.siteUrl)
      },
    }
  },
}

export const teamCommand: Handler = {
  public: true,
  run(ctx) {
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await teamSeason(db)
        if (!season) return notice('No season is running yet.')
        const team = await findTeam(db, season, option(ctx, 'team'), ctx.user)
        if (typeof team === 'string') return notice(team)

        const [details, members, divisions, next] = await Promise.all([
          db.from('teams').select('logo_url, banned_at, captain_id, co_captain_id, co_captain_2_id, division_id').eq('id', team.id).single(),
          db
            .from('team_members')
            .select('user_id, role, profile:profiles(activision_id, discord_username)')
            .eq('team_id', team.id)
            .eq('is_emergency', false)
            .is('left_at', null)
            .order('joined_at'),
          db.from('divisions').select('id, name').eq('season_id', season.id),
          loadNext(db, team.id),
        ])
        for (const r of [details, members, divisions]) if (r.error) throw r.error
        const t = details.data!
        const division = (divisions.data ?? []).length > 1 ? (divisions.data!.find((d) => d.id === t.division_id) ?? null) : null
        const table = await db.rpc('division_standings', { p_season_id: season.id, p_division_id: division?.id ?? null })
        if (table.error) throw table.error
        // deno-lint-ignore no-explicit-any
        const rows = (table.data ?? []) as any[]
        const mine = rows.find((r) => r.team_id === team.id)

        return teamMessage(
          {
            team: { ...team, logoUrl: t.logo_url, pending: team.status === 'pending', banned: Boolean(t.banned_at) },
            seasonName: season.name,
            division: division?.name ?? null,
            standing:
              mine && mine.wins + mine.losses > 0
                ? { rank: mine.rank, of: rows.length, wins: mine.wins, losses: mine.losses, winPct: Number(mine.win_pct ?? 0), mapsWon: mine.maps_won, mapsLost: mine.maps_lost, last5: mine.last5 ?? [] }
                : null,
            // deno-lint-ignore no-explicit-any
            players: ((members.data ?? []) as any[]).map((m) => ({
              name: m.profile?.activision_id ?? m.profile?.discord_username ?? 'Player',
              role: m.role,
              captain: m.user_id === t.captain_id,
              coCaptain: m.user_id === t.co_captain_id || m.user_id === t.co_captain_2_id,
            })),
            next,
          },
          ctx.deps.siteUrl,
        )
      },
    }
  },
}

// ---- Bracket ---------------------------------------------------------------------
export const bracketCommand: Handler = {
  public: true,
  run({ deps }) {
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await statsSeason(db)
        if (!season) return notice('No season has started yet.')
        const [bracket, teamRows, divisionRows] = await Promise.all([
          db.from('playoff_brackets').select('division_id, seeds').eq('season_id', season.id),
          db.from('teams').select('id, name, tag, banned_at').eq('season_id', season.id),
          db.from('divisions').select('id, name').eq('season_id', season.id).order('tier').order('name'),
        ])
        if (bracket.error) throw bracket.error
        if (teamRows.error) throw teamRows.error
        if (divisionRows.error) throw divisionRows.error
        const divisions = divisionRows.data ?? []
        const several = divisions.length > 1
        const byId = new Map((teamRows.data ?? []).map((t) => [t.id as string, t as LeagueTeam & { banned_at: string | null }]))

        if (bracket.data?.length) {
          const { data, error } = await db.from('matches').select(`division_id, ${MATCH_FIELDS}`).eq('season_id', season.id).eq('stage', 'playoff')
          if (error) throw error
          // deno-lint-ignore no-explicit-any
          const rows = (data ?? []) as any[]
          // One embed per division, top division first.
          const order = (b: { division_id: string | null }) => divisions.findIndex((d) => d.id === b.division_id)
          const messages = [...bracket.data].sort((a, b) => order(a) - order(b)).map((b) => {
            const seeds = (b.seeds as string[]).map((id) => byId.get(id) ?? { id, name: 'Unknown team', tag: '?' })
            const name = several ? `${season.name} ${divisions[order(b)]?.name ?? ''}`.trim() : season.name
            const own = several ? rows.filter((m) => m.division_id === b.division_id) : rows
            return bracketMessage({ seasonName: name, seeds, matches: own.map(toMatch) }, deps.siteUrl)
          })
          return { ...messages[0]!, embeds: messages.flatMap((m) => m.embeds ?? []) }
        }

        if (PLAYOFFS_TBD) return notice(`${season.name} playoffs: TBD. The format, dates and who qualifies will be announced.`)

        const groups = await Promise.all(
          (several ? divisions : [{ id: null, name: null }]).map(async (d) => {
            const { data, error: e } = await db.rpc('division_standings', { p_season_id: season.id, p_division_id: d.id })
            if (e) throw e
            // deno-lint-ignore no-explicit-any
            const rows = (data ?? []) as any[]
            // Nobody has played: the order means nothing yet. Banned teams are never seeded.
            const started = rows.some((r) => r.wins + r.losses > 0)
            return { name: d.name as string | null, teams: started ? rows.map((r) => byId.get(r.team_id)).filter((t) => t !== undefined && !t.banned_at) as LeagueTeam[] : [] }
          }),
        )
        return projectedBracketMessage({ seasonName: season.name, groups }, deps.siteUrl)
      },
    }
  },
}

// ---- Compare ---------------------------------------------------------------------
async function loadPlayer(db: SupabaseClient, discordId: string, user: DiscordUser | null, regular: ReturnType<typeof toLine>[]): Promise<ComparePlayer> {
  const { profile, key } = await playerKey(db, discordId)
  const season = key ? (regular.find((r) => r.player_key === key) ?? null) : null
  const career = profile ? await careerOf(db, profile.id) : null
  // No career line means no stats, or hidden from the leaderboards: no head to head either.
  const history = profile && career ? await db.rpc('player_match_history', { p_user_id: profile.id }) : null
  if (history?.error) throw history.error
  return {
    name: season?.name ?? profile?.activision_id ?? user?.global_name ?? user?.username ?? 'That player',
    profileId: profile?.id ?? null,
    season,
    career: career && { maps: career.maps, kills: career.kills, deaths: career.deaths, mapWins: career.mapWins },
    // deno-lint-ignore no-explicit-any
    history: ((history?.data ?? []) as any[]).map((l) => ({ matchId: l.match_id, won: l.won, kills: Number(l.kills), deaths: Number(l.deaths) })),
  }
}

export const compareCommand: Handler = {
  public: true,
  run(ctx) {
    const one = option(ctx, 'player1')
    const two = option(ctx, 'player2')
    if (!one) return ephemeral('Pick a player to compare.', 'error')
    // With one player picked, it's you against them.
    const [idA, idB] = two ? [one, two] : [ctx.user.id, one]
    if (idA === idB) return ephemeral(two ? 'Pick two different players.' : 'Pick someone else to compare yourself with, or two players.', 'error')
    const userOf = (id: string) => ctx.interaction.data?.resolved?.users?.[id] ?? (id === ctx.user.id ? ctx.user : null)
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await statsSeason(db)
        if (!season) return notice('No stats yet: the first season has not started.')
        const { data, error } = await db.rpc('season_leaderboard', { p_season_id: season.id })
        if (error) throw error
        const rows = ((data ?? []) as unknown[]).map(toLine)
        const [a, b] = await Promise.all([loadPlayer(db, idA, userOf(idA), rows), loadPlayer(db, idB, userOf(idB), rows)])
        return compareMessage({ seasonName: season.name, a, b }, ctx.deps.siteUrl)
      },
    }
  },
}
