/**
 * Posts pick'em news (pickem_messages.ts) in #pickem, or #announcements when no #pickem channel is
 * set. Each post is claimed in announcement_posts (key 'pickem'), so it goes out once.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage, type MessagePayload } from './discord.ts'
import { playoffMessage, playoffPost, roundOneStart, weekMessage, weekToPost, type PickemLine, type PickemMatch } from './pickem_messages.ts'
import { LEAGUE_TZ } from './time.ts'

/** A season ended right after its final still gets the winner post. */
const ENDED_GRACE_MS = 24 * 3600_000

export async function runPickemPosts(db: SupabaseClient, channelId: string | null, siteUrl: string, now = new Date()): Promise<number> {
  if (!channelId) return 0
  const { data: season, error } = await db
    .from('seasons')
    .select('id, name, timezone')
    .or(`status.in.(regular,playoffs),and(status.eq.complete,ended_at.gte.${new Date(now.getTime() - ENDED_GRACE_MS).toISOString()})`)
    .order('starts_on', { ascending: false })
    .limit(1)
    .maybeSingle()
  if (error) throw error
  if (!season) return 0
  const [matchRows, bracketRows, divisionRows] = await Promise.all([
    db.from('matches').select('stage, week, status, scheduled_at, division_id, bracket_slot, winner_team_id, counted').eq('season_id', season.id).in('stage', ['regular', 'playoff']),
    db.from('playoff_brackets').select('division_id, seeds, created_at, deadlines').eq('season_id', season.id),
    db.from('divisions').select('id, name').eq('season_id', season.id).order('tier'),
  ])
  if (matchRows.error) throw matchRows.error
  if (bracketRows.error) throw bracketRows.error
  if (divisionRows.error) throw divisionRows.error
  const matches: (PickemMatch & { divisionId: string | null })[] = (matchRows.data ?? []).map((m) => ({
    divisionId: m.division_id,
    stage: m.stage,
    week: m.week,
    status: m.status,
    scheduledAt: m.scheduled_at,
    slot: m.bracket_slot,
    winnerTeamId: m.winner_team_id,
    counted: m.counted,
  }))

  const board = async (stage: 'playoff' | 'regular', week: number | null = null, divisionId: string | null = null): Promise<PickemLine[]> => {
    const { data, error: e } = await db.rpc('pickem_leaderboard', { p_season_id: season.id, p_stage: stage, p_week: week, ...(divisionId ? { p_division_id: divisionId } : {}) })
    if (e) throw e
    return (data ?? []) as PickemLine[]
  }
  async function once(occurrence: string, build: () => Promise<MessagePayload | null>): Promise<number> {
    const posts = () => db.from('announcement_posts')
    const { data: claim, error: e } = await posts()
      .insert({ season_id: season!.id, key: 'pickem', occurrence, discord_channel_id: channelId })
      .select('id')
      .single()
    if (e?.code === '23505') return 0
    if (e) throw e
    try {
      const payload = await build()
      if (!payload) return 0
      const msg = await sendMessage(channelId!, payload)
      await posts().update({ discord_message_id: msg.id }).eq('id', claim!.id)
      return 1
    } catch (err) {
      await posts().delete().eq('id', claim!.id)
      throw err
    }
  }

  let posted = 0
  const divisions = divisionRows.data ?? []
  for (const b of bracketRows.data ?? []) {
    // With 2+ divisions each has its own bracket, board and posts.
    const division = divisions.length > 1 ? (divisions.find((d) => d.id === b.division_id) ?? null) : null
    const own = matches.filter((m) => m.slot && (!division || m.divisionId === division.id))
    const night = (b.deadlines as { start?: string } | null)?.start
    const startAt = night && roundOneStart(own, night)
    const kind = startAt ? playoffPost(startAt, own, now, (b.seeds as string[]).length) : null
    if (!kind || !startAt) continue
    // created_at: changed seeds make a new bracket, and everyone has to pick again.
    posted += await once([kind, b.created_at, division?.id].filter(Boolean).join(':'), async () =>
      playoffMessage(kind, { season: season.name, division: division?.name, startAt, lines: await board('playoff', null, division?.id), siteUrl }, now))
  }
  const week = weekToPost(matches, now, season.timezone ?? LEAGUE_TZ)
  if (week !== null) {
    posted += await once(`week:${week}`, async () => weekMessage(week, { lastWeek: week > 1 ? await board('regular', week - 1) : [], siteUrl }, now))
  }
  return posted
}
