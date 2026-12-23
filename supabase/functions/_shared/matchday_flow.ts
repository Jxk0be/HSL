/**
 * Match-day channels (scheduler, every run). Regular-season and playoff matches only: preseason
 * pairs already have their shared PRESEASON channel.
 *  - open:    team-scheduled matches (play_by set): Monday 12:00 AM ET of the match's league week,
 *             in the "Matchups" category, with the scheduling intro (matchup_messages.ts), so the
 *             teams agree on a time there. Fixed-time matches: 15 minutes before the start, in
 *             "Match Day". Playoff matches: as soon as the match exists, in "Playoffs"
 *             (playoff_channels.ts). Both teams, admins and casters can use it. The id is saved on
 *             matches.discord_match_channel_id before anything is posted, so a retry never makes
 *             a second channel.
 *  - archive: once the match is confirmed, forfeited or canceled, the teams lose access, the
 *             channel moves to a "Match Archive" category (a new one each 50 channels) and stays
 *             for audit. matches.discord_match_channel_closed_at marks it done. A reported no-show
 *             waits a day first (withoutFreshNoShows).
 *  - #playoff-general (syncPlayoffGeneral): one channel per bracket for its playoff teams; the id is
 *    in discord_boards `playoffgen:<season>[:<division>]` and the season cleanup deletes it.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { createChannel, deleteChannel, discordErrorCode, editChannel, getGuildChannels, pinMessage, sendMessage, UNKNOWN_CHANNEL, type GuildChannel } from './discord.ts'
import {
  generalAccessHash,
  generalChannelName,
  generalIntro,
  generalKey,
  PLAYOFF_CATEGORY,
  playoffChannelName,
  playoffIntro,
  playoffPairChanged,
  shouldOpenPlayoff,
} from './playoff_channels.ts'
import { loadRosterDiscordIds } from './match_data.ts'
import { KEEP_CHANNEL } from './no_show_messages.ts'
import { withMentions } from './match_messages.ts'
import { matchupIntro, shouldOpenMatchup } from './matchup_messages.ts'
import {
  ARCHIVE_CATEGORY,
  archivedNotice,
  archivedOverwrites,
  MATCHDAY_CATEGORY,
  MATCHUP_CATEGORY,
  matchChannelName,
  matchdayIntro,
  OPEN_BEFORE,
  OPEN_UNTIL,
  openOverwrites,
  pickCategory,
  SETTLED,
  shouldOpen,
} from './matchday_messages.ts'

const REASON = 'HSL match-day channel'

interface Env {
  guildId: string
  botUserId: string
  staffRoleId: string | null
  casterRoleId: string | null
}

async function loadEnv(db: SupabaseClient): Promise<Env | null> {
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  if (!guildId || !botUserId) return null
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord').maybeSingle()
  const roles = (data?.value as { roles?: { staff?: string; caster?: string } } | null)?.roles ?? {}
  return { guildId, botUserId, staffRoleId: roles.staff ?? null, casterRoleId: roles.caster ?? null }
}

async function categoryFor(env: Env, base: string, channels: GuildChannel[]): Promise<string> {
  const pick = pickCategory(base, channels)
  if (pick.id) return pick.id
  const created = await createChannel(env.guildId, { name: pick.name, type: 4, permission_overwrites: [] }, REASON)
  channels.push({ id: created.id, name: pick.name, type: 4, parent_id: null })
  return created.id
}

const TEAM = 'id, name, tag, discord_role_id'
const COLUMNS = `id, week, stage, playoff_round, bracket_slot, best_of, status, scheduled_at, play_by, schedule_by, discord_match_channel_id, home:teams!matches_home_team_id_fkey(${TEAM}), away:teams!matches_away_team_id_fkey(${TEAM})`

type Row = {
  id: string
  week: number
  stage: string
  playoff_round: number | null
  bracket_slot: string | null
  best_of: number
  status: string
  scheduled_at: string
  /** Team-scheduled: the deadline. Null for fixed-time matches. */
  play_by: string | null
  schedule_by: string | null
  discord_match_channel_id: string | null
  home: { id: string; name: string; tag: string; discord_role_id: string | null }
  away: { id: string; name: string; tag: string; discord_role_id: string | null }
}

