/**
 * Posts season award news (award_messages.ts) in #announcements: voting open, the last day, the winners.
 * Each post is claimed in announcement_posts (key 'awards'), so it goes out once.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { awardMessage, awardPost, type AwardWinnerLine } from './award_messages.ts'
import { sendMessage } from './discord.ts'

interface AwardsPage {
  season_name: string
  closes_at: string | null
  ballots: number
  nominees: { result: string | null }[]
}

export async function runAwardPosts(db: SupabaseClient, channelId: string | null, siteUrl: string, now = new Date()): Promise<number> {
  if (!channelId) return 0
  const { data: seasons, error } = await db.rpc('award_seasons')
  if (error) throw error
  // Newest first; only the newest vote can still have something to say.
  const latest = ((seasons ?? []) as { season_id: string; status: string }[]).find((s) => s.status !== 'draft')
  if (!latest) return 0
  const { data, error: pageError } = await db.rpc('season_awards_page', { p_season_id: latest.season_id })
  if (pageError) throw pageError
  const page = data as AwardsPage | null
  if (!page?.closes_at) return 0
  const kind = awardPost(page.closes_at, page.nominees.some((n) => n.result === 'tied'), now)
  if (!kind) return 0

  const posts = () => db.from('announcement_posts')
  const { data: claim, error: claimError } = await posts()
    .insert({ season_id: latest.season_id, key: 'awards', occurrence: kind, discord_channel_id: channelId })
    .select('id')
    .single()
  if (claimError?.code === '23505') return 0
  if (claimError) throw claimError
  try {
    let winners: AwardWinnerLine[] = []
    if (kind === 'winners') {
      const { data: rows, error: winnersError } = await db.rpc('award_winners', { p_season_id: latest.season_id })
      if (winnersError) throw winnersError
      winners = (rows ?? []) as AwardWinnerLine[]
    }
    const payload = awardMessage(
      kind,
      { season: page.season_name, seasonId: latest.season_id, closesAt: page.closes_at, ballots: page.ballots, winners, siteUrl },
      now,
    )
    if (!payload) return 0
    const msg = await sendMessage(channelId, payload)
    await posts().update({ discord_message_id: msg.id }).eq('id', claim!.id)
    return 1
  } catch (err) {
    await posts().delete().eq('id', claim!.id)
    throw err
  }
}
