/**
 * Season cleanup (after admin_end_season): removes everything the ended season left in Discord.
 *  1. every team role and team text/voice channel of the season (syncTeam removes them because
 *     the season is no longer running), and its division roles,
 *  2. every match/matchup channel of the season, archived ones included, and preseason channels,
 *  3. match categories left empty (Match Archive N, Matchups, Match Day; recreated by name later),
 *  4. resyncs every player rostered that season (team, Captain and Player roles off, Free Agent on).
 * It also adds one thing: the season's champion role(s), before step 4 hands them to the winning roster.
 *
 * Resumable: a run claims the season for 3 minutes (season_cleanup_claim), stops when its time
 * budget runs out and saves where it got to (the player cursor; teams and channels are found again
 * from what is still set in the database). discord-sync then calls itself to carry on, and the
 * scheduler nudges an unfinished cleanup every pass (up to 6 tries; the Admin can run it again).
 */
import { deleteChannel, discordErrorCode, getGuildChannels, UNKNOWN_CHANNEL } from '../_shared/discord.ts'
import { emptyMatchCategories } from '../_shared/matchday_messages.ts'
import { generalKey } from '../_shared/playoff_channels.ts'
import { emptyStats, ensureSettings, logError, syncChampionRoles, syncDivisionRoles, syncTeam, syncUser, type SyncEnv } from './sync.ts'

const REASON = 'HSL season ended'
const BATCH = 50

export interface CleanupCounts {
  teams: number
  channels: number
  categories: number
  players: number
  errors: number
}

export interface CleanupRun {
  /** False when another run holds the season or it's already finished. */
  claimed: boolean
  done: boolean
  counts: CleanupCounts
}

async function deleteIfThere(channelId: string): Promise<void> {
  try {
    await deleteChannel(channelId, REASON)
  } catch (err) {
    if (discordErrorCode(err) !== UNKNOWN_CHANNEL) throw err
  }
}

