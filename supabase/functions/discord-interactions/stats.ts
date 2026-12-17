/**
 * /stats [player] and /standings: public, answered in the channel. Builders in
 * _shared/stats_messages.ts; stats come from the same functions the site reads
 * (season_leaderboard, player_breakdown, division_standings).
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import type { Handler } from '../_shared/interactions.ts'
import { adminClient } from '../_shared/supabase.ts'
import type { StandingRow } from '../_shared/boards.ts'
import { kdRank, minMapsToRank, standingsMessage, statsMessage, type Career, type StatLine } from '../_shared/stats_messages.ts'

interface SeasonPick {
  id: string
  name: string
  playoff_teams: number | null
}

/** The running season (regular or playoffs), else the latest that finished. */
async function statsSeason(db: SupabaseClient): Promise<SeasonPick | null> {
  const { data: running } = await db
    .from('seasons')
    .select('id, name, playoff_teams')
    .in('status', ['regular', 'playoffs'])
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle()
  if (running) return running as SeasonPick
  const { data: done } = await db
    .from('seasons')
    .select('id, name, playoff_teams')
    .eq('status', 'complete')
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle()
  return (done as SeasonPick | null) ?? null
}

// deno-lint-ignore no-explicit-any
const toLine = (r: any): StatLine => ({
  player_key: String(r.player_key),
  user_id: r.user_id ?? null,
  name: String(r.name ?? 'Player'),
  team_name: r.team_name ?? null,
  team_tag: r.team_tag ?? null,
  maps_played: Number(r.maps_played ?? 0),
  kills: Number(r.kills ?? 0),
  deaths: Number(r.deaths ?? 0),
  kd: Number(r.kd ?? 0),
  map_wins: Number(r.map_wins ?? 0),
  win_pct: Number(r.win_pct ?? 0),
})

export const statsCommand: Handler = {
  public: true,
  run({ interaction, user, deps }) {
    const picked = interaction.data?.options?.find((o) => o.name === 'player')?.value
    const targetId = typeof picked === 'string' && picked ? picked : user.id
    const target = interaction.data?.resolved?.users?.[targetId] ?? (targetId === user.id ? user : null)
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await statsSeason(db)
        if (!season) return statsMessage({ name: target?.global_name ?? target?.username ?? 'That player', profileId: null, seasonName: 'this season', regular: null, regularRank: null, minMaps: 0, playoff: null, career: null }, deps.siteUrl)

        // Registered players are keyed by profile id; people who never signed in by their server member id.
        const { data: profile } = await db.from('profiles').select('id, activision_id, discord_username').eq('discord_id', targetId).maybeSingle()
        let key: string | null = profile?.id ?? null
        if (!key) {
          const { data: member } = await db.from('server_members').select('public_id').eq('discord_id', targetId).maybeSingle()
          key = member?.public_id ? `m:${member.public_id}` : null
        }

        const [reg, po] = await Promise.all([
          db.rpc('season_leaderboard', { p_season_id: season.id, p_stage: 'regular' }),
          db.rpc('season_leaderboard', { p_season_id: season.id, p_stage: 'playoff' }),
        ])
        if (reg.error) throw reg.error
        const regular = ((reg.data ?? []) as unknown[]).map(toLine)
        const playoffs = ((po.data ?? []) as unknown[]).map(toLine)
        const mine = key ? regular.find((r) => r.player_key === key) ?? null : null
        const minePo = key ? playoffs.find((r) => r.player_key === key) ?? null : null

        let career: Career | null = null
        if (profile) {
          const { data } = await db.rpc('player_breakdown', { p_user_id: profile.id })
          // deno-lint-ignore no-explicit-any
          const c = (data as any)?.career
          if (c) career = { maps: Number(c.maps ?? 0), kills: Number(c.kills ?? 0), deaths: Number(c.deaths ?? 0), wins: Number(c.wins ?? 0), losses: Number(c.losses ?? 0), mvps: Number(c.mvps ?? 0), seasons: Number(c.seasons ?? 0) }
        }

        const name = mine?.name ?? minePo?.name ?? profile?.activision_id ?? target?.global_name ?? target?.username ?? profile?.discord_username ?? 'That player'
        return statsMessage(
          {
            name,
            profileId: profile?.id ?? null,
            seasonName: season.name,
            regular: mine,
            regularRank: mine ? kdRank(regular, mine.player_key) : null,
            minMaps: minMapsToRank(regular),
            playoff: minePo,
            career,
          },
          deps.siteUrl,
        )
      },
    }
  },
}

export const standingsCommand: Handler = {
  public: true,
  run({ deps }) {
    return {
      kind: 'deferred',
      async work() {
        const db = adminClient()
        const season = await statsSeason(db)
        if (!season) return standingsMessage({ seasonName: 'HSL', playoffTeams: null, divisions: [] }, deps.siteUrl)
        const { data: divisions } = await db.from('divisions').select('id, name').eq('season_id', season.id).order('tier').order('name')
        const out: { name: string; rows: StandingRow[] }[] = []
        for (const d of divisions ?? []) {
          const { data: rows, error } = await db.rpc('division_standings', { p_season_id: season.id, p_division_id: d.id })
          if (error) throw error
          // deno-lint-ignore no-explicit-any
          out.push({ name: d.name, rows: ((rows ?? []) as any[]).map((r) => ({ rank: r.rank, tag: r.tag, name: r.name, wins: r.wins, losses: r.losses, mapsWon: r.maps_won, mapsLost: r.maps_lost })) })
        }
        return standingsMessage({ seasonName: season.name, playoffTeams: season.playoff_teams, divisions: out }, deps.siteUrl)
      },
    }
  },
}
