/**
 * Makes Discord match the database. Every operation recomputes the desired state, so it is safe
 * to run any number of times, in any order.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  addMemberRole,
  createChannel,
  createRole,
  deleteChannel,
  deleteRole,
  discordErrorCode,
  editChannel,
  editRole,
  getGuildChannels,
  getGuildMember,
  kickGuildMember,
  banGuildMember,
  getGuildRoles,
  removeMemberRole,
  setRolePositions,
  MISSING_ACCESS,
  UNKNOWN_CHANNEL,
  UNKNOWN_MEMBER,
  UNKNOWN_ROLE,
  type GuildChannel,
  type GuildRole,
  describeDiscordError,
  getUser,
} from '../_shared/discord.ts'
import { saveDiscordProfile } from '../_shared/discord_profile.ts'
import {
  desiredRoles,
  FIXED_ROLE_SPECS,
  oldestRoleNamed,
  roleDiff,
  TEAM_CATEGORY_NAME,
  TEAM_ROLE_COLOR,
  teamChannelName,
  teamChannelOverwrites,
  teamRolePlacement,
  teamVoiceChannelName,
  teamVoiceOverwrites,
  type DiscordSettings,
  type FixedRoles,
} from './plan.ts'
import { postTeamGuide } from './guides.ts'

const ACTIVE = ['signups', 'regular', 'playoffs']
const REASON = 'HSL role sync'

export interface SyncEnv {
  db: SupabaseClient
  guildId: string
  botUserId: string
}

export interface SyncStats {
  teams: number
  users: number
  rolesAdded: number
  rolesRemoved: number
  notInServer: number
  errors: number
}

export const emptyStats = (): SyncStats => ({
  teams: 0,
  users: 0,
  rolesAdded: 0,
  rolesRemoved: 0,
  notInServer: 0,
  errors: 0,
})

/** Ignore "already gone" errors when deleting. */
async function ignoreMissing(p: Promise<unknown>) {
  try {
    await p
  } catch (err) {
    const code = discordErrorCode(err)
    if (code !== UNKNOWN_ROLE && code !== UNKNOWN_CHANNEL) throw err
  }
}

export async function logError(db: SupabaseClient, action: string, payload: unknown, err: unknown) {
  const message = describeDiscordError(err)
  console.error(action, message)
  await db.from('discord_sync_errors').insert({ action, payload, error: message.slice(0, 2000) })
}

// ---- Fixed roles and the team category ---------------------------------------
/**
 * The fixed role ids and the team category id, creating any that are missing.
 * `needCategory: false` (user syncs, which never touch channels) trusts the stored category id and
 * skips GET /guilds/{id}/channels: that route has a tight rate limit, and every user sync used to
 * hit it, so a burst of user syncs starved a full resync (Dec 8, 2026: 429 on full_resync).
 * Pass `channels` when the caller already listed them.
 */
export async function ensureSettings(
  env: SyncEnv,
  roles?: GuildRole[],
  opts: { needCategory?: boolean; channels?: GuildChannel[] } = {},
): Promise<DiscordSettings> {
  const { db, guildId } = env
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord').maybeSingle()
  const stored = (data?.value ?? {}) as Partial<DiscordSettings>
  const guildRoles = roles ?? (await getGuildRoles(guildId))
  const byId = new Map(guildRoles.map((r) => [r.id, r]))

  const fixed = {} as FixedRoles
  for (const key of Object.keys(FIXED_ROLE_SPECS) as (keyof FixedRoles)[]) {
    const spec = FIXED_ROLE_SPECS[key]
    const storedId = stored.roles?.[key]
    const existing = storedId ? byId.get(storedId) : undefined
    const sameName = oldestRoleNamed(guildRoles, spec.name)
    if (existing ?? sameName) {
      fixed[key] = (existing ?? sameName)!.id
      continue
    }
    // Missing: create it, then re-read. If another sync created one at the same moment, keep the
    // oldest copy and delete ours (no duplicate roles, Dec 8, 2026).
    const created = await createRole(guildId, { ...spec, hoist: false }, REASON)
    const keep = oldestRoleNamed(await getGuildRoles(guildId), spec.name) ?? created
    if (keep.id !== created.id) await deleteRole(guildId, created.id, `${REASON}: duplicate`).catch(() => {})
    fixed[key] = keep.id
  }

  if (opts.needCategory === false && stored.team_category_id) {
    const settings: DiscordSettings = { roles: fixed, team_category_id: stored.team_category_id }
    if (JSON.stringify(fixed) !== JSON.stringify(stored.roles)) {
      await db.from('app_settings').upsert({ key: 'discord', value: settings })
    }
    return settings
  }

  const channels = opts.channels ?? (await getGuildChannels(guildId))
  const category =
    channels.find((c) => c.id === stored.team_category_id && c.type === 4) ??
    channels.find((c) => c.type === 4 && c.name.toLowerCase() === TEAM_CATEGORY_NAME.toLowerCase())
  const categoryId = category?.id ?? (await createChannel(guildId, { name: TEAM_CATEGORY_NAME, type: 4 }, REASON)).id

  const settings: DiscordSettings = { roles: fixed, team_category_id: categoryId }
  if (JSON.stringify(settings) !== JSON.stringify({ roles: stored.roles, team_category_id: stored.team_category_id })) {
    await db.from('app_settings').upsert({ key: 'discord', value: settings })
  }
  return settings
}

