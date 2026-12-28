/**
 * Pure planning functions for Discord sync: which roles a member should have, and team channel
 * names and permissions. No I/O, so they are unit-tested directly.
 */
import { perms, PERMISSIONS, type PermissionOverwrite } from '../_shared/discord.ts'

export interface FixedRoles {
  captain: string
  free_agent: string
  /** "HSL Admin": owner rows only. */
  admin: string
  /** "HSL Staff": owner and admin rows; used for staff channel access and staff pings. */
  staff: string
  caster: string
  /** "Integrity Director": staff_roles 'integrity' rows (the #integrity channel). */
  integrity: string
  player: string
}

export interface DiscordSettings {
  roles: FixedRoles
  team_category_id: string
}

export interface UserState {
  /** The team role of the player's active, approved team this season. */
  teamRoleId: string | null
  /** That team's division role; null in a season with one division. */
  divisionRoleId?: string | null
  /** Champion roles of ended seasons: kept whatever team they're on now. */
  championRoleIds?: string[]
  isCaptain: boolean
  isFreeAgent: boolean
  profileComplete: boolean
  banned: boolean
  staffRoles: string[]
}

/** Roles a member should have, given the database. */
export function desiredRoles(state: UserState, fixed: FixedRoles): Set<string> {
  const want = new Set<string>(state.championRoleIds)
  if (state.teamRoleId) {
    want.add(state.teamRoleId)
    want.add(fixed.player)
    if (state.isCaptain) want.add(fixed.captain)
    if (state.divisionRoleId) want.add(state.divisionRoleId)
  } else if (state.isFreeAgent && state.profileComplete && !state.banned) {
    want.add(fixed.free_agent)
  }
  // Labels: owner = Admin, admin = Staff. Admins also get the Staff role, which is the one that
  // opens staff channels and gets pinged.
  if (state.staffRoles.includes('owner')) want.add(fixed.admin)
  if (state.staffRoles.includes('owner') || state.staffRoles.includes('admin')) want.add(fixed.staff)
  if (state.staffRoles.includes('caster')) want.add(fixed.caster)
  if (state.staffRoles.includes('integrity')) want.add(fixed.integrity)
  return want
}

/**
 * Role changes for a member. Only roles HSL manages are ever removed; anything else a member has
 * (Nitro booster, community roles) is left alone.
 */
export function roleDiff(
  current: string[],
  desired: Set<string>,
  managed: Set<string>,
): { add: string[]; remove: string[] } {
  const have = new Set(current)
  return {
    add: [...desired].filter((r) => !have.has(r)),
    remove: current.filter((r) => managed.has(r) && !desired.has(r)),
  }
}

/**
 * Mathematical sans-serif bold letters and digits. Discord lowercases ASCII in text channel names
 * but leaves these alone, so team tags and names keep their capitals.
 */
export function boldText(s: string): string {
  return Array.from(s, (ch) => {
    const c = ch.codePointAt(0) ?? 0
    if (c >= 65 && c <= 90) return String.fromCodePoint(0x1d5d4 + c - 65) // A-Z
    if (c >= 97 && c <= 122) return String.fromCodePoint(0x1d5ee + c - 97) // a-z
    if (c >= 48 && c <= 57) return String.fromCodePoint(0x1d7ec + c - 48) // 0-9
    return ch
  }).join('')
}