/** Opens due channels and archives settled ones. Returns counts; errors per match go to onError. */
export async function syncMatchdayChannels(
  db: SupabaseClient,
  siteUrl: string,
  now: number,
  onError: (what: string, matchId: string, err: unknown) => Promise<void>,
): Promise<{ opened: number; archived: number; repaired: number }> {
  const env = await loadEnv(db)
  if (!env) return { opened: 0, archived: 0, repaired: 0 }

  const [{ data: due }, { data: weekly }, { data: playoff }, { data: done }, { data: livePlayoff }] = await Promise.all([
    db
      .from('matches')
      .select(COLUMNS)
      .eq('stage', 'regular')
      .is('play_by', null)
      .is('discord_match_channel_id', null)
      .not('status', 'in', `(${SETTLED.join(',')})`)
      .gte('scheduled_at', new Date(now - OPEN_UNTIL).toISOString())
      .lte('scheduled_at', new Date(now + OPEN_BEFORE).toISOString()),
    // Team-scheduled: everything up to the end of next week; shouldOpenMatchup picks this week's.
    db
      .from('matches')
      .select(COLUMNS)
      .eq('stage', 'regular')
      .not('play_by', 'is', null)
      .is('discord_match_channel_id', null)
      .not('status', 'in', `(${SETTLED.join(',')})`)
      .gt('play_by', new Date(now).toISOString())
      .lte('play_by', new Date(now + 8 * 24 * 3600_000).toISOString()),
    // Playoffs: every unsettled match that has no channel yet (it exists once both teams are known).
    db
      .from('matches')
      .select(COLUMNS)
      .eq('stage', 'playoff')
      .is('discord_match_channel_id', null)
      .not('status', 'in', `(${SETTLED.join(',')})`)
      .gte('scheduled_at', new Date(now - OPEN_UNTIL).toISOString()),
    db
      .from('matches')
      .select(COLUMNS)
      .not('discord_match_channel_id', 'is', null)
      .is('discord_match_channel_closed_at', null)
      .in('status', SETTLED)
      .limit(20),
    // Open playoff channels, to catch a match re-paired by an overturned result upstream.
    db
      .from('matches')
      .select(COLUMNS)
      .eq('stage', 'playoff')
      .not('discord_match_channel_id', 'is', null)
      .is('discord_match_channel_closed_at', null)
      .not('status', 'in', `(${SETTLED.join(',')})`),
  ])
  const toOpen = [
    ...((due ?? []) as unknown as Row[]).filter((m) => shouldOpen(m.scheduled_at, now)),
    ...((weekly ?? []) as unknown as Row[]).filter((m) => m.play_by && shouldOpenMatchup(m.play_by, now)),
    ...((playoff ?? []) as unknown as Row[]).filter((m) => shouldOpenPlayoff(m.scheduled_at, now)),
  ]
  const toArchive = await withoutFreshNoShows(db, (done ?? []) as unknown as Row[], now)
  const openPlayoff = (livePlayoff ?? []) as unknown as Row[]
  if (!toOpen.length && !toArchive.length && !openPlayoff.length) return { opened: 0, archived: 0, repaired: 0 }

  const channels = await getGuildChannels(env.guildId)
  let repaired = 0

  // A playoff channel made for a pair that no longer plays this match (a staff override upstream
  // changed who advanced): delete it and open a new one for the current pair below, in this pass.
  for (const m of openPlayoff) {
    const channelId = m.discord_match_channel_id!
    const ch = channels.find((c) => c.id === channelId)
    if (!ch || !playoffPairChanged(ch.permission_overwrites, m.home.discord_role_id, m.away.discord_role_id)) continue
    try {
      await deleteChannel(channelId, `${REASON}: the matchup changed after a result was overturned`).catch((err) => {
        if (discordErrorCode(err) !== UNKNOWN_CHANNEL) throw err
      })
      const idx = channels.indexOf(ch)
      if (idx >= 0) channels.splice(idx, 1)
      const { error } = await db.from('matches').update({ discord_match_channel_id: null }).eq('id', m.id).eq('discord_match_channel_id', channelId)
      if (error) throw new Error(`clearing the old channel failed: ${error.message}`)
      repaired++
      if (shouldOpenPlayoff(m.scheduled_at, now)) toOpen.push({ ...m, discord_match_channel_id: null })
    } catch (err) {
      await onError('matchday_repair', m.id, err)
    }
  }
  const modeNames = toOpen.some((m) => m.stage === 'playoff') ? await loadModeNames(db) : new Map<number, string>()
  let opened = 0
  let archived = 0

  for (const m of toOpen) {
    try {
      if (!m.home.discord_role_id || !m.away.discord_role_id) continue // team roles not synced yet; next run
      const playoffMatch = m.stage === 'playoff'
      const parent = await categoryFor(env, playoffMatch ? PLAYOFF_CATEGORY : m.play_by ? MATCHUP_CATEGORY : MATCHDAY_CATEGORY, channels)
      const ch = await createChannel(
        env.guildId,
        {
          name: playoffMatch
            ? playoffChannelName(m.bracket_slot, m.playoff_round, m.home, m.away)
            : matchChannelName(m.week, m.stage, m.playoff_round, m.home, m.away),
          parent_id: parent,
          topic: playoffMatch
            ? `${m.home.name} [${m.home.tag}] vs ${m.away.name} [${m.away.tag}], best of ${m.best_of}. Archived once the result is in; admins can read it.`
            : m.play_by
            ? `${m.home.name} [${m.home.tag}] vs ${m.away.name} [${m.away.tag}]. Agree on a time here and propose it with /schedule. Kept after the match; admins can read it.`
            : `${m.home.name} [${m.home.tag}] vs ${m.away.name} [${m.away.tag}]. Kept after the match; admins can read it.`,
          permission_overwrites: openOverwrites({
            guildId: env.guildId,
            teamRoleIds: [m.home.discord_role_id, m.away.discord_role_id],
            staffRoleId: env.staffRoleId,
            casterRoleId: env.casterRoleId,
            botUserId: env.botUserId,
          }),
        },
        REASON,
      )
      channels.push({ id: ch.id, name: '', type: 0, parent_id: parent })
      await db.from('matches').update({ discord_match_channel_id: ch.id }).eq('id', m.id)
      const [home, away] = await Promise.all([loadRosterDiscordIds(db, m.home.id), loadRosterDiscordIds(db, m.away.id)])
      let modes: (string | null)[] = []
      if (playoffMatch) {
        const { data: order } = await db.rpc('match_mode_slots', { p_match_id: m.id })
        modes = ((order ?? []) as (number | null)[]).map((n) => (n === null ? null : (modeNames.get(n) ?? null)))
      }
      await sendMessage(
        ch.id,
        withMentions(
          playoffMatch
            ? playoffIntro(
                { id: m.id, slot: m.bracket_slot, round: m.playoff_round, bestOf: m.best_of, scheduledAt: m.scheduled_at, playBy: m.play_by, home: m.home, away: m.away, modes },
                siteUrl,
                now,
              )
            : m.play_by
            ? matchupIntro({ id: m.id, week: m.week, stage: m.stage, playBy: m.play_by, scheduleBy: m.schedule_by, bestOf: m.best_of, home: m.home, away: m.away }, siteUrl)
            : matchdayIntro({ id: m.id, week: m.week, stage: m.stage, scheduledAt: m.scheduled_at, home: m.home, away: m.away }, siteUrl),
          [...home, ...away],
        ),
      )
      opened++
    } catch (err) {
      await onError('matchday_open', m.id, err)
    }
  }

  for (const m of toArchive) {
    try {
      const channelId = m.discord_match_channel_id!
      if (channels.some((c) => c.id === channelId)) {
        await sendMessage(channelId, archivedNotice(m.status)).catch(() => undefined)
        const parent = await categoryFor(env, ARCHIVE_CATEGORY, channels)
        await editChannel(
          channelId,
          { parent_id: parent, permission_overwrites: archivedOverwrites({ guildId: env.guildId, staffRoleId: env.staffRoleId, botUserId: env.botUserId }) },
          REASON,
        )
        const known = channels.find((c) => c.id === channelId)
        if (known) known.parent_id = parent
      }
      await db.from('matches').update({ discord_match_channel_closed_at: new Date(now).toISOString() }).eq('id', m.id)
      archived++
    } catch (err) {
      if (discordErrorCode(err) === UNKNOWN_CHANNEL) {
        // Deleted by hand: nothing left to archive.
        await db.from('matches').update({ discord_match_channel_closed_at: new Date(now).toISOString() }).eq('id', m.id)
        continue
      }
      await onError('matchday_archive', m.id, err)
    }
  }
  return { opened, archived, repaired }
}

