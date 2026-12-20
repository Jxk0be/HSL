/**
 * Season 1 account claims: Discord I/O for the outbox events imported_claim_opened and
 * imported_claim_reviewed (builders in claim_messages.ts). Each post is claimed once in bot_events
 * with no match (unique index bot_events_imported_claim_once_idx):
 *   iclaim_admin:<claim>  the #admin-only alert (its message id is kept so the outcome can edit it)
 *   iclaim_dm:<claim>     the decision DM to the player
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { cannotDm, createDmChannel, editMessage, sendMessage, type MessagePayload } from './discord.ts'
import { claimAdminAlert, claimAdminClosed, claimDecisionDm, type ClaimInfo, type ClaimStatus } from './claim_messages.ts'
import { withAdminPing } from './admin_alerts.ts'

const nameOf = (p: { activision_id?: string | null; discord_username?: string | null } | null) =>
  p?.discord_username ?? p?.activision_id ?? 'A player'

export async function loadClaim(db: SupabaseClient, claimId: string): Promise<ClaimInfo | null> {
  const { data } = await db
    .from('imported_player_claims')
    .select(
      'id, status, note, review_note, ' +
        'player:profiles!imported_player_claims_user_id_fkey(discord_id, discord_username, activision_id), ' +
        'reviewer:profiles!imported_player_claims_reviewed_by_fkey(discord_username, activision_id), ' +
        'imported:imported_players(name, activision_id, discord_id, team:teams(name, tag, season:seasons(status)))',
    )
    .eq('id', claimId)
    .maybeSingle()
  // deno-lint-ignore no-explicit-any
  const c = data as any
  if (!c?.imported || !c.player) return null
  const oldDiscord: string | null = c.imported.discord_id ?? null
  return {
    id: c.id,
    status: c.status as ClaimStatus,
    note: c.note,
    reviewNote: c.review_note,
    reviewer: c.reviewer ? nameOf(c.reviewer) : null,
    player: { name: nameOf(c.player), activisionId: c.player.activision_id ?? null, discordId: c.player.discord_id ?? null },
    imported: {
      name: c.imported.name,
      activisionId: c.imported.activision_id ?? null,
      team: c.imported.team ? `${c.imported.team.name} [${c.imported.team.tag}]` : null,
    },
    seasonOver: c.imported.team?.season?.status === 'complete',
    discordCheck: !oldDiscord ? 'none' : oldDiscord === c.player.discord_id ? 'match' : 'mismatch',
  }
}

/** Claims a bot_events row (no match). Null if it was already done. */
async function claimOnce(db: SupabaseClient, kind: string): Promise<number | null> {
  const { data, error } = await db.from('bot_events').insert({ kind }).select('id').single()
  if (error) {
    if (error.code === '23505') return null
    throw error
  }
  return data.id as number
}

async function findOnce(db: SupabaseClient, kind: string) {
  const { data } = await db
    .from('bot_events')
    .select('id, discord_channel_id, discord_message_id')
    .is('match_id', null)
    .eq('kind', kind)
    .maybeSingle()
  return data as { id: number; discord_channel_id: string | null; discord_message_id: string | null } | null
}

async function postOnce(db: SupabaseClient, kind: string, send: () => Promise<{ channelId: string; messageId: string } | null>) {
  const id = await claimOnce(db, kind)
  if (id === null) return
  try {
    const where = await send()
    if (where) await db.from('bot_events').update({ discord_channel_id: where.channelId, discord_message_id: where.messageId }).eq('id', id)
  } catch (err) {
    await db.from('bot_events').delete().eq('id', id)
    throw err
  }
}

async function dm(discordId: string, payload: MessagePayload) {
  try {
    const channel = await createDmChannel(discordId)
    const msg = await sendMessage(channel.id, payload)
    return { channelId: channel.id, messageId: msg.id }
  } catch (err) {
    if (cannotDm(err)) return null // DMs closed: the site shows the status
    throw err
  }
}

export async function handleClaimEvent(
  db: SupabaseClient,
  type: 'imported_claim_opened' | 'imported_claim_reviewed',
  claimId: string,
  ctx: { siteUrl: string; adminChannel: string | null; staffRole: string | null },
) {
  const c = await loadClaim(db, claimId)
  if (!c) return

  if (type === 'imported_claim_opened') {
    if (c.status !== 'pending' || !ctx.adminChannel) return // settled before the alert went out
    const channel = ctx.adminChannel
    await postOnce(db, `iclaim_admin:${c.id}`, async () => {
      const msg = await sendMessage(channel, withAdminPing(claimAdminAlert(c, ctx.siteUrl), ctx.staffRole))
      return { channelId: channel, messageId: msg.id }
    })
    return
  }

  if (c.status === 'pending') return
  const alert = await findOnce(db, `iclaim_admin:${c.id}`)
  if (alert?.discord_channel_id && alert.discord_message_id) {
    await editMessage(alert.discord_channel_id, alert.discord_message_id, claimAdminClosed(c, ctx.siteUrl)).catch((err) =>
      console.error('claim alert edit failed', err),
    )
  }
  const payload = claimDecisionDm(c, ctx.siteUrl)
  const discordId = c.player.discordId
  if (payload && discordId) await postOnce(db, `iclaim_dm:${c.id}`, () => dm(discordId, payload))
}