/** ASCII letters, digits and single dashes (accents dropped, case kept). */
function slug(s: string): string {
  return s
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[^A-Za-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
}

/**
 * Team channel name, e.g. "【𝘁𝗩】𝗧𝗲𝗮𝗺-𝗩𝗲𝗰𝘁𝗼𝗿𝗶𝘇𝗲". Discord strips ASCII [ ] and turns spaces into
 * dashes, but keeps the 【】 brackets and the bold letters. Bold letters are two UTF-16 units each,
 * so the name is capped well under Discord's 100-character limit.
 */
export function teamChannelName(tag: string, name: string): string {
  const t = slug(tag)
  const n = Array.from(slug(name)).slice(0, 40).join('')
  if (!t && !n) return 'team'
  return `${t ? `【${boldText(t)}】` : ''}${boldText(n || 'team')}`
}

/**
 * Private team channel: hidden from everyone except the team, HSL Staff and the bot.
 * The bot's overwrite only lets it see and post: its server-wide Manage Channels already covers
 * editing and deleting. Discord rejects overwrites that grant Manage Channels/Manage Permissions
 * unless the bot is an Administrator, so they must not be included.
 */
export function teamChannelOverwrites(opts: {
  guildId: string
  teamRoleId: string
  staffRoleId: string
  botUserId: string
}): PermissionOverwrite[] {
  const member = perms(
    PERMISSIONS.VIEW_CHANNEL,
    PERMISSIONS.SEND_MESSAGES,
    PERMISSIONS.READ_MESSAGE_HISTORY,
    PERMISSIONS.ATTACH_FILES,
    PERMISSIONS.EMBED_LINKS,
  )
  return [
    { id: opts.guildId, type: 0, deny: perms(PERMISSIONS.VIEW_CHANNEL) }, // @everyone
    { id: opts.teamRoleId, type: 0, allow: member },
    { id: opts.staffRoleId, type: 0, allow: member },
    { id: opts.botUserId, type: 1, allow: member },
  ]
}

/**
 * Voice channel name, e.g. "🔊 【tV】 Team Vectorize". Voice channels keep spaces and capitals, so
 * plain text reads better than the bold letters used for the text channel.
 */
export function teamVoiceChannelName(tag: string, name: string): string {
  const t = tag.trim()
  const n = name.trim()
  return `🔊 ${t ? `【${t}】 ` : ''}${n || 'Team'}`.slice(0, 100)
}

/**
 * Private team voice channel: same people as the text channel. The team and staff can join,
 * talk, stream and use voice activity. These are all default @everyone permissions, so the bot
 * already holds them and Discord accepts the overwrite. The bot needs View Channel and Connect:
 * Discord answers Missing Access (50001) to any edit of a voice channel the bot can see but not
 * connect to, and @everyone is denied Connect here.
 */
export function teamVoiceOverwrites(opts: {
  guildId: string
  teamRoleId: string
  staffRoleId: string
  botUserId: string
}): PermissionOverwrite[] {
  const member = perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.CONNECT, PERMISSIONS.SPEAK, PERMISSIONS.STREAM, PERMISSIONS.USE_VAD)
  return [
    { id: opts.guildId, type: 0, deny: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.CONNECT) }, // @everyone
    { id: opts.teamRoleId, type: 0, allow: member },
    { id: opts.staffRoleId, type: 0, allow: member },
    { id: opts.botUserId, type: 1, allow: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.CONNECT) },
  ]
}

export interface RolePosition {
  id: string
  position: number
}

/**
 * Team roles belong between Player and Captain. Returns the role position changes needed to put
 * `roleId` directly above Player, or [] if it already sits between the two (so resyncs don't
 * reshuffle teams). Discord creates new roles at the bottom; @everyone (position 0) never moves.
 */
export function teamRolePlacement(roles: RolePosition[], roleId: string, playerId: string, captainId: string): RolePosition[] {
  const pos = (id: string) => roles.find((r) => r.id === id)?.position
  const role = pos(roleId)
  const player = pos(playerId)
  const captain = pos(captainId)
  if (role === undefined || player === undefined || captain === undefined) return []
  if (role > player && role < captain) return []
  return placeAbove(roles, roleId, playerId)
}

/** The position changes that put `roleId` directly above `anchorId`. */
function placeAbove(roles: RolePosition[], roleId: string, anchorId: string): RolePosition[] {
  // Discord orders by position, then by id for ties.
  const ordered = roles
    .filter((r) => r.position > 0 && r.id !== roleId)
    .sort((a, b) => a.position - b.position || (BigInt(a.id) < BigInt(b.id) ? -1 : 1))
  const at = ordered.findIndex((r) => r.id === anchorId)
  ordered.splice(at + 1, 0, { id: roleId, position: 0 })
  return ordered
    .map((r, i) => ({ id: r.id, position: i + 1 }))
    .filter((r) => r.position !== roles.find((o) => o.id === r.id)?.position)
}

/**
 * Champion roles sit right above Captain, the newest on top. Moves one that is still below Captain (new roles
 * start at the bottom); one already above it stays where it is, so an Admin can drag it higher.
 */
