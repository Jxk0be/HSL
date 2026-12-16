/**
 * #integrity: Player Integrity flags for the Integrity Director (and Admins), posted by the
 * scheduler. The channel is private (Integrity Director, HSL Admin and the bot) and is created by
 * the bot in the same category as #admin-only the first time the role exists. Rank drops and big
 * rank jumps players make on their profile (rank_change_reviews) are posted here too. Each new flag is one
 * post that pings the Integrity Director role; once reviewed on the site the post is edited to the
 * outcome. The flagged player is never messaged. Pure builders here (tested in
 * integrity_feed_test.ts); I/O in runIntegrityFeed.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  createChannel,
  discordErrorCode,
  discordRequest,
  editMessage,
  perms,
  PERMISSIONS,
  sendMessage,
  UNKNOWN_CHANNEL,
  UNKNOWN_MESSAGE,
  type MessagePayload,
  type PermissionOverwrite,
} from './discord.ts'
import { HAL_LOSS, HAL_WIN, halEmbed } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'

export const INTEGRITY_CHANNEL_NAME = 'integrity'
const REASON = 'HSL Player Integrity'
const FLAG_COLOR = 0x9b7bd4

export interface IntegrityPlayer {
  user_id: string
  discord_username: string | null
  discord_id: string | null
  activision_id: string | null
  platform: string | null
  cod_rank: string | null
  team: { name: string; tag: string; division: string | null; captain: boolean } | null
}

export interface IntegrityFlag {
  id: string
  direction: 'high' | 'low'
  maps: number
  kills: number
  deaths: number
  map_wins: number
  kd_pct: number
  win_pct_pct: number
  score: number
  pool_size: number
  division: string | null
  season: string | null
  player: IntegrityPlayer
}

/** A rank drop or big jump a player made on their profile (integrity_rank_json). */
export interface RankChange {
  id: string
  direction: 'drop' | 'jump'
  steps: number
  from_rank: string
  to_rank: string
  changed_at: string
  other_changes: number
  team_then: { name: string; tag: string } | null
  player: IntegrityPlayer
}

export interface RankChangeOutcome {
  id: string
  status: 'ok' | 'reverted'
  from_rank: string
  to_rank: string
  reviewed_by: string | null
  discord_channel_id: string
  discord_message_id: string
  activision_id: string | null
  discord_username: string | null
}

export interface IntegrityOutcome {
  id: string
  status: 'valid' | 'restricted'
  reviewed_by: string | null
  discord_channel_id: string
  discord_message_id: string
  activision_id: string | null
  discord_username: string | null
}

/** Private channel: hidden from everyone but the Integrity Director role, HSL Admin and the bot. */
export function integrityChannelOverwrites(opts: { guildId: string; integrityRoleId: string; adminRoleId: string | null; botUserId: string }): PermissionOverwrite[] {
  const member = perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.SEND_MESSAGES, PERMISSIONS.READ_MESSAGE_HISTORY, PERMISSIONS.ATTACH_FILES, PERMISSIONS.EMBED_LINKS)
  return [
    { id: opts.guildId, type: 0, deny: perms(PERMISSIONS.VIEW_CHANNEL) },
    { id: opts.integrityRoleId, type: 0, allow: member },
    ...(opts.adminRoleId ? [{ id: opts.adminRoleId, type: 0 as const, allow: member }] : []),
    { id: opts.botUserId, type: 1, allow: member },
  ]
}

const kd = (kills: number, deaths: number) => (deaths === 0 ? kills : kills / deaths).toFixed(2)
const pct = (n: number) => `${Math.round(n)}`
const name = (p: { activision_id: string | null; discord_username: string | null }) =>
  escapeMarkdown(p.activision_id ?? p.discord_username ?? 'A player')

export function directionLabel(direction: 'high' | 'low', division: string | null): string {
  const where = division ? `the ${division} division` : 'their division'
  return direction === 'high' ? `Far above ${where}` : `Far below ${where}`
}

