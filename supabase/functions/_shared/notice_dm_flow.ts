/**
 * DMs for site notifications (notice_dm_messages.ts builds them). Each scheduler pass claims a batch
 * (notice_dm_claim: replies, your own mentions, playoff news; unread, at least 2 minutes old, DMs
 * on) and sends one DM per person. Closed DMs are skipped for good; other failures are put back
 * for the next pass.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { CANNOT_DM, createDmChannel, discordErrorCode, sendMessage } from './discord.ts'
import { noticeDm, type DmNotice } from './notice_dm_messages.ts'

/** People per pass; the rest go 5 minutes later. */
const MAX_PEOPLE = 25

interface Claimed {
  user_id: string
  discord_id: string
  notices: DmNotice[]
}

export async function runNoticeDms(
  db: SupabaseClient,
  siteUrl: string,
  onError: (userId: string, err: unknown) => Promise<void>,
): Promise<number> {
  const { data, error } = await db.rpc('notice_dm_claim', { p_people: MAX_PEOPLE })
  if (error) throw error
  let sent = 0
  for (const row of (data ?? []) as Claimed[]) {
    const payload = noticeDm(row.notices, siteUrl)
    if (!payload) continue
    try {
      const channel = await createDmChannel(row.discord_id)
      await sendMessage(channel.id, payload)
      sent++
    } catch (err) {
      if (discordErrorCode(err) === CANNOT_DM) continue
      await db.rpc('notice_dm_release', { p_ids: row.notices.map((n) => n.id) })
      await onError(row.user_id, err)
    }
  }
  return sent
}