export function championRolePlacement(roles: RolePosition[], roleId: string, captainId: string, championIds: ReadonlySet<string>): RolePosition[] {
  const role = roles.find((r) => r.id === roleId)
  const captain = roles.find((r) => r.id === captainId)
  if (!role || !captain || role.position > captain.position) return []
  let anchor = captain
  for (const r of roles.filter((r) => r.position > captain.position).sort((a, b) => a.position - b.position)) {
    if (!championIds.has(r.id)) break
    anchor = r
  }
  return placeAbove(roles, roleId, anchor.id)
}

/** "Season 1 Champ", or "Season 2 Ascension Champ" when each division has one. The league's name is left out. */
export function championRoleName(season: string, division: string | null): string {
  const short = (s: string) => s.replace(/^\s*(HSL|Hell Sent League)\b[\s:–-]*/i, '').trim()
  return `${[short(season), short(division ?? '')].filter(Boolean).join(' ')} Champ`.trim().slice(0, 100)
}

/** Flat gold, and the gradient used where the server has it. Only set when a role is made. */
export const CHAMPION_COLOR = 0xe3b341
export const CHAMPION_GRADIENT = { primary_color: 0xffe08a, secondary_color: 0xd08f1c, tertiary_color: null }

/**
 * The role to use for a fixed role name when several exist: the oldest (smallest snowflake id).
 * Syncs that run at the same moment can each create the role before any of them saves its id;
 * every one of them then settles on the same, oldest copy and deletes the one it made.
 */
export function oldestRoleNamed<T extends { id: string; name: string }>(roles: readonly T[], name: string): T | undefined {
  const n = name.toLowerCase()
  return roles
    .filter((r) => r.name.toLowerCase() === n)
    .sort((a, b) => (BigInt(a.id) < BigInt(b.id) ? -1 : BigInt(a.id) > BigInt(b.id) ? 1 : 0))[0]
}

/** Fixed role names and colors (created on first full_resync if missing). */
export const FIXED_ROLE_SPECS: Record<keyof FixedRoles, { name: string; color: number }> = {
  admin: { name: 'HSL Admin', color: 0xd5a945 },
  staff: { name: 'HSL Staff', color: 0xd91f2b },
  caster: { name: 'HSL Caster', color: 0x8fb8ff },
  integrity: { name: 'Integrity Director', color: 0x9b7bd4 },
  captain: { name: 'Captain', color: 0xffd23f },
  player: { name: 'Player', color: 0x9b978d },
  free_agent: { name: 'Free Agent', color: 0x4fb07c },
}

export interface DivisionRow {
  id: string
  season_id: string
  name: string
  tier: number
  discord_role_id: string | null
}

/**
 * Which division roles should exist: one per division of a running season that has 2+ divisions.
 * Everything else that still has a role loses it (season over, or only one division left).
 */
export function divisionRolePlan<T extends DivisionRow>(divisions: readonly T[], runningSeasons: ReadonlySet<string>): { keep: T[]; drop: T[] } {
  const count = new Map<string, number>()
  for (const d of divisions) count.set(d.season_id, (count.get(d.season_id) ?? 0) + 1)
  const wanted = (d: T) => runningSeasons.has(d.season_id) && (count.get(d.season_id) ?? 0) > 1
  return { keep: divisions.filter(wanted), drop: divisions.filter((d) => !wanted(d) && d.discord_role_id) }
}

/** By tier (1 = top). Only set when the role is made, so a color changed in Discord stays. */
export const divisionRoleColor = (tier: number) => [0xe8743b, 0x4f9fd1][tier - 1] ?? 0x8a8f98

/** A team role's color until the team picks one on the site. */
export const TEAM_ROLE_COLOR = 0xc99400

/** teams.role_color ('#rrggbb') as Discord's number; null when the team never picked one. */
export const teamRoleColor = (color: string | null): number | null =>
  color && /^#[0-9a-f]{6}$/i.test(color) ? parseInt(color.slice(1), 16) : null

/**
 * What to change on a team's existing role, or null. Without a picked color the role's color is left alone,
 * so one set by hand in Discord stays.
 */
export function teamRolePatch(
  role: { name: string; color: number },
  team: { name: string; role_color: string | null },
): { name?: string; color?: number } | null {
  const color = teamRoleColor(team.role_color)
  const patch = {
    ...(role.name !== team.name ? { name: team.name } : {}),
    ...(color !== null && role.color !== color ? { color } : {}),
  }
  return Object.keys(patch).length ? patch : null
}
export const TEAM_CATEGORY_NAME = 'Team Channels'
