/**
 * Caster claims I/O (builders in caster_messages.ts):
 *  - #caster-claims: a private channel the bot makes in #admin-only's category once the HSL Caster
 *    role exists, with one post per upcoming match (live boards `claims:<matchId>`). The scheduler
 *    adds and removes posts; a claim or drop, here or on the site, redraws its post at once
 *    (discord-sync caster_changed). That redraw never makes a post, so two runs can't both post one.
 *  - The match channel: one post per caster and match time (bot_events `caster:<caster>:<time>`),
 *    pinging both teams. It's edited when the match moves and replaced when the caster changes. A
 *    channel that opens after the claim gets it on the next scheduler pass.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { boardHash } from './boards.ts'
import { reconcile, type Desired } from './board_sync.ts'
import { createChannel, deleteMessage, discordErrorCode, discordRequest, editMessage, sendMessage, UNKNOWN_CHANNEL } from './discord.ts'
import { loadRosterDiscordIds, type ChannelSettings } from './match_data.ts'
import { withMentions } from './match_messages.ts'
import { postClaimed } from './matchup_flow.ts'
import { isGone, sharedChannel } from './veto_flow.ts'
import {
  casterDropped,
  casterKind,
  casterNotice,
  casterOfKind,
  claimPost,
  claimsChannelOverwrites,
  claimsIntro,
  isListed,
  LIST_AFTER,
  LIST_AHEAD,
  shouldTellTeams,
  type CastMatch,
} from './caster_messages.ts'

const COLS =
  'id, season_id, division_id, week, stage, status, bracket_slot, playoff_round, best_of, scheduled_at, time_tbd, broadcast_live, ' +
  'caster:profiles!matches_broadcast_by_fkey(id, discord_id, activision_id, discord_username, stream_url), ' +
  'home:teams!matches_home_team_id_fkey(id, name, tag), away:teams!matches_away_team_id_fkey(id, name, tag)'

/** Unplayed matches with an agreed time, soonest first; or just the one, whatever its state. */
async function loadCastMatches(db: SupabaseClient, now: number, matchId?: string): Promise<CastMatch[]> {
  const q = db.from('matches').select(COLS)
  const { data, error } = await (matchId
    ? q.eq('id', matchId)
    : q
      .in('status', ['scheduled', 'checkin_open'])
      .eq('time_tbd', false)
      .gte('scheduled_at', new Date(now - LIST_AFTER).toISOString())
      .lt('scheduled_at', new Date(now + LIST_AHEAD).toISOString())
      .order('scheduled_at')
      .order('id'))
  if (error) throw error
  // deno-lint-ignore no-explicit-any
  const rows = (data ?? []) as any[]
  if (!rows.length) return []
  const { data: divisions, error: e2 } = await db.from('divisions').select('id, name, season_id').in('season_id', [...new Set(rows.map((r) => r.season_id))])
  if (e2) throw e2
  return rows.map((r) => {
    const own = (divisions ?? []).filter((d) => d.season_id === r.season_id)
    return {
      id: r.id,
      week: r.week,
      stage: r.stage,
      status: r.status,
      slot: r.bracket_slot,
      round: r.playoff_round,
      bestOf: r.best_of,
      scheduledAt: r.scheduled_at,
      timeTbd: Boolean(r.time_tbd),
      live: Boolean(r.broadcast_live),
      division: own.length > 1 ? (own.find((d) => d.id === r.division_id)?.name ?? null) : null,
      caster: r.caster
        ? {
          id: r.caster.id,
          discordId: r.caster.discord_id ?? null,
          name: r.caster.activision_id?.split('#')[0] || r.caster.discord_username || 'a caster',
          streamUrl: r.caster.stream_url ?? null,
        }
        : null,
      home: r.home,
      away: r.away,
    }
  })
}

// ---- The match channel -------------------------------------------------------------------------

async function tellTeams(db: SupabaseClient, m: CastMatch, siteUrl: string, now: number): Promise<number> {
  if (!shouldTellTeams(m, now)) return 0
  const { data, error } = await db
    .from('bot_events')
    .select('id, kind, discord_channel_id, discord_message_id')
    .eq('match_id', m.id)
    .like('kind', 'caster:%')
  if (error) throw error
  // Rows without a message are being sent by another run.
  const posted = (data ?? []).filter((e) => e.discord_message_id)
  if (!m.caster && !posted.length) return 0
  const channelId = await sharedChannel(db, m.id)
  const kind = m.caster ? casterKind(m.caster.id, m.scheduledAt) : null
  let changed = 0
  let current = (data ?? []).some((e) => e.kind === kind && !e.discord_message_id)
  let dropped = false

  for (const e of posted) {
    // The channel was replaced (a playoff pair changed): the post belongs to the old one.
    const here = !channelId || e.discord_channel_id === channelId
    if (here && m.caster && !current && casterOfKind(e.kind) === m.caster.id) {
      current = true
      if (e.kind === kind) continue
      try {
        await editMessage(e.discord_channel_id, e.discord_message_id, casterNotice(m, m.caster, siteUrl, now))
        await db.from('bot_events').update({ kind }).eq('id', e.id)
        changed++
        continue
      } catch (err) {
        if (!isGone(err)) throw err
        current = false // deleted by hand: post it again below
      }
    }
    // Only the run that removes the row tells the channel about it.
    const { data: removed, error: e3 } = await db.from('bot_events').delete().eq('id', e.id).select('id')
    if (e3) throw e3
    if (!removed?.length) continue
    await deleteMessage(e.discord_channel_id, e.discord_message_id).catch((err) => {
      if (!isGone(err)) throw err
    })
    changed++
    if (here) dropped = true
  }

  if (m.caster && kind && channelId && !current) {
    const rosters = await Promise.all([m.home, m.away].map((t) => loadRosterDiscordIds(db, t.id)))
    const ping = [...rosters.flat(), ...(m.caster.discordId ? [m.caster.discordId] : [])]
    await postClaimed(db, m.id, null, kind, channelId, withMentions(casterNotice(m, m.caster, siteUrl, now), ping))
    changed++
  } else if (!m.caster && dropped && channelId) {
    await sendMessage(channelId, casterDropped(m, siteUrl))
  }
  return changed
}