async function managedRoleIds(db: SupabaseClient, fixed: FixedRoles): Promise<Set<string>> {
  const { data } = await db.from('teams').select('discord_role_id').not('discord_role_id', 'is', null)
  return new Set([...Object.values(fixed), ...(data ?? []).map((t) => t.discord_role_id as string)])
}

// ---- Users -------------------------------------------------------------------
/**
 * Remember whether the user is in the league server (discord_presence), so the site can warn
 * their team. Never fails the sync: a missing row just reads as "not checked yet".
 */
async function recordPresence(db: SupabaseClient, userId: string, inServer: boolean) {
  const { error } = await db
    .from('discord_presence')
    .upsert({ user_id: userId, in_server: inServer, checked_at: new Date().toISOString() })
  if (error) console.error('presence save failed', error)
}

export async function syncUser(
  env: SyncEnv,
  userId: string,
  settings: DiscordSettings,
  stats: SyncStats,
  managed?: Set<string>,
): Promise<void> {
  const { db, guildId } = env
  const { data: profile } = await db
    .from('profiles')
    .select('id, discord_id, is_free_agent, banned_until')
    .eq('id', userId)
    .maybeSingle()
  if (!profile?.discord_id) return

  const [completeRes, staffRes, membershipsRes] = await Promise.all([
    db.rpc('is_profile_complete', { p_user_id: userId }),
    db.from('staff_roles').select('role').eq('user_id', userId),
    db
      .from('team_members')
      .select('role, team:teams!inner(id, status, banned_at, captain_id, co_captain_id, discord_role_id, season:seasons!inner(status))')
      .eq('user_id', userId)
      .is('left_at', null)
      .eq('is_emergency', false),
  ])
  // A failed read must never look like "no team" / "no staff role": that would strip the player's
  // roles and count as a success (Dec 7, 2026: a broken teams→seasons embed did exactly that).
  // Throw instead, so the caller logs it to discord_sync_errors and nothing is removed.
  const readError = completeRes.error ?? staffRes.error ?? membershipsRes.error
  if (readError) throw new Error(`user_sync read failed: ${readError.message}`)
  const complete = completeRes.data
  const staff = staffRes.data
  const memberships = membershipsRes.data
  // The embed's inferred types are wrong for a to-one join (same as before, when this mapped to any).
  // deno-lint-ignore no-explicit-any
  const activeMembership: any = (memberships ?? []).find(
    // deno-lint-ignore no-explicit-any
    (m: any) =>
      m.team.status === 'approved' && !m.team.banned_at && ACTIVE.includes(m.team.season.status) && m.team.discord_role_id,
  )
  const active = activeMembership?.team
  // A team's manager gets the Captain role too (they have a co-captain's powers).
  const isManager = activeMembership?.role === 'manager'

  const want = desiredRoles(
    {
      teamRoleId: active?.discord_role_id ?? null,
      isCaptain: Boolean(active && (isManager || active.captain_id === userId || active.co_captain_id === userId)),
      isFreeAgent: profile.is_free_agent,
      profileComplete: complete === true,
      banned: Boolean(profile.banned_until && new Date(profile.banned_until) > new Date()),
      staffRoles: (staff ?? []).map((s) => s.role as string),
    },
    settings.roles,
  )

  let current: string[]
  try {
    const member = await getGuildMember(guildId, profile.discord_id)
    current = member.roles
    await recordPresence(db, userId, true)
    // The member record carries their current Discord picture and name: keep the site in step.
    await saveDiscordProfile(db, userId, member.user).catch((err) => console.error('profile refresh failed', err))
  } catch (err) {
    if (discordErrorCode(err) === UNKNOWN_MEMBER) {
      stats.notInServer++
      await recordPresence(db, userId, false)
      // Not in the server: still refresh their picture and name from their Discord account.
      await getUser(profile.discord_id)
        .then((u) => saveDiscordProfile(db, userId, u))
        .catch((e) => console.error('profile refresh failed', e))
      return
    }
    throw err
  }

  const { add, remove } = roleDiff(current, want, managed ?? (await managedRoleIds(db, settings.roles)))
  for (const role of add) await addMemberRole(guildId, profile.discord_id, role, REASON)
  for (const role of remove) await removeMemberRole(guildId, profile.discord_id, role, REASON)
  stats.users++
  stats.rolesAdded += add.length
  stats.rolesRemoved += remove.length
}

