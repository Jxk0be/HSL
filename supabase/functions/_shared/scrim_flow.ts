/**
 * Scrims I/O (builders and timing in scrim_messages.ts).
 *  - #scrims: made by the bot in #teams-recruiting's category when no channel is set, with an intro
 *    and one post per upcoming scrim, deleted once it starts or is called off.
 *  - A private channel in a "Scrims" category for the two teams and HSL Staff once a scrim is set.
 * discord-sync runs syncScrim right after every change (scrim_changed); the scheduler runs it for
 * every scrim that isn't finished, so anything that failed or has come due happens within 5 minutes.
 * Both can run at once, so each post and channel is claimed on the scrims row before it's made.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { reconcile } from './board_sync.ts'
import { boardHash } from './boards.ts'
import {
  createChannel,
  deleteChannel,
  deleteMessage,
  discordErrorCode,
  discordRequest,
  editMessage,
  getGuildChannels,
  sendMessage,
  UNKNOWN_CHANNEL,
  type MessagePayload,
} from './discord.ts'
import { loadRosterDiscordIds, loadStaffRoleId, type ChannelSettings } from './match_data.ts'
import { withMentions } from './match_messages.ts'
import { openOverwrites, pickCategory } from './matchday_messages.ts'
import {
  roomCanceled,
  roomIntro,
  roomName,
  roomReminder,
  SCRIM_CATEGORY,
  scrimPlan,
  scrimPost,
  scrimsChannelOverwrites,
  scrimsIntro,
  type BotScrim,
  type ScrimTeam,
} from './scrim_messages.ts'
import { isGone } from './veto_flow.ts'

type Channels = Pick<ChannelSettings, 'scrims' | 'recruiting' | 'lfg'>

/** A claim older than this belongs to a run that died, so another may take it. */
const STALE_CLAIM = 10 * 60_000
const TEAM = 'id, name, tag, season_id, division_id, discord_role_id'
const COLS =
  'id, status, starts_at, best_of, note, accepted_at, canceled_at, canceled_team_id, canceled_reason, post_channel_id, post_message_id, post_hash, ' +
  'room_channel_id, room_told_at, reminded_at, cancel_told_at, ' +
  `team:teams!scrims_team_id_fkey(${TEAM}), opponent:teams!scrims_opponent_team_id_fkey(${TEAM})`

/** One scrim, the open ones, or every scrim Discord isn't finished with. */
export async function loadScrims(db: SupabaseClient, which: { id: string } | 'open' | 'unfinished', now = Date.now()): Promise<BotScrim[]> {
  const q = db.from('scrims').select(COLS)
  const { data, error } = await (which === 'open'
    ? q.eq('status', 'open').gt('starts_at', new Date(now).toISOString()).order('starts_at')
    : which === 'unfinished'
    ? q.is('discord_done_at', null).order('created_at')
    : q.eq('id', which.id))
  if (error) throw error
  // deno-lint-ignore no-explicit-any
  const rows = (data ?? []) as any[]
  const seasons = [...new Set(rows.map((r) => r.team?.season_id).filter(Boolean))]
  const { data: divisions, error: e2 } = seasons.length
    ? await db.from('divisions').select('id, name, season_id').in('season_id', seasons)
    : { data: [], error: null }
  if (e2) throw e2
  // deno-lint-ignore no-explicit-any
  const team = (t: any): ScrimTeam | null => (t ? { id: t.id, name: t.name, tag: t.tag, roleId: t.discord_role_id ?? null } : null)
  return rows.map((r) => {
    const own = (divisions ?? []).filter((d) => d.season_id === r.team?.season_id)
    return {
      id: r.id,
      status: r.status,
      startsAt: r.starts_at,
      bestOf: r.best_of,
      note: r.note,
      acceptedAt: r.accepted_at,
      canceledAt: r.canceled_at,
      canceledTeamId: r.canceled_team_id,
      canceledReason: r.canceled_reason,
      team: team(r.team),
      opponent: team(r.opponent),
      division: own.length > 1 ? (own.find((d) => d.id === r.team.division_id)?.name ?? null) : null,
      postChannelId: r.post_channel_id,
      postMessageId: r.post_message_id,
      postHash: r.post_hash,
      roomChannelId: r.room_channel_id,
      roomToldAt: r.room_told_at,
      remindedAt: r.reminded_at,
      cancelToldAt: r.cancel_told_at,
    }
  })
}

async function save(db: SupabaseClient, id: string, patch: Record<string, unknown>): Promise<void> {
  const { error } = await db.from('scrims').update(patch).eq('id', id)
  if (error) throw error
}