export function flagMessage(f: IntegrityFlag, siteUrl: string, roleId: string | null, now = new Date()): MessagePayload {
  const p = f.player
  const contact = [
    p.discord_id ? `<@${p.discord_id}>${p.discord_username ? ` (${escapeMarkdown(p.discord_username)})` : ''}` : p.discord_username ? escapeMarkdown(p.discord_username) : 'No Discord account linked',
    `Activision ID: ${p.activision_id ? escapeMarkdown(p.activision_id) : 'not set'}`,
    `Platform: ${p.platform ?? 'not set'} · Rank on profile: ${rankText(p.cod_rank)}`,
  ].join('\n')
  const team = p.team ? `${escapeMarkdown(p.team.name)} [${escapeMarkdown(p.team.tag)}]${p.team.captain ? ' · captain' : ''}` : 'Not on a team'
  const stats = [
    `${f.maps} maps · ${f.kills} kills · ${f.deaths} deaths · K/D ${kd(f.kills, f.deaths)}`,
    `Map win ${pct((f.map_wins / Math.max(1, f.maps)) * 100)}%`,
    `Score ${pct(f.score)} / 100 (K/D percentile ${pct(f.kd_pct)}, map win % percentile ${pct(f.win_pct_pct)}, among ${f.pool_size} players)`,
  ].join('\n')
  const embed = halEmbed(
    {
      title: `Integrity flag: ${p.activision_id ?? p.discord_username ?? 'a player'}`.slice(0, 250),
      url: `${siteUrl}/admin/integrity`,
      color: FLAG_COLOR,
      description: `${directionLabel(f.direction, f.division)}${f.season ? ` in ${escapeMarkdown(f.season)}` : ''}. Review it on the site: contact the player, then mark them valid or restrict them. The player hasn't been told.`,
      fields: [
        { name: 'Contact', value: contact.slice(0, 1024) },
        { name: 'Team', value: team.slice(0, 1024), inline: true },
        { name: 'Stats this season', value: stats.slice(0, 1024) },
      ],
    },
    now,
  )
  const payload: MessagePayload = { embeds: [embed], allowed_mentions: { parse: [] } }
  if (!roleId) return payload
  return { ...payload, content: `<@&${roleId}> New player to review`, allowed_mentions: { parse: [], roles: [roleId] } }
}

export function outcomeMessage(o: IntegrityOutcome, siteUrl: string, now = new Date()): MessagePayload {
  const who = o.reviewed_by ? escapeMarkdown(o.reviewed_by) : 'staff'
  const valid = o.status === 'valid'
  return {
    content: '',
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed(
        {
          title: `${valid ? 'Player is valid' : 'Restricted from the season'}: ${o.activision_id ?? o.discord_username ?? 'a player'}`.slice(0, 250),
          url: `${siteUrl}/admin/integrity`,
          color: valid ? HAL_WIN : HAL_LOSS,
          description: valid
            ? `Reviewed by ${who}. No action; ${name(o)} won't be flagged again this season.`
            : `Restricted by ${who}. ${name(o)} was taken off their team and can't join one until an Admin lifts the restriction (Control center → Player Integrity).`,
        },
        now,
      ),
    ],
  }
}

const RANK_COLOR = 0xd5a945

/** "Crimson 3 → Crimson 1 (down 2)". */
export function rankChangeLine(c: { from_rank: string; to_rank: string; steps: number }): string {
  const n = Math.abs(c.steps)
  return `${rankText(c.from_rank)} → ${rankText(c.to_rank)} (${c.steps < 0 ? 'down' : 'up'} ${n} ${n === 1 ? 'step' : 'steps'})`
}

/**
 * A rank change post. Drops ping the Integrity Director role (a lower rank can mean a lower
 * division); big jumps are posted quietly.
 */