// ---- Admin moderation (Admin → Content → Players) -------------------------------
/**
 * Kick from the server, queued by admin_kick_from_discord() / admin_remove_account(..., kick).
 * Someone already gone counts as done. Their presence is recorded as "not in the server" when the
 * site account still exists.
 */
export async function kickFromDiscord(env: SyncEnv, discordId: string, userId: string | null, reason: string | null) {
  try {
    await kickGuildMember(env.guildId, discordId, reason ? `${REASON}: ${reason}`.slice(0, 500) : REASON)
  } catch (err) {
    if (discordErrorCode(err) !== UNKNOWN_MEMBER) throw err
  }
  if (userId) await recordPresence(env.db, userId, false)
}

/**
 * A team banned from the league (admin_ban_team): ban every roster member from the server, delete the
 * team's role and channels (syncTeam sees the ban) and every match channel that isn't archived yet.
 * Safe to run again: missing members, channels and roles count as done.
 */
export async function banTeamFromDiscord(env: SyncEnv, teamId: string, settings: DiscordSettings, stats: SyncStats) {
  const { data, error } = await env.db.rpc('team_ban_discord', { p_team_id: teamId })
  if (error) throw new Error(`team_ban read failed: ${error.message}`)
  const info = data as {
    banned: boolean | null
    reason: string | null
    members: { user_id: string; discord_id: string }[]
    match_channels: { match_id: string; channel_id: string }[]
  }
  if (!info?.banned) return
  const reason = `${REASON}: team banned from the league${info.reason ? ` (${info.reason})` : ''}`.slice(0, 500)

  await syncTeam(env, teamId, settings, stats, { syncMembers: false })

  const done: string[] = []
  for (const m of info.match_channels ?? []) {
    try {
      await ignoreMissing(deleteChannel(m.channel_id, reason))
      done.push(m.match_id)
    } catch (err) {
      stats.errors++
      await logError(env.db, 'team_banned:match_channel', { team_id: teamId, match_id: m.match_id }, err)
    }
  }
  if (done.length) {
    const { error: forgetError } = await env.db.rpc('season_cleanup_forget_channels', { p_match_ids: done, p_pairing_ids: [] })
    if (forgetError) throw new Error(`team_ban channel save failed: ${forgetError.message}`)
  }

  for (const member of info.members ?? []) {
    try {
      await banGuildMember(env.guildId, member.discord_id, reason)
      await recordPresence(env.db, member.user_id, false)
      stats.users++
    } catch (err) {
      stats.errors++
      await logError(env.db, 'team_banned:member', { team_id: teamId, user_id: member.user_id }, err)
    }
  }
}

/** A removed site account keeps nothing league-related on Discord: take off every managed role. */
export async function stripLeagueRoles(env: SyncEnv, discordId: string, settings: DiscordSettings) {
  let current: string[]
  try {
    current = (await getGuildMember(env.guildId, discordId)).roles
  } catch (err) {
    if (discordErrorCode(err) === UNKNOWN_MEMBER) return
    throw err
  }
  const managed = await managedRoleIds(env.db, settings.roles)
  for (const role of current.filter((r) => managed.has(r))) await removeMemberRole(env.guildId, discordId, role, REASON)
}

