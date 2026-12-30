/**
 * The "HSL 8s" Discord role: pinged to get a lobby going, instead of @everyone. Everyone who played
 * a confirmed 8s match gets it, and Staff can hand it to anyone else in Discord.
 *
 * The bot only ever ADDS this role. Its id is kept out of the `discord` setting on purpose: every
 * role in there is "managed", and the role sync takes managed roles off people it doesn't expect.
 *
 * To let someone opt out (Staff take the role off in Discord), a normal pass only looks at matches
 * settled in the last hour. Everyone who ever played is covered when the role is new, and on a
 * full resync.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  addMemberRole,
  createRole,
  deleteRole,
  discordErrorCode,
  discordRequest,
  getGuildRoles,
  oldestRoleNamed,
  UNKNOWN_MEMBER,
} from './discord.ts'

/** Not mentionable by everyone: people with "Mention @everyone, @here, and All Roles" can still ping it. */
export const EIGHTS_ROLE = { name: 'HSL 8s', color: 0xe08a3c, mentionable: false, hoist: false, permissions: '0' }
const SETTING = 'discord_eights_role'
const REASON = 'HSL 8s role'
const RECENT_MS = 60 * 60_000
const PAGE = 1000

interface Member {
  user: { id: string }
  roles: string[]
}

/** Pure: members of the server who played and don't have the role yet. */
export function missingEightsRole(members: readonly Member[], played: ReadonlySet<string>, roleId: string): string[] {
  return members.filter((m) => played.has(m.user.id) && !m.roles.includes(roleId)).map((m) => m.user.id)
}

/** Discord ids of everyone in a confirmed 8s match, or only in those settled since `since`. */
async function playedEights(db: SupabaseClient, since: string | null): Promise<Set<string>> {
  const ids = new Set<string>()
  for (let from = 0; ; from += PAGE) {
    let query = db
      .from('eights_players')
      .select('match_id, user_id, match:eights_matches!inner(status, resolved_at), profile:profiles!inner(discord_id)')
      .eq('match.status', 'confirmed')
    if (since) query = query.gte('match.resolved_at', since)
    const { data, error } = await query.order('match_id').order('user_id').range(from, from + PAGE - 1)
    if (error) throw new Error(`8s players read failed: ${error.message}`)
    // deno-lint-ignore no-explicit-any
    for (const row of (data ?? []) as any[]) if (row.profile?.discord_id) ids.add(row.profile.discord_id)
    if ((data ?? []).length < PAGE) return ids
  }
}

/** The role's id: the saved one, else one already named "HSL 8s", else a new one. */
async function ensureRole(guildId: string, savedId: string | null): Promise<string> {
  const roles = await getGuildRoles(guildId)
  const existing = roles.find((r) => r.id === savedId) ?? oldestRoleNamed(roles, EIGHTS_ROLE.name)
  if (existing) return existing.id
  // Two runs can create it at once: both keep the oldest copy (same as the fixed roles).
  const created = await createRole(guildId, EIGHTS_ROLE, REASON)
  const keep = oldestRoleNamed(await getGuildRoles(guildId), EIGHTS_ROLE.name) ?? created
  if (keep.id !== created.id) await deleteRole(guildId, created.id, `${REASON}: duplicate`).catch(() => {})
  return keep.id
}

/** Gives the role to players who are missing it; `everyone` skips the last-hour limit. Returns how many got it. */
export async function runEightsRole(db: SupabaseClient, guildId: string, opts: { everyone?: boolean } = {}): Promise<number> {
  const { data, error } = await db.from('app_settings').select('value').eq('key', SETTING).maybeSingle()
  if (error) throw new Error(`8s role setting read failed: ${error.message}`)
  const savedId = ((data?.value as { role_id?: string } | null)?.role_id ?? null) as string | null

  let played: Set<string> | null = null
  if (savedId && !opts.everyone) {
    played = await playedEights(db, new Date(Date.now() - RECENT_MS).toISOString())
    if (!played.size) return 0 // the usual pass: one small read, no Discord calls
  }

  const roleId = await ensureRole(guildId, savedId)
  const isNew = roleId !== savedId
  if (!played || isNew) played = await playedEights(db, null)

  let given = 0
  for (let after = '0'; ; ) {
    const page = await discordRequest<Member[]>('GET', `/guilds/${guildId}/members?limit=${PAGE}&after=${after}`)
    for (const id of missingEightsRole(page, played, roleId)) {
      try {
        await addMemberRole(guildId, id, roleId, REASON)
        given++
      } catch (err) {
        if (discordErrorCode(err) !== UNKNOWN_MEMBER) throw err // left the server a moment ago
      }
    }
    if (page.length < PAGE) break
    after = page[page.length - 1]!.user.id
  }

  // Saved last: if giving it to everyone stopped part way, the next pass carries on.
  if (isNew) {
    const { error: saveError } = await db.from('app_settings').upsert({ key: SETTING, value: { role_id: roleId } })
    if (saveError) throw new Error(`8s role setting save failed: ${saveError.message}`)
  }
  return given
}