export function rankChangeMessage(c: RankChange, siteUrl: string, roleId: string | null, now = new Date()): MessagePayload {
  const p = c.player
  const drop = c.direction === 'drop'
  const contact = [
    p.discord_id ? `<@${p.discord_id}>${p.discord_username ? ` (${escapeMarkdown(p.discord_username)})` : ''}` : p.discord_username ? escapeMarkdown(p.discord_username) : 'No Discord account linked',
    `Activision ID: ${p.activision_id ? escapeMarkdown(p.activision_id) : 'not set'}`,
    `Platform: ${p.platform ?? 'not set'}`,
  ].join('\n')
  const team = p.team ? `${escapeMarkdown(p.team.name)} [${escapeMarkdown(p.team.tag)}]${p.team.captain ? ' · captain' : ''}${p.team.division ? ` · ${escapeMarkdown(p.team.division)}` : ''}` : 'Not on a team'
  const fields = [
    { name: 'Rank', value: rankChangeLine(c) },
    { name: 'Contact', value: contact.slice(0, 1024) },
    { name: 'Team', value: team.slice(0, 1024), inline: true },
  ]
  if (c.other_changes > 0) fields.push({ name: 'Earlier rank changes', value: `${c.other_changes} flagged before this one`, inline: true })
  const embed = halEmbed(
    {
      title: `${drop ? 'Rank drop' : 'Big rank jump'}: ${p.activision_id ?? p.discord_username ?? 'a player'}`.slice(0, 250),
      url: `${siteUrl}/admin/integrity#rank-changes`,
      color: RANK_COLOR,
      description: drop
        ? 'They lowered the rank on their profile. Check it on a screen share (previous CoD rank, other accounts), then mark it checked or put the old rank back on the site. The player hasn\'t been told.'
        : 'They raised the rank on their profile by more than one step. Worth a quick look; mark it checked or put the old rank back on the site. The player hasn\'t been told.',
      fields,
    },
    now,
  )
  const payload: MessagePayload = { embeds: [embed], allowed_mentions: { parse: [] } }
  if (!roleId || !drop) return payload
  return { ...payload, content: `<@&${roleId}> Rank drop to check`, allowed_mentions: { parse: [], roles: [roleId] } }
}

export function rankOutcomeMessage(o: RankChangeOutcome, siteUrl: string, now = new Date()): MessagePayload {
  const who = o.reviewed_by ? escapeMarkdown(o.reviewed_by) : 'staff'
  const ok = o.status === 'ok'
  return {
    content: '',
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed(
        {
          title: `${ok ? 'Rank checks out' : 'Old rank put back'}: ${o.activision_id ?? o.discord_username ?? 'a player'}`.slice(0, 250),
          url: `${siteUrl}/admin/integrity#rank-changes`,
          color: ok ? HAL_WIN : HAL_LOSS,
          description: ok
            ? `${rankText(o.from_rank)} → ${rankText(o.to_rank)}. Checked by ${who}; no action.`
            : `${name(o)} changed their rank from ${rankText(o.from_rank)} to ${rankText(o.to_rank)}. ${who} put ${rankText(o.from_rank)} back.`,
        },
        now,
      ),
    ],
  }
}

async function loadRoles(db: SupabaseClient): Promise<{ integrity: string | null; admin: string | null }> {
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord').maybeSingle()
  const roles = ((data?.value ?? {}) as { roles?: Record<string, string> }).roles ?? {}
  return { integrity: roles.integrity ?? null, admin: roles.admin ?? null }
}

/**
 * The #integrity channel id: the stored one, else a new private channel in #admin-only's category
 * (or no category). Null until the Integrity Director role exists (any role sync creates it).
 */
async function ensureIntegrityChannel(db: SupabaseClient, stored: string | null, adminChannel: string | null, roles: { integrity: string | null; admin: string | null }): Promise<string | null> {
  if (stored) return stored
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  if (!guildId || !botUserId || !roles.integrity) return null
  let parentId: string | undefined
  if (adminChannel) {
    const admin = await discordRequest<{ parent_id?: string | null }>('GET', `/channels/${adminChannel}`)
    parentId = admin.parent_id ?? undefined
  }
  const channel = await createChannel(
    guildId,
    {
      name: INTEGRITY_CHANNEL_NAME,
      type: 0,
      parent_id: parentId,
      topic: 'Player Integrity flags. Review them on the site (Control center → Player Integrity). Players are never told.',
      permission_overwrites: integrityChannelOverwrites({ guildId, integrityRoleId: roles.integrity, adminRoleId: roles.admin, botUserId }),
    },
    REASON,
  )
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord_channels').maybeSingle()
  const value = { ...((data?.value ?? {}) as Record<string, unknown>), integrity: channel.id }
  const { error } = await db.from('app_settings').upsert({ key: 'discord_channels', value })
  if (error) throw error
  return channel.id
}