// ---- Teams -------------------------------------------------------------------
export async function removeTeamDiscord(env: SyncEnv, roleId: string | null, channelId: string | null, voiceChannelId: string | null = null) {
  if (channelId) await ignoreMissing(deleteChannel(channelId, REASON))
  if (voiceChannelId) await ignoreMissing(deleteChannel(voiceChannelId, REASON))
  if (roleId) await ignoreMissing(deleteRole(env.guildId, roleId, REASON))
}

export async function syncTeam(
  env: SyncEnv,
  teamId: string,
  settings: DiscordSettings,
  stats: SyncStats,
  opts: { syncMembers?: boolean; guildRoles?: GuildRole[]; channelNames?: Map<string, string> } = {},
): Promise<void> {
  const { db, guildId } = env
  const { data: team, error: teamError } = await db
    .from('teams')
    .select('id, name, tag, status, banned_at, discord_role_id, discord_channel_id, discord_voice_channel_id, season:seasons!inner(status)')
    .eq('id', teamId)
    .maybeSingle()
  if (teamError) throw new Error(`team_sync read failed: ${teamError.message}`)
  if (!team) return

  // deno-lint-ignore no-explicit-any
  // A team banned from the league keeps nothing on Discord.
  const live = team.status === 'approved' && !team.banned_at && ACTIVE.includes((team.season as any).status)
  if (!live) {
    if (team.discord_role_id || team.discord_channel_id || team.discord_voice_channel_id) {
      await removeTeamDiscord(env, team.discord_role_id, team.discord_channel_id, team.discord_voice_channel_id)
      await db.from('teams').update({ discord_role_id: null, discord_channel_id: null, discord_voice_channel_id: null }).eq('id', teamId)
    }
    stats.teams++
    return
  }

  // Role: reuse if it still exists, rename if needed, otherwise create.
  const roles = opts.guildRoles ?? (await getGuildRoles(guildId))
  let roleId = team.discord_role_id && roles.some((r) => r.id === team.discord_role_id) ? team.discord_role_id : null
  const created = !roleId
  if (roleId) {
    const role = roles.find((r) => r.id === roleId)
    if (role && role.name !== team.name) await editRole(guildId, roleId, { name: team.name }, REASON)
  } else {
    roleId = (await createRole(guildId, { name: team.name, color: TEAM_ROLE_COLOR, mentionable: true }, REASON)).id
    // Save it straight away so a later failure (e.g. creating the channel) can't orphan the role.
    await db.from('teams').update({ discord_role_id: roleId }).eq('id', teamId)
  }

  // Keep team roles between Player and Captain (Discord creates new roles at the bottom).
  // Cosmetic only, so a failure is logged and the sync carries on.
  try {
    const current = created ? await getGuildRoles(guildId) : roles
    const moves = teamRolePlacement(current, roleId, settings.roles.player, settings.roles.captain)
    if (moves.length) await setRolePositions(guildId, moves, REASON)
  } catch (err) {
    await logError(db, 'role_position', { team_id: teamId }, err)
  }

  // Channel: reuse if it still exists (and refresh name and permissions), otherwise create.
  const channelNames = opts.channelNames ?? new Map((await getGuildChannels(guildId)).map((c) => [c.id, c.name]))
  const overwrites = teamChannelOverwrites({
    guildId,
    teamRoleId: roleId,
    staffRoleId: settings.roles.staff,
    botUserId: env.botUserId,
  })
  const name = teamChannelName(team.tag, team.name)
  let channelId = team.discord_channel_id && channelNames.has(team.discord_channel_id) ? team.discord_channel_id : null
  if (channelId) {
    // Discord allows only 2 renames per channel per 10 minutes, so only send the name when it changed.
    const rename = channelNames.get(channelId) !== name ? { name } : {}
    await editChannel(channelId, { ...rename, parent_id: settings.team_category_id, permission_overwrites: overwrites }, REASON)
  } else {
    channelId = (
      await createChannel(
        guildId,
        {
          name,
          parent_id: settings.team_category_id,
          topic: `${team.name} [${team.tag}] team channel. Match reminders and check-ins land here.`,
          permission_overwrites: overwrites,
        },
        REASON,
      )
    ).id
    await postTeamGuide(db, channelId)
  }

  if (channelId !== team.discord_channel_id) {
    await db.from('teams').update({ discord_role_id: roleId, discord_channel_id: channelId }).eq('id', teamId)
  }

  // Voice channel: same rules as the text channel. Optional extra, so a failure is logged and the
  // sync carries on (the text channel and roles matter more).
  try {
    const voiceOverwrites = teamVoiceOverwrites({
      guildId,
      teamRoleId: roleId,
      staffRoleId: settings.roles.staff,
      botUserId: env.botUserId,
    })
    const voiceName = teamVoiceChannelName(team.tag, team.name)
    let voiceId =
      team.discord_voice_channel_id && channelNames.has(team.discord_voice_channel_id) ? team.discord_voice_channel_id : null
    if (voiceId) {
      const rename = channelNames.get(voiceId) !== voiceName ? { name: voiceName } : {}
      try {
        await editChannel(voiceId, { ...rename, parent_id: settings.team_category_id, permission_overwrites: voiceOverwrites }, REASON)
      } catch (err) {
        if (discordErrorCode(err) !== MISSING_ACCESS) throw err
        // Locked out of our own channel (made before the bot gave itself Connect): try to delete
        // it, then make a fresh one below. If the delete is refused too, ask for a manual delete.
        const stale = voiceId
        voiceId = null
        await deleteChannel(stale, REASON).catch(async () => {
          await logError(db, 'team_voice_channel_stale', { team_id: teamId, channel_id: stale }, new Error(
            `Replaced the team voice channel "${channelNames.get(stale) ?? stale}" because the bot couldn't manage it. Delete the old one by hand in Discord.`,
          ))
        })
      }
    }
    if (!voiceId) {
      voiceId = (
        await createChannel(
          guildId,
          { name: voiceName, type: 2, parent_id: settings.team_category_id, permission_overwrites: voiceOverwrites },
          REASON,
        )
      ).id
    }
    if (voiceId !== team.discord_voice_channel_id) {
      await db.from('teams').update({ discord_voice_channel_id: voiceId }).eq('id', teamId)
    }
  } catch (err) {
    stats.errors++
    await logError(db, 'team_voice_channel', { team_id: teamId }, err)
  }
  stats.teams++

  if (opts.syncMembers !== false) {
    const { data: members } = await db.from('team_members').select('user_id').eq('team_id', teamId).is('left_at', null)
    const managed = await managedRoleIds(db, settings.roles)
    for (const m of members ?? []) {
      try {
        await syncUser(env, m.user_id, settings, stats, managed)
      } catch (err) {
        stats.errors++
        await logError(db, 'user_sync', { user_id: m.user_id, team_id: teamId }, err)
      }
    }
  }
}

