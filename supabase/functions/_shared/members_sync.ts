/**
 * Server members cache (public.server_members): pages through GET /guilds/{guild}/members and
 * upserts everyone (bots skipped), so casters can enter stats for people who never signed in.
 * Run by discord-scheduler at most once an hour and by discord-sync's `refresh_members`
 * (Admin, Staff or Caster). Needs the Server Members Intent.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { avatarUrlFor, discordRequest, type DiscordUserProfile } from './discord.ts'

interface ListedMember {
  user: DiscordUserProfile & { bot?: boolean }
  nick?: string | null
}

export interface MemberRow {
  id: string
  username: string
  display_name: string
  avatar_url: string
}

const PAGE = 1000
export const MEMBERS_SYNC_EVERY_MS = 60 * 60 * 1000

/** Pure: one page of Discord members → rows for server_members_upsert (bots skipped). */
export function memberRows(page: ListedMember[]): MemberRow[] {
  return page
    .filter((m) => !m.user.bot)
    .map((m) => ({
      id: m.user.id,
      username: m.user.username,
      display_name: m.nick || m.user.global_name || m.user.username,
      avatar_url: avatarUrlFor(m.user),
    }))
}

/** Pure: whether the hourly sync is due. */
export function membersSyncDue(lastSync: string | null, now: number): boolean {
  return !lastSync || now - Date.parse(lastSync) >= MEMBERS_SYNC_EVERY_MS
}

/** Full listing; marks people not seen as out of the server. Returns how many members were seen. */
export async function syncServerMembers(db: SupabaseClient, guildId: string): Promise<number> {
  // A minute of slack so a database clock slightly behind ours never marks fresh rows as gone.
  const started = new Date(Date.now() - 60_000).toISOString()
  let after = '0'
  let total = 0
  for (;;) {
    const page = await discordRequest<ListedMember[]>('GET', `/guilds/${guildId}/members?limit=${PAGE}&after=${after}`)
    const last = page.length < PAGE
    const { data, error } = await db.rpc('server_members_upsert', { p_members: memberRows(page), p_complete: last, p_started: started })
    if (error) throw new Error(`server_members_upsert: ${error.message}`)
    total += Number(data ?? 0)
    if (last || !page.length) break
    after = page[page.length - 1]!.user.id
  }
  return total
}
