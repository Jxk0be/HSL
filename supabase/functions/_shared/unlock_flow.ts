/**
 * Posts queued player_unlocks (progress_refresh in the database queues them, at most once per unlock)
 * in the optional #achievements channel: one post per player per scheduler pass, no pings.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage } from './discord.ts'
import { groupUnlocks, unlockMessage, type UnlockRow } from './unlock_messages.ts'

const MAX_ATTEMPTS = 5
/** Keeps one pass short; the rest go out 5 minutes later. */
const MAX_PLAYERS = 15

export async function runUnlockPosts(
  db: SupabaseClient,
  channelId: string | null,
  siteUrl: string,
  onError: (userId: string, err: unknown) => Promise<void>,
): Promise<number> {
  const outbox = () => db.from('notifications_outbox')
  if (!channelId) {
    // Dropped, not kept: setting the channel later shouldn't post weeks of old unlocks.
    const { error } = await outbox().update({ sent_at: new Date().toISOString() }).eq('type', 'player_unlocks').is('sent_at', null)
    if (error) throw error
    return 0
  }
  const { data, error } = await outbox()
    .select('id, attempts, payload').eq('type', 'player_unlocks').is('sent_at', null).order('id').limit(500)
  if (error) throw error
  const rows = (data ?? []) as UnlockRow[]
  let posted = 0
  for (const group of groupUnlocks(rows).slice(0, MAX_PLAYERS)) {
    // Claimed before posting, so overlapping passes never post twice.
    const { data: claimed, error: claimErr } = await outbox()
      .update({ sent_at: new Date().toISOString() }).in('id', group.rowIds).is('sent_at', null).select('id')
    if (claimErr) throw claimErr
    const mine = rows.filter((r) => claimed!.some((c) => c.id === r.id))
    const [g] = groupUnlocks(mine)
    if (!g) continue
    try {
      const [player, held, progress] = await Promise.all([
        db.from('profiles').select('id, activision_id, discord_username').eq('id', g.userId).maybeSingle(),
        // Only what they still have: a corrected result can take one back before this runs.
        db.from('player_achievements').select('achievement:achievements(name, description, rarity, image_url)')
          .eq('user_id', g.userId).in('achievement_id', g.achievementIds).not('unlocked_at', 'is', null),
        db.from('player_progress').select('level').eq('user_id', g.userId).maybeSingle(),
      ])
      const failed = player.error ?? held.error ?? progress.error
      if (failed) throw failed
      if (!player.data) continue
      const message = unlockMessage(
        { id: player.data.id, name: player.data.activision_id ?? player.data.discord_username ?? 'A player' },
        // deno-lint-ignore no-explicit-any
        (held.data ?? []).map((h: any) => ({ ...h.achievement, imageUrl: h.achievement.image_url })),
        g.level && (progress.data?.level ?? 1) >= g.level ? g.level : null,
        siteUrl,
      )
      if (!message) continue
      await sendMessage(channelId, message)
      posted++
    } catch (err) {
      for (const r of mine) {
        const attempts = r.attempts + 1
        await outbox()
          .update({ attempts, last_error: String(err instanceof Error ? err.message : err).slice(0, 500), ...(attempts < MAX_ATTEMPTS ? { sent_at: null } : {}) })
          .eq('id', r.id)
      }
      await onError(g.userId, err)
    }
  }
  return posted
}
