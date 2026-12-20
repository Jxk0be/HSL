/**
 * Posts the weekly recap (recap_messages.ts) in #announcements on Mondays from noon ET. Claimed in
 * announcement_posts (key 'recap'), so each week is posted once.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage, type MessagePayload } from './discord.ts'
import { recapMessage, recapWindow, type RecapWindow } from './recap_messages.ts'

/** Null when nothing was settled last week. */
export async function loadRecap(
  db: SupabaseClient,
  season: { id: string; name: string },
  window: RecapWindow,
  siteUrl: string,
): Promise<MessagePayload | null> {
  const [divisions, teams, results, matches, players] = await Promise.all([
    db.from('divisions').select('id, name').eq('season_id', season.id).order('tier').order('name'),
    db.from('teams').select('id, name, division_id, status, banned_at').eq('season_id', season.id),
    db
      .from('match_results_v')
      .select('team_id, opponent_id, scheduled_at, won, maps_won, maps_lost, deciding_diff')
      .eq('season_id', season.id)
      .eq('stage', 'regular'),
    db
      .from('matches')
      .select('id, week, status, scheduled_at, time_tbd, counted, home_team_id, away_team_id, home_series, away_series, winner_team_id, double_forfeit')
      .eq('season_id', season.id)
      .eq('stage', 'regular')
      .gte('scheduled_at', window.from)
      .lt('scheduled_at', window.next),
    db.rpc('week_top_players', { p_from: window.from, p_to: window.to, p_limit: 3 }),
  ])
  for (const r of [divisions, teams, results, matches, players]) if (r.error) throw r.error
  const teamRows = teams.data ?? []
  return recapMessage(
    {
      seasonName: season.name,
      window,
      divisions: divisions.data ?? [],
      // Only approved teams are in the standings.
      teams: teamRows.filter((t) => t.status === 'approved').map((t) => ({ id: t.id, name: t.name, divisionId: t.division_id, banned: Boolean(t.banned_at) })),
      otherTeams: teamRows.filter((t) => t.status !== 'approved').map((t) => ({ id: t.id, name: t.name })),
      results: (results.data ?? []).map((r) => ({
        teamId: r.team_id,
        opponentId: r.opponent_id,
        scheduledAt: r.scheduled_at,
        won: Boolean(r.won),
        mapsWon: Number(r.maps_won),
        mapsLost: Number(r.maps_lost),
        decidingDiff: Number(r.deciding_diff),
      })),
      matches: (matches.data ?? []).map((m) => ({
        id: m.id,
        week: m.week,
        status: m.status,
        scheduledAt: m.scheduled_at,
        timeTbd: Boolean(m.time_tbd),
        counted: m.counted,
        homeId: m.home_team_id,
        awayId: m.away_team_id,
        homeSeries: m.home_series,
        awaySeries: m.away_series,
        winnerId: m.winner_team_id,
        doubleForfeit: Boolean(m.double_forfeit),
      })),
      // deno-lint-ignore no-explicit-any
      players: ((players.data ?? []) as any[]).map((p) => ({
        name: p.name,
        teamTag: p.team_tag ?? null,
        maps: p.maps,
        kills: p.kills,
        deaths: p.deaths,
        kd: Number(p.kd),
      })),
    },
    siteUrl,
  )
}

export async function runRecapPost(db: SupabaseClient, channelId: string | null, siteUrl: string, now = new Date()): Promise<number> {
  const window = recapWindow(now)
  if (!channelId || !window) return 0
  // Playoffs too: the last regular week's recap goes out once the season has moved on.
  const { data: season, error } = await db.from('seasons').select('id, name').in('status', ['regular', 'playoffs']).limit(1).maybeSingle()
  if (error) throw error
  if (!season) return 0

  const posts = () => db.from('announcement_posts')
  const post = { season_id: season.id, key: 'recap', occurrence: `week:${window.monday}` }
  const { data: done, error: doneError } = await posts().select('id').match(post).maybeSingle()
  if (doneError) throw doneError
  if (done) return 0
  // Nothing settled yet: a later pass today looks again.
  const payload = await loadRecap(db, season, window, siteUrl)
  if (!payload) return 0

  const { data: claim, error: claimError } = await posts().insert({ ...post, discord_channel_id: channelId }).select('id').single()
  if (claimError?.code === '23505') return 0
  if (claimError) throw claimError
  let messageId: string
  try {
    messageId = (await sendMessage(channelId, payload)).id
  } catch (err) {
    await posts().delete().eq('id', claim!.id)
    throw err
  }
  await posts().update({ discord_message_id: messageId }).eq('id', claim!.id)
  return 1
}