/** A match was claimed or dropped (discord-sync): redraw its claim post and tell both teams. */
export async function syncCaster(db: SupabaseClient, matchId: string, siteUrl: string, now = Date.now()): Promise<void> {
  const [m] = await loadCastMatches(db, now, matchId)
  if (!m) return
  const key = `claims:${m.id}`
  const { data: row, error } = await db.from('discord_boards').select('channel_id, message_id, content_hash').eq('key', key).maybeSingle()
  if (error) throw error
  if (row && isListed(m, now)) {
    const payload = claimPost(m, siteUrl)
    const hash = await boardHash(payload)
    if (hash !== row.content_hash) {
      try {
        await editMessage(row.channel_id, row.message_id, payload)
        await db.from('discord_boards').update({ content_hash: hash, updated_at: new Date().toISOString() }).eq('key', key)
      } catch (err) {
        if (!isGone(err)) throw err // deleted by hand: the scheduler posts it again
      }
    }
  }
  await tellTeams(db, m, siteUrl, now)
}

// ---- #caster-claims ------------------------------------------------------------------------------

async function saveChannel(db: SupabaseClient, id: string | null): Promise<void> {
  const { data, error } = await db.from('app_settings').select('value').eq('key', 'discord_channels').maybeSingle()
  // Never write the settings back without having read them: every other channel would be lost.
  if (error) throw error
  const { error: e2 } = await db.from('app_settings').upsert({ key: 'discord_channels', value: { ...((data?.value ?? {}) as Record<string, unknown>), caster_claims: id } })
  if (e2) throw e2
}

/** The stored channel, else a new private one in #admin-only's category. Null until the HSL Caster role exists. */
async function ensureChannel(db: SupabaseClient, channels: Pick<ChannelSettings, 'caster_claims' | 'admin'>): Promise<string | null> {
  if (channels.caster_claims) return channels.caster_claims
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  const { data, error } = await db.from('app_settings').select('value').eq('key', 'discord').maybeSingle()
  if (error) throw error
  const roles = ((data?.value ?? {}) as { roles?: Record<string, string> }).roles ?? {}
  if (!guildId || !botUserId || !roles.caster) return null
  const parent = channels.admin ? await discordRequest<{ parent_id?: string | null }>('GET', `/channels/${channels.admin}`) : null
  const channel = await createChannel(
    guildId,
    {
      name: 'caster-claims',
      type: 0,
      parent_id: parent?.parent_id ?? undefined,
      topic: 'Upcoming matches to cast. Claim one here or in the caster section on the site.',
      permission_overwrites: claimsChannelOverwrites({ guildId, roleIds: [roles.caster, roles.staff ?? null, roles.admin ?? null], botUserId }),
    },
    'HSL caster claims',
  )
  await saveChannel(db, channel.id)
  return channel.id
}

/** Scheduler: the claim posts, and the match channels that haven't heard about their caster yet. */
export async function runCasterClaims(
  db: SupabaseClient,
  channels: Pick<ChannelSettings, 'caster_claims' | 'admin'>,
  siteUrl: string,
  now: number,
  onError: (matchId: string | null, err: unknown) => Promise<void>,
): Promise<number> {
  const matches = await loadCastMatches(db, now)
  let done = 0
  for (const m of matches) {
    try {
      done += await tellTeams(db, m, siteUrl, now)
    } catch (err) {
      await onError(m.id, err)
    }
  }
  try {
    const channelId = await ensureChannel(db, channels)
    if (channelId) {
      const desired: Desired[] = [
        { key: 'claims:intro', channelId, payload: claimsIntro(siteUrl), keep: true },
        ...matches.map((m) => ({ key: `claims:${m.id}`, channelId, payload: claimPost(m, siteUrl) })),
      ]
      done += await reconcile(db, 'claims', desired)
    }
  } catch (err) {
    // Deleted by hand: the next pass makes a new one.
    if (discordErrorCode(err) === UNKNOWN_CHANNEL && channels.caster_claims) await saveChannel(db, null)
    await onError(null, err)
  }
  return done
}