/** True for the one run that gets to make this scrim's post or channel. */
async function claim(db: SupabaseClient, id: string, column: 'post_claimed_at' | 'room_claimed_at', made: 'post_message_id' | 'room_channel_id', now: number): Promise<boolean> {
  const { data, error } = await db
    .from('scrims')
    .update({ [column]: new Date(now).toISOString() })
    .eq('id', id)
    .is(made, null)
    .or(`${column}.is.null,${column}.lt.${new Date(now - STALE_CLAIM).toISOString()}`)
    .select('id')
  if (error) throw error
  return Boolean(data?.length)
}

/** Sends a message once: marks it first, and takes the mark back if sending fails. */
async function tellOnce(db: SupabaseClient, id: string, column: 'room_told_at' | 'reminded_at' | 'cancel_told_at', send: () => Promise<unknown>): Promise<boolean> {
  const { data, error } = await db.from('scrims').update({ [column]: new Date().toISOString() }).eq('id', id).is(column, null).select('id')
  if (error) throw error
  if (!data?.length) return false
  try {
    await send()
    return true
  } catch (err) {
    await save(db, id, { [column]: null })
    throw err
  }
}

async function syncPost(db: SupabaseClient, s: BotScrim, wanted: boolean, channelId: string | null, siteUrl: string, now: number): Promise<number> {
  if (s.postChannelId && s.postMessageId) {
    if (!wanted) {
      await deleteMessage(s.postChannelId, s.postMessageId).catch((err) => {
        if (!isGone(err)) throw err
      })
      await save(db, s.id, { post_channel_id: null, post_message_id: null, post_hash: null })
      return 1
    }
    const payload = scrimPost(s, siteUrl)
    const hash = await boardHash(payload)
    if (hash === s.postHash) return 0
    try {
      await editMessage(s.postChannelId, s.postMessageId, payload)
      await save(db, s.id, { post_hash: hash })
      return 1
    } catch (err) {
      if (!isGone(err)) throw err
      // Deleted by hand: the scheduler posts it again.
      await save(db, s.id, { post_channel_id: null, post_message_id: null, post_hash: null, post_claimed_at: null })
      return 0
    }
  }
  if (!wanted || !channelId || !(await claim(db, s.id, 'post_claimed_at', 'post_message_id', now))) return 0
  const payload = scrimPost(s, siteUrl)
  try {
    const { id } = await sendMessage(channelId, payload)
    await save(db, s.id, { post_channel_id: channelId, post_message_id: id, post_hash: await boardHash(payload) })
    return 1
  } catch (err) {
    await save(db, s.id, { post_claimed_at: null })
    throw err
  }
}

/** The two teams' private channel. One per set scrim, so listing the server's channels here is rare. */
async function makeRoom(db: SupabaseClient, s: BotScrim, now: number): Promise<string | null> {
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  if (!guildId || !botUserId || !(await claim(db, s.id, 'room_claimed_at', 'room_channel_id', now))) return null
  try {
    const [channels, staffRoleId] = await Promise.all([getGuildChannels(guildId), loadStaffRoleId(db)])
    const pick = pickCategory(SCRIM_CATEGORY, channels)
    const parent = pick.id ?? (await createChannel(guildId, { name: pick.name, type: 4, permission_overwrites: [] }, 'HSL scrims')).id
    const teamRoleIds = [s.team?.roleId, s.opponent?.roleId].filter((x): x is string => Boolean(x))
    const room = await createChannel(
      guildId,
      { name: roomName(s), type: 0, parent_id: parent, permission_overwrites: openOverwrites({ guildId, teamRoleIds, staffRoleId, casterRoleId: null, botUserId }) },
      'HSL scrim',
    )
    await save(db, s.id, { room_channel_id: room.id })
    return room.id
  } catch (err) {
    await save(db, s.id, { room_claimed_at: null })
    throw err
  }
}

async function pingBoth(db: SupabaseClient, s: BotScrim, payload: MessagePayload): Promise<MessagePayload> {
  const rosters = await Promise.all([s.team, s.opponent].map((t) => (t ? loadRosterDiscordIds(db, t.id) : [])))
  return withMentions(payload, rosters.flat())
}

