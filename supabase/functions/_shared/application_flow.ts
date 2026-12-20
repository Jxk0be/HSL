/** Team applications in Discord: the Staff post, its outcome and the 24h/48h reminders. Text in application_messages.ts. */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { discordErrorCode, editMessage, sendMessage, UNKNOWN_CHANNEL, UNKNOWN_MESSAGE } from './discord.ts'
import { withAdminPing } from './admin_alerts.ts'
import type { ChannelSettings } from './match_data.ts'
import { applicationAnswers, applicationNudge, applicationOutcome, applicationOverview, type ApplicationPost } from './application_messages.ts'

/** #team-applications, else #admin-only (both private to Staff). */
const channelFor = (channels: ChannelSettings) => channels.applications ?? channels.admin

async function load(db: SupabaseClient, teamId: string): Promise<ApplicationPost | null> {
  const { data, error } = await db.rpc('team_application_post', { p_team_id: teamId })
  if (error) throw error
  return data as ApplicationPost | null
}

async function remember(db: SupabaseClient, teamId: string, patch: Record<string, string>) {
  const { error } = await db.from('team_applications').update(patch).eq('team_id', teamId)
  if (error) throw error
}

/** A submitted application: the overview with a Staff ping, then the answers. A retry picks up where it stopped. */
export async function postApplication(db: SupabaseClient, teamId: string, channels: ChannelSettings, staffRole: string | null, siteUrl: string): Promise<boolean> {
  const p = await load(db, teamId)
  // Reviewed or sent back before this pass: nothing is waiting any more.
  if (!p || p.status !== 'submitted' || p.team_status !== 'pending') return false
  const channel = p.discord_channel_id ?? channelFor(channels)
  if (!channel) return false
  if (!p.discord_message_id) {
    const msg = await sendMessage(channel, withAdminPing(applicationOverview(p, siteUrl), staffRole))
    await remember(db, teamId, { discord_channel_id: channel, discord_message_id: msg.id })
  }
  if (!p.discord_answers_message_id) {
    let last = ''
    for (const payload of applicationAnswers(p)) last = (await sendMessage(channel, payload)).id
    if (last) await remember(db, teamId, { discord_answers_message_id: last })
  }
  return true
}

/** Approved, denied or sent back: the overview says so. */
export async function finishApplication(db: SupabaseClient, teamId: string, siteUrl: string): Promise<boolean> {
  const p = await load(db, teamId)
  if (!p?.discord_channel_id || !p.discord_message_id || !applicationOutcome(p)) return false
  try {
    await editMessage(p.discord_channel_id, p.discord_message_id, applicationOverview(p, siteUrl))
    return true
  } catch (err) {
    const code = discordErrorCode(err)
    if (code === UNKNOWN_MESSAGE || code === UNKNOWN_CHANNEL) return false // deleted by hand
    throw err
  }
}

/** Applications waiting 24 and 48 hours, one ping each. */
export async function runApplicationNudges(db: SupabaseClient, channels: ChannelSettings, staffRole: string | null, siteUrl: string): Promise<number> {
  const channel = channelFor(channels)
  if (!channel) return 0
  const { data, error } = await db.rpc('team_application_nudges')
  if (error) throw error
  const rows = (data ?? []) as { name: string; tag: string; hours: number }[]
  for (const t of rows) await sendMessage(channel, withAdminPing(applicationNudge(t, siteUrl), staffRole))
  return rows.length
}
