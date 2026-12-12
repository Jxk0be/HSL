/**
 * #achievements: Epic and Legendary unlocks and every 10th level. Pure builders (tested in
 * unlock_messages_test.ts); I/O in unlock_flow.ts.
 */
import type { MessagePayload } from './discord.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { halEmbed } from './embeds.ts'

/** One notifications_outbox row of type player_unlocks. */
export interface UnlockRow {
  id: number
  attempts: number
  payload: { user_id: string; level: number | null; achievement_ids: string[] }
}
export interface PlayerUnlocks {
  userId: string
  rowIds: number[]
  achievementIds: string[]
  /** The highest 10th level reached, if any. */
  level: number | null
}

/** Everything waiting for one player becomes one post, in the order it was queued. */
export function groupUnlocks(rows: readonly UnlockRow[]): PlayerUnlocks[] {
  const byUser = new Map<string, PlayerUnlocks>()
  for (const { id, payload: p } of rows) {
    const g = byUser.get(p.user_id) ?? { userId: p.user_id, rowIds: [], achievementIds: [], level: null }
    byUser.set(p.user_id, g)
    g.rowIds.push(id)
    for (const a of p.achievement_ids ?? []) if (!g.achievementIds.includes(a)) g.achievementIds.push(a)
    if (p.level) g.level = Math.max(g.level ?? 0, p.level)
  }
  return [...byUser.values()]
}

export interface UnlockedMedal {
  name: string
  /** The challenge, in words. */
  description: string
  rarity: string
  imageUrl: string | null
}

const GOLD = 0xd5a945
/** Far more than one pass should ever bring; keeps the post inside Discord's limits. */
const MAX_LISTED = 8
const RARITY_ORDER = ['legendary', 'epic', 'rare', 'common']

/** Null when there's nothing left to say (taken back before the post went out). */
export function unlockMessage(
  player: { id: string; name: string },
  medals: readonly UnlockedMedal[],
  level: number | null,
  siteUrl: string,
  now = new Date(),
): MessagePayload | null {
  if (!medals.length && !level) return null
  const list = [...medals].sort((a, b) => RARITY_ORDER.indexOf(a.rarity) - RARITY_ORDER.indexOf(b.rarity))
  const name = escapeMarkdown(player.name)
  const title =
    list.length === 1 ? `${name} unlocked ${escapeMarkdown(list[0]!.name)}`
    : list.length ? `${name} unlocked ${list.length} achievements`
    : `${name} reached level ${level}`
  const lines = list
    .slice(0, MAX_LISTED)
    .map((m) => `**${escapeMarkdown(m.name)}** · ${m.rarity.charAt(0).toUpperCase()}${m.rarity.slice(1)}\n${escapeMarkdown(m.description)}`)
  if (list.length > MAX_LISTED) lines.push(`And ${list.length - MAX_LISTED} more.`)
  if (list.length && level) lines.push(`Also reached **level ${level}**.`)
  const url = `${siteUrl}/players/${player.id}/achievements`
  lines.push(`[See their achievements](${url})`)
  const image = list[0]?.imageUrl
  return {
    allowed_mentions: { parse: [] },
    embeds: [halEmbed({ title, url, description: lines.join('\n\n'), color: GOLD, ...(image ? { thumbnail: { url: image } } : {}) }, now)],
  }
}
