/**
 * #audit-log: every manual staff action (Admin, Staff, Caster), posted by the scheduler a few
 * minutes after it happens, using the public audit log's readable line. The bot's own ('system')
 * rows are left out. Pure builders here (tested in audit_feed_test.ts); I/O in runAuditFeed.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage, type Embed, type MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'

export interface AuditRow {
  id: number
  created_at: string
  actor_role: string | null
  action: string
  table_name: string
  summary: string | null
}

/** Discord allows 4096 characters per embed description; stay well under it. One embed per message. */
const DESC_MAX = 3800
const LINE_MAX = 600

/** Escapes Discord markdown so names like _x_ or **y** print as typed. */
export function escapeMarkdown(s: string): string {
  return s.replace(/([\\*_~`|>#[\]()-])/g, '\\$1').replace(/@/g, '@\u200b')
}

export function auditLine(r: AuditRow): string {
  const unix = Math.floor(new Date(r.created_at).getTime() / 1000)
  const text = escapeMarkdown(r.summary?.trim() || `${r.action} on ${r.table_name}`)
  const short = text.length > LINE_MAX ? `${text.slice(0, LINE_MAX - 1)}…` : text
  return `<t:${unix}:f> ${short}`
}

/**
 * Lines grouped into messages, oldest first. Each message carries the id of its newest row so the
 * caller can move the cursor after every message that went through.
 */
export function auditFeedMessages(rows: AuditRow[], siteUrl: string, now = new Date()): { lastId: number; count: number; payload: MessagePayload }[] {
  const out: { lastId: number; count: number; payload: MessagePayload }[] = []
  let lines: string[] = []
  let size = 0
  let lastId = 0
  const flush = () => {
    if (!lines.length) return
    const embed: Embed = halEmbed({ title: 'Staff actions', url: `${siteUrl}/audit-log`, description: lines.join('\n') }, now)
    out.push({ lastId, count: lines.length, payload: { allowed_mentions: { parse: [] }, embeds: [embed] } })
    lines = []
    size = 0
  }
  for (const r of [...rows].sort((a, b) => a.id - b.id)) {
    const line = auditLine(r)
    if (size + line.length + 1 > DESC_MAX) flush()
    lines.push(line)
    size += line.length + 1
    lastId = r.id
  }
  flush()
  return out
}

/** One scheduler pass: post what's new since the cursor. Returns how many rows were posted. */
export async function runAuditFeed(db: SupabaseClient, channelId: string | null, siteUrl: string): Promise<number> {
  if (!channelId) return 0
  const { data, error } = await db.rpc('audit_feed_pending', { p_limit: 50 })
  if (error) throw error
  const rows = (data ?? []) as AuditRow[]
  let posted = 0
  for (const m of auditFeedMessages(rows, siteUrl)) {
    await sendMessage(channelId, m.payload)
    const { error: advErr } = await db.rpc('audit_feed_advance', { p_last_id: m.lastId })
    if (advErr) throw advErr
    posted += m.count
  }
  return posted
}