/** A reported no-show keeps its channel for a day: the teams may still be sorting it out, and Staff can overturn it. */
async function withoutFreshNoShows(db: SupabaseClient, rows: Row[], now: number): Promise<Row[]> {
  const forfeits = rows.filter((m) => m.status === 'forfeit').map((m) => m.id)
  if (!forfeits.length) return rows
  const { data, error } = await db
    .from('no_show_reports')
    .select('match_id')
    .in('match_id', forfeits)
    .is('overturned_at', null)
    .gt('created_at', new Date(now - KEEP_CHANNEL).toISOString())
  if (error) throw error
  const fresh = new Set((data ?? []).map((r) => r.match_id))
  return rows.filter((m) => !fresh.has(m.id))
}

/** series_slot → mode name, active modes only. */
async function loadModeNames(db: SupabaseClient): Promise<Map<number, string>> {
  const { data } = await db.from('game_modes').select('name, series_slot').eq('active', true).not('series_slot', 'is', null)
  return new Map((data ?? []).map((g) => [g.series_slot as number, g.name as string]))
}

type GeneralTeam = { id: string; name: string; tag: string; discord_role_id: string | null }

/**
 * #playoff-general: made once the running season has a bracket (one channel per division with 2+
 * divisions), for the seeded teams (their team roles), HSL Staff, HSL Caster and the bot; access is
 * redone when the seeds or a team role change.
 */