export async function runSeasonCleanup(env: SyncEnv, seasonId: string, budgetMs = 100_000): Promise<CleanupRun> {
  const { db } = env
  const counts: CleanupCounts = { teams: 0, channels: 0, categories: 0, players: 0, errors: 0 }
  const { data: claimed } = await db.rpc('season_cleanup_claim', { p_season_id: seasonId })
  if (claimed !== true) return { claimed: false, done: false, counts }

  const { data: row } = await db.from('season_discord_cleanup').select('user_cursor, counts').eq('season_id', seasonId).maybeSingle()
  const before = (row?.counts ?? {}) as Partial<CleanupCounts>
  let cursor: string | null = (row?.user_cursor as string | null) ?? null
  const stopAt = Date.now() + budgetMs
  const outOfTime = () => Date.now() > stopAt
  let lastError: string | null = null
  const fail = async (what: string, payload: Record<string, unknown>, err: unknown) => {
    counts.errors++
    lastError = `${what}: ${err instanceof Error ? err.message : String(err)}`.slice(0, 500)
    await logError(db, `season_cleanup:${what}`, { season_id: seasonId, ...payload }, err)
  }
  const total = (): CleanupCounts => ({
    teams: (before.teams ?? 0) + counts.teams,
    channels: (before.channels ?? 0) + counts.channels,
    categories: (before.categories ?? 0) + counts.categories,
    players: (before.players ?? 0) + counts.players,
    errors: counts.errors,
  })
  const finish = async (done: boolean): Promise<CleanupRun> => {
    await db.rpc('season_cleanup_release', {
      p_season_id: seasonId,
      p_cursor: cursor,
      p_counts: total(),
      p_finished: done,
      p_error: lastError,
    })
    return { claimed: true, done, counts }
  }

  try {
    const { data: season } = await db.from('seasons').select('status').eq('id', seasonId).maybeSingle()
    if (season?.status !== 'complete') {
      lastError = 'The season is not complete.'
      return await finish(false)
    }
    const settings = await ensureSettings(env)
    const stats = emptyStats()

    // 1. Team roles and channels.
    const { data: teams } = await db
      .from('teams')
      .select('id')
      .eq('season_id', seasonId)
      .or('discord_role_id.not.is.null,discord_channel_id.not.is.null,discord_voice_channel_id.not.is.null')
    for (const t of teams ?? []) {
      if (outOfTime()) return await finish(false)
      try {
        await syncTeam(env, t.id, settings, stats, { syncMembers: false })
        counts.teams++
      } catch (err) {
        await fail('team', { team_id: t.id }, err)
      }
    }

    // 1b. Division roles (the season isn't running, so syncDivisionRoles deletes them).
    try {
      await syncDivisionRoles(env)
    } catch (err) {
      await fail('division_roles', {}, err)
    }

    // 1c. The champion role(s); the winning roster gets them with the other players below.
    try {
      await syncChampionRoles(env, settings)
    } catch (err) {
      await fail('champion_roles', {}, err)
    }

    // 2. Match and preseason channels.
    const [{ data: matches }, { data: pairings }] = await Promise.all([
      db.from('matches').select('id, discord_match_channel_id').eq('season_id', seasonId).not('discord_match_channel_id', 'is', null),
      db.from('preseason_pairings').select('id, discord_channel_id').eq('season_id', seasonId).not('discord_channel_id', 'is', null),
    ])
    const doneMatches: string[] = []
    const donePairings: string[] = []
    const forget = async () => {
      if (!doneMatches.length && !donePairings.length) return
      await db.rpc('season_cleanup_forget_channels', { p_match_ids: doneMatches.splice(0), p_pairing_ids: donePairings.splice(0) })
    }
    const channelJobs = [
      ...(matches ?? []).map((m) => ({ kind: 'match' as const, id: m.id as string, channel: m.discord_match_channel_id as string })),
      ...(pairings ?? []).map((p) => ({ kind: 'pairing' as const, id: p.id as string, channel: p.discord_channel_id as string })),
    ]
    for (const job of channelJobs) {
      if (outOfTime()) {
        await forget()
        return await finish(false)
      }
      try {
        await deleteIfThere(job.channel)
        ;(job.kind === 'match' ? doneMatches : donePairings).push(job.id)
        counts.channels++
        if (doneMatches.length + donePairings.length >= 20) await forget()
      } catch (err) {
        await fail('channel', { [job.kind === 'match' ? 'match_id' : 'pairing_id']: job.id }, err)
      }
    }
    await forget()

    // 2b. #playoff-general (discord_boards `playoffgen:<season>`, one per division with 2+).
    try {
      const { data: channels } = await db.from('discord_boards').select('key, channel_id').like('key', `${generalKey(seasonId)}%`)
      for (const general of channels ?? []) {
        await deleteIfThere(general.channel_id)
        await db.from('discord_boards').delete().eq('key', general.key)
        counts.channels++
      }
    } catch (err) {
      await fail('playoff_general', {}, err)
    }

    // 3. Empty match categories.
    try {
      const channels = await getGuildChannels(env.guildId)
      for (const id of emptyMatchCategories(channels)) {
        if (outOfTime()) return await finish(false)
        await deleteIfThere(id)
        counts.categories++
      }
    } catch (err) {
      await fail('categories', {}, err)
    }

    // 4. Players: roles follow the database again (no team role, Free Agent back).
    while (true) {
      const { data: ids, error } = await db.rpc('season_cleanup_players', { p_season_id: seasonId, p_after: cursor, p_limit: BATCH })
      if (error) throw error
      const list = (ids ?? []) as string[]
      if (!list.length) break
      for (const userId of list) {
        if (outOfTime()) return await finish(false)
        try {
          await syncUser(env, userId, settings, stats)
          counts.players++
        } catch (err) {
          await fail('player', { user_id: userId }, err)
        }
        cursor = userId
      }
    }
    return await finish(counts.errors === 0)
  } catch (err) {
    await fail('run', {}, err)
    return await finish(false)
  }
}
