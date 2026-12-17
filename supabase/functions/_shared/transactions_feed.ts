/**
 * #transactions: roster moves on approved teams (approvals, signings, departures, captain changes,
 * new managers), posted by the scheduler within a pass of happening. Rows come from
 * public.team_transactions (triggers); transactions_feed_claim stamps them before sending and
 * transactions_feed_release puts them back if Discord refuses. Pure builders here (tested in
 * transactions_feed_test.ts); I/O in runTransactionsFeed. No pings: mentions only show names.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage, type Embed, type MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'

export interface TransactionRow {
  id: number
  kind: 'approved' | 'joined' | 'manager' | 'left' | 'released' | 'captain' | 'departed'
  created_at: string
  season_name: string
  team_id: string
  team_name: string
  team_tag: string
  team_logo_url: string | null
  user_id: string | null
  user_name: string | null
  user_discord_id: string | null
  prev_user_name: string | null
  prev_discord_id: string | null
  role: string | null
  by_staff: boolean
  roster: { name: string; discord_id: string | null; role: string; captain: boolean }[] | null
}

/** Discord allows 10 embeds per message. */
const EMBEDS_PER_MESSAGE = 10

export function personText(name: string | null, discordId: string | null): string {
  const shown = `**${escapeMarkdown(name ?? 'A player')}**`
  return discordId ? `${shown} (<@${discordId}>)` : shown
}

const TITLES: Record<TransactionRow['kind'], string> = {
  approved: 'Team approved',
  joined: 'Signing',
  manager: 'New manager',
  left: 'Departure',
  released: 'Release',
  captain: 'New captain',
  departed: 'Departure',
}

const ROLE_ORDER = (r: { role: string; captain: boolean }) => (r.captain ? 0 : r.role === 'starter' ? 1 : r.role === 'sub' ? 2 : 3)

export function transactionEmbed(t: TransactionRow, siteUrl: string, now = new Date()): Embed {
  const team = `**${escapeMarkdown(t.team_name)} [${escapeMarkdown(t.team_tag)}]**`
  const who = personText(t.user_name, t.user_discord_id)
  let description: string
  switch (t.kind) {
    case 'approved':
      description = `${team} is approved for ${escapeMarkdown(t.season_name)}.`
      break
    case 'joined':
      description = `${who} joined ${team}${t.role === 'sub' ? ' as a sub' : t.role === 'starter' ? ' as a starter' : ''}.`
      break
    case 'manager':
      description = `${who} is now the manager of ${team}.`
      break
    case 'left':
      description = `${who} left ${team}.`
      break
    case 'released':
      description = t.by_staff ? `League Staff took ${who} off ${team}.` : `${team} released ${who}.`
      break
    case 'captain':
      description = `${who} is the new captain of ${team}${t.prev_user_name ? ` (was ${personText(t.prev_user_name, t.prev_discord_id)})` : ''}.`
      break
    case 'departed':
      description = `${who} is no longer on ${team}.`
      break
  }
  const fields: Embed['fields'] = []
  if (t.kind === 'approved' && t.roster?.length) {
    const lines = [...t.roster]
      .sort((a, b) => ROLE_ORDER(a) - ROLE_ORDER(b))
      .map((r) => {
        const tag = r.captain ? 'Captain' : r.role === 'manager' ? 'Manager' : r.role === 'sub' ? 'Sub' : 'Starter'
        return `${personText(r.name, r.discord_id)} · ${tag}`
      })
    fields.push({ name: 'Roster', value: lines.join('\n').slice(0, 1024) })
  }
  const arrival = t.kind === 'approved' || t.kind === 'joined' || t.kind === 'manager' || t.kind === 'captain'
  return halEmbed(
    {
      title: `${TITLES[t.kind]} · ${t.team_tag}`,
      url: `${siteUrl}/teams/${t.team_id}`,
      description,
      color: arrival ? HAL_WIN : HAL_LOSS,
      thumbnail: t.team_logo_url?.startsWith('https://') ? { url: t.team_logo_url } : undefined,
      fields: fields.length ? fields : undefined,
    },
    new Date(t.created_at || now),
  )
}

/** Oldest first, up to 10 embeds per message; each message lists the ids it carries. */
export function transactionMessages(rows: TransactionRow[], siteUrl: string): { ids: number[]; payload: MessagePayload }[] {
  const sorted = [...rows].sort((a, b) => a.id - b.id)
  const out: { ids: number[]; payload: MessagePayload }[] = []
  for (let i = 0; i < sorted.length; i += EMBEDS_PER_MESSAGE) {
    const chunk = sorted.slice(i, i + EMBEDS_PER_MESSAGE)
    out.push({
      ids: chunk.map((r) => r.id),
      payload: { allowed_mentions: { parse: [] }, embeds: chunk.map((r) => transactionEmbed(r, siteUrl)) },
    })
  }
  return out
}

/** One scheduler pass. No channel = nothing is claimed (rows older than a day are dropped later). */
export async function runTransactionsFeed(db: SupabaseClient, channelId: string | null, siteUrl: string): Promise<number> {
  if (!channelId) return 0
  const { data, error } = await db.rpc('transactions_feed_claim', { p_limit: 30 })
  if (error) throw error
  const rows = (data ?? []) as TransactionRow[]
  let posted = 0
  const messages = transactionMessages(rows, siteUrl)
  for (let i = 0; i < messages.length; i++) {
    const m = messages[i]!
    try {
      await sendMessage(channelId, m.payload)
      posted += m.ids.length
    } catch (err) {
      const left = messages.slice(i).flatMap((x) => x.ids)
      await db.rpc('transactions_feed_release', { p_ids: left })
      throw err
    }
  }
  return posted
}