export async function syncPlayoffGeneral(db: SupabaseClient, siteUrl: string): Promise<{ opened: number; updated: number }> {
  const done = { opened: 0, updated: 0 }
  const env = await loadEnv(db)
  if (!env) return done
  const { data: season } = await db.from('seasons').select('id, name').in('status', ['regular', 'playoffs']).maybeSingle()
  if (!season) return done
  const [{ data: brackets }, { data: divisions }] = await Promise.all([
    db.from('playoff_brackets').select('division_id, seeds, deadlines').eq('season_id', season.id),
    db.from('divisions').select('id, name').eq('season_id', season.id),
  ])
  for (const b of brackets ?? []) {
    const division = (divisions ?? []).length > 1 ? ((divisions ?? []).find((d) => d.id === b.division_id) ?? null) : null
    const r = await syncGeneral(db, env, season, b, division, siteUrl)
    if (r) done[r]++
  }
  return done
}

async function syncGeneral(
  db: SupabaseClient,
  env: Env,
  season: { id: string; name: string },
  bracket: { seeds: unknown; deadlines: unknown },
  division: { id: string; name: string } | null,
  siteUrl: string,
): Promise<'opened' | 'updated' | null> {
  const seasonName = division ? `${season.name} ${division.name}` : season.name
  const seedIds = (bracket.seeds ?? []) as string[]
  const { data: teamRows } = await db.from('teams').select('id, name, tag, discord_role_id').in('id', seedIds)
  const seeds = seedIds.map((id) => (teamRows ?? []).find((t) => t.id === id)).filter((t): t is GeneralTeam => Boolean(t))
  const roleIds = seeds.map((t) => t.discord_role_id).filter((x): x is string => Boolean(x))
  if (seeds.length < seedIds.length || roleIds.length < seeds.length) return null // team roles not synced yet; next run
  const overwrites = openOverwrites({ guildId: env.guildId, teamRoleIds: roleIds, staffRoleId: env.staffRoleId, casterRoleId: env.casterRoleId, botUserId: env.botUserId })
  const hash = generalAccessHash(roleIds)
  const key = generalKey(season.id, division?.id)
  const { data: row } = await db.from('discord_boards').select('channel_id, content_hash').eq('key', key).maybeSingle()

  if (row) {
    if (row.content_hash === hash) return null
    try {
      await editChannel(row.channel_id, { permission_overwrites: overwrites }, REASON)
      await db.from('discord_boards').update({ content_hash: hash, updated_at: new Date().toISOString() }).eq('key', key)
      return 'updated'
    } catch (err) {
      if (discordErrorCode(err) !== UNKNOWN_CHANNEL) throw err
      await db.from('discord_boards').delete().eq('key', key) // deleted by hand: made again below
    }
  }

  const channels = await getGuildChannels(env.guildId)
  const parent = await categoryFor(env, PLAYOFF_CATEGORY, channels)
  const ch = await createChannel(
    env.guildId,
    {
      name: generalChannelName(division?.name),
      parent_id: parent,
      topic: `${seasonName} playoffs: all ${seeds.length} teams and staff. Deleted when the season ends.`,
      permission_overwrites: overwrites,
    },
    REASON,
  )
  // Saved before posting, so a retry never makes a second channel (message id filled in below).
  await db.from('discord_boards').upsert({ key, channel_id: ch.id, message_id: '', content_hash: hash, keep: true, updated_at: new Date().toISOString() })
  const deadlines = (bracket.deadlines ?? {}) as { start?: string; start_by?: string }
  const rosters = await Promise.all(seeds.map((t) => loadRosterDiscordIds(db, t.id)))
  const intro = await sendMessage(
    ch.id,
    withMentions(generalIntro({ seasonName, seeds, start: deadlines.start ?? null, startBy: deadlines.start_by ?? null }, siteUrl), rosters.flat()),
  )
  await db.from('discord_boards').update({ message_id: intro.id }).eq('key', key)
  await pinMessage(ch.id, intro.id, REASON).catch(() => undefined)
  return 'opened'
}