// ---- Everything ----------------------------------------------------------------
export async function fullResync(env: SyncEnv): Promise<SyncStats> {
  const { db, guildId } = env
  const stats = emptyStats()
  const guildRoles = await getGuildRoles(guildId)
  const channels = await getGuildChannels(guildId)
  const settings = await ensureSettings(env, guildRoles, { channels })
  const channelNames = new Map(channels.map((c) => [c.id, c.name]))

  // Every team that is live, or that still has Discord ids to clean up.
  const { data: teams, error: teamsError } = await db
    .from('teams')
    .select('id, status, banned_at, discord_role_id, discord_voice_channel_id, season:seasons!inner(status)')
  if (teamsError) throw new Error(`full_resync read failed: ${teamsError.message}`)
  for (const t of teams ?? []) {
    // deno-lint-ignore no-explicit-any
    const live = t.status === 'approved' && !t.banned_at && ACTIVE.includes((t.season as any).status)
    if (!live && !t.discord_role_id && !t.discord_voice_channel_id) continue
    try {
      // No shared guildRoles here: moving a team role shifts other roles' positions, so each team
      // reads the current order.
      await syncTeam(env, t.id, settings, stats, { syncMembers: false, channelNames })
    } catch (err) {
      stats.errors++
      await logError(db, 'team_sync', { team_id: t.id }, err)
    }
  }

  const managed = await managedRoleIds(db, settings.roles)
  const { data: users } = await db.from('profiles').select('id').not('discord_id', 'is', null)
  for (const u of users ?? []) {
    try {
      await syncUser(env, u.id, settings, stats, managed)
    } catch (err) {
      stats.errors++
      await logError(db, 'user_sync', { user_id: u.id }, err)
    }
  }
  return stats
}