/** The channel was deleted by hand: forget it so the next pass makes a new one. */
async function forgetChannel(db: SupabaseClient): Promise<void> {
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord_channels').maybeSingle()
  const value = { ...((data?.value ?? {}) as Record<string, unknown>), integrity: null }
  await db.from('app_settings').upsert({ key: 'discord_channels', value })
}

/**
 * One pass: refresh the flags (when `refresh`), make sure #integrity exists, post new flags and
 * edit reviewed ones. Returns how many messages were posted or edited.
 */
export async function runIntegrityFeed(
  db: SupabaseClient,
  channels: { integrity: string | null; admin: string | null },
  siteUrl: string,
  opts: { refresh: boolean; now?: Date },
): Promise<number> {
  if (opts.refresh) {
    const { error } = await db.rpc('integrity_refresh')
    if (error) throw error
  }
  const roles = await loadRoles(db)
  const channelId = await ensureIntegrityChannel(db, channels.integrity, channels.admin, roles)
  if (!channelId) return 0
  let done = 0

  const { data: flags, error } = await db.rpc('integrity_feed_claim', { p_limit: 10 })
  if (error) throw error
  for (const f of (flags ?? []) as IntegrityFlag[]) {
    try {
      const msg = await sendMessage(channelId, flagMessage(f, siteUrl, roles.integrity, opts.now))
      await db.from('integrity_reviews').update({ discord_channel_id: channelId, discord_message_id: msg.id }).eq('id', f.id)
      done++
    } catch (err) {
      // Let the next pass retry this one.
      await db.from('integrity_reviews').update({ discord_claimed_at: null }).eq('id', f.id)
      if (discordErrorCode(err) === UNKNOWN_CHANNEL) await forgetChannel(db)
      throw err
    }
  }

  const { data: outcomes, error: oErr } = await db.rpc('integrity_feed_outcomes', { p_limit: 10 })
  if (oErr) throw oErr
  for (const o of (outcomes ?? []) as IntegrityOutcome[]) {
    try {
      await editMessage(o.discord_channel_id, o.discord_message_id, outcomeMessage(o, siteUrl, opts.now))
      done++
    } catch (err) {
      const code = discordErrorCode(err)
      if (code !== UNKNOWN_MESSAGE && code !== UNKNOWN_CHANNEL) throw err
    }
    await db.from('integrity_reviews').update({ discord_outcome_at: new Date().toISOString() }).eq('id', o.id)
  }

  // Rank changes (every season and between seasons; not tied to seasons.integrity_enabled).
  const { data: changes, error: cErr } = await db.rpc('integrity_rank_feed_claim', { p_limit: 10 })
  if (cErr) throw cErr
  for (const c of (changes ?? []) as unknown as RankChange[]) {
    try {
      const msg = await sendMessage(channelId, rankChangeMessage(c, siteUrl, roles.integrity, opts.now))
      await db.from('rank_change_reviews').update({ discord_channel_id: channelId, discord_message_id: msg.id }).eq('id', c.id)
      done++
    } catch (err) {
      await db.from('rank_change_reviews').update({ discord_claimed_at: null }).eq('id', c.id)
      if (discordErrorCode(err) === UNKNOWN_CHANNEL) await forgetChannel(db)
      throw err
    }
  }
  const { data: rOutcomes, error: roErr } = await db.rpc('integrity_rank_feed_outcomes', { p_limit: 10 })
  if (roErr) throw roErr
  for (const o of (rOutcomes ?? []) as RankChangeOutcome[]) {
    try {
      await editMessage(o.discord_channel_id, o.discord_message_id, rankOutcomeMessage(o, siteUrl, opts.now))
      done++
    } catch (err) {
      const code = discordErrorCode(err)
      if (code !== UNKNOWN_MESSAGE && code !== UNKNOWN_CHANNEL) throw err
    }
    await db.from('rank_change_reviews').update({ discord_outcome_at: new Date().toISOString() }).eq('id', o.id)
  }
  return done
}

/** "crimson_2" → "Crimson 2", "top250" → "Top 250" (mirrors RANK_LABELS on the site). */
export function rankText(rank: string | null): string {
  if (!rank) return 'not set'
  if (rank === 'top250') return 'Top 250'
  return rank.replace(/_(\d)$/, ' $1').replace(/^\w/, (c) => c.toUpperCase())
}