async function syncRoom(db: SupabaseClient, s: BotScrim, siteUrl: string, now: number): Promise<number> {
  const plan = scrimPlan(s, now)
  let changed = 0
  if (plan.dropRoom) {
    await deleteChannel(s.roomChannelId!, 'HSL scrim over').catch((err) => {
      if (!isGone(err)) throw err
    })
    await save(db, s.id, { room_channel_id: null })
    s.roomChannelId = null
    return 1
  }
  if (plan.makeRoom) {
    s.roomChannelId = await makeRoom(db, s, now)
    if (s.roomChannelId) changed++
  }
  const room = s.roomChannelId
  if (!room) return changed
  const say = (column: 'room_told_at' | 'reminded_at' | 'cancel_told_at', payload: MessagePayload) =>
    tellOnce(db, s.id, column, async () => sendMessage(room, await pingBoth(db, s, payload)))
  try {
    if (s.status === 'set' && !s.roomToldAt && (await say('room_told_at', roomIntro(s, siteUrl)))) changed++
    if (plan.remind && (await say('reminded_at', roomReminder(s)))) changed++
    if (plan.tellCanceled && (await say('cancel_told_at', roomCanceled(s, siteUrl)))) changed++
  } catch (err) {
    // Deleted by hand: leave it that way.
    if (discordErrorCode(err) !== UNKNOWN_CHANNEL) throw err
    await save(db, s.id, { room_told_at: new Date(now).toISOString(), reminded_at: new Date(now).toISOString(), cancel_told_at: new Date(now).toISOString() })
  }
  return changed
}

async function syncOne(db: SupabaseClient, s: BotScrim, channelId: string | null, siteUrl: string, now: number): Promise<number> {
  const plan = scrimPlan(s, now)
  // A problem with the post (say, #scrims was deleted) mustn't keep the teams from their channel.
  let failed: unknown = null
  let changed = await syncPost(db, s, plan.post, channelId, siteUrl, now).catch((err) => {
    failed = err
    return 0
  })
  changed += await syncRoom(db, s, siteUrl, now)
  if (failed) throw failed
  if (scrimPlan(s, now).done) await save(db, s.id, { discord_done_at: new Date(now).toISOString() })
  return changed
}

/** A scrim was posted, taken or called off (discord-sync). */
export async function syncScrim(db: SupabaseClient, id: string, channels: Channels, siteUrl: string, now = Date.now()): Promise<void> {
  // Once more after making something: the scrim may have changed meanwhile, and that run had to skip it.
  for (let i = 0; i < 2; i++) {
    const [s] = await loadScrims(db, { id })
    if (!s || !(await syncOne(db, s, channels.scrims, siteUrl, now))) return
  }
}

async function saveChannel(db: SupabaseClient, id: string | null): Promise<void> {
  const { data, error } = await db.from('app_settings').select('value').eq('key', 'discord_channels').maybeSingle()
  // Never write the settings back without having read them: every other channel would be lost.
  if (error) throw error
  const { error: e2 } = await db.from('app_settings').upsert({ key: 'discord_channels', value: { ...((data?.value ?? {}) as Record<string, unknown>), scrims: id } })
  if (e2) throw e2
}

/** The stored #scrims, else a new one next to #teams-recruiting (or #free-agents). */
async function ensureChannel(db: SupabaseClient, channels: Channels): Promise<string | null> {
  if (channels.scrims) return channels.scrims
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  if (!guildId || !botUserId) return null
  const beside = channels.recruiting ?? channels.lfg
  const parent = beside ? await discordRequest<{ parent_id?: string | null }>('GET', `/channels/${beside}`) : null
  const channel = await createChannel(
    guildId,
    {
      name: 'scrims',
      type: 0,
      parent_id: parent?.parent_id ?? undefined,
      topic: 'Practice matches between league teams. Post one or accept one here, or on the site.',
      permission_overwrites: scrimsChannelOverwrites({ guildId, botUserId }),
    },
    'HSL scrims',
  )
  await saveChannel(db, channel.id)
  return channel.id
}

/** Scheduler: the channel and its intro, then every scrim Discord isn't finished with. */
export async function runScrims(
  db: SupabaseClient,
  channels: Channels,
  siteUrl: string,
  now: number,
  onError: (scrimId: string | null, err: unknown) => Promise<void>,
): Promise<number> {
  let done = 0
  let channelId = channels.scrims
  try {
    channelId = await ensureChannel(db, channels)
    if (channelId) done += await reconcile(db, 'scrims', [{ key: 'scrims:intro', channelId, payload: scrimsIntro(siteUrl), keep: true }])
  } catch (err) {
    // Deleted by hand: the next pass makes a new one.
    if (discordErrorCode(err) === UNKNOWN_CHANNEL && channels.scrims) await saveChannel(db, null)
    channelId = null
    await onError(null, err)
  }
  // Teams that left the league, before anything is posted for them.
  const { error } = await db.rpc('scrims_tidy')
  if (error) await onError(null, error)
  for (const s of await loadScrims(db, 'unfinished', now)) {
    try {
      const n = await syncOne(db, s, channelId, siteUrl, now)
      done += n
      // It may have been taken or called off while this pass was posting: check once more.
      if (n) await syncScrim(db, s.id, { ...channels, scrims: channelId }, siteUrl, now)
    } catch (err) {
      await onError(s.id, err)
    }
  }
  return done
}
