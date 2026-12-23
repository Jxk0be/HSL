/**
 * Rule changes in #announcements with @everyone (rules 14.1-14.2). The site publishes its rulebook's
 * "Recent changes" as /rule-changes.json at build time (apps/web/src/lib/ruleChanges.ts), so a change
 * is announced once the site shows it. rule_updates_claim marks entries before posting and
 * rule_updates_release puts them back if Discord refuses. Everything new at once is one post and one
 * ping. Builders are pure (rule_updates_test.ts); I/O in runRuleUpdates.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { withAdminPing } from './admin_alerts.ts'
import { withEveryone } from './announcements.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { sendMessage, type MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'

export interface RuleChange {
  id: string
  date: string
  text: string
}
export interface RuleFile {
  hash: string
  changes: RuleChange[]
  /** The #rules summary, one message each (rules_summary.ts); empty in a build from before it existed. */
  summary: { title: string; body: string }[]
}

/** Discord's limit is 4096; the rest is one click away on the site. */
const DESCRIPTION_MAX = 3800
export const RULE_RE = /(?<![\w.#/[])(\d{1,2}\.\d{1,2})(?!\w|\.\d|\])/g

/** The site's file, or null when this isn't it (a site build from before the file existed). */
export function parseRuleFile(body: unknown): RuleFile | null {
  const f = body as Partial<RuleFile> | null
  if (!f || typeof f.hash !== 'string' || !Array.isArray(f.changes)) return null
  const ok = f.changes.every((c) => c && typeof c.id === 'string' && typeof c.date === 'string' && typeof c.text === 'string')
  const summary = Array.isArray(f.summary) && f.summary.every((s) => s && typeof s.title === 'string' && typeof s.body === 'string') ? f.summary : []
  return ok ? { hash: f.hash, changes: f.changes, summary } : null
}

/** The live site's /rule-changes.json. Null when there's nothing to read: localhost, or a build without the file. */
export async function loadRuleFile(siteUrl: string): Promise<RuleFile | null> {
  if (!siteUrl.startsWith('https://')) return null
  const res = await fetch(`${siteUrl}/rule-changes.json`, { headers: { 'Cache-Control': 'no-cache' }, signal: AbortSignal.timeout(8000) })
  // Unknown paths answer with the site's own HTML page.
  if (!res.ok || !res.headers.get('content-type')?.includes('json')) {
    await res.body?.cancel()
    if (!res.ok) throw new Error(`rule-changes.json: HTTP ${res.status}`)
    return null
  }
  const file = parseRuleFile(await res.json())
  if (!file) throw new Error('rule-changes.json has an unexpected shape')
  return file
}

/** One post for every new change, newest first, each rule number linked. */
export function ruleUpdateMessage(changes: RuleChange[], siteUrl: string, now = new Date()): MessagePayload {
  const lines = changes.map((c) => `• ${escapeMarkdown(c.text).replace(RULE_RE, `[$1](${siteUrl}/rules#$1)`)}`)
  const shown: string[] = []
  let length = 0
  for (const line of lines) {
    if (length + line.length + 2 > DESCRIPTION_MAX) break
    shown.push(line)
    length += line.length + 2
  }
  const more = lines.length - shown.length
  if (more) shown.push(`…and ${more} more on the site.`)
  return withEveryone({
    embeds: [
      halEmbed(
        {
          title: 'The rules have been updated',
          url: `${siteUrl}/rules`,
          description: [...shown, `**[Read the full rulebook](${siteUrl}/rules)**`].join('\n\n'),
        },
        now,
      ),
    ],
  })
}

/** For Staff: a rule changed but nothing says so, so nobody was told. */
export function unlistedChangeMessage(staffRole: string | null, siteUrl: string, now = new Date()): MessagePayload {
  return withAdminPing(
    {
      embeds: [
        halEmbed(
          {
            title: 'A rule changed without an announcement',
            url: `${siteUrl}/rules`,
            description:
              'The rule text on the site changed, but the rulebook has no new "Recent changes" entry, so @everyone wasn\'t pinged. If it was only a typo, ignore this. If a rule really changed, add an entry and it will be announced.',
          },
          now,
        ),
      ],
    },
    staffRole,
  )
}

export async function runRuleUpdates(
  db: SupabaseClient,
  channels: { rule_updates: string | null; announcements: string | null; admin: string | null },
  staffRole: string | null,
  siteUrl: string,
): Promise<number> {
  // Without a channel nothing may be marked as announced.
  const channel = channels.rule_updates ?? channels.announcements
  if (!channel) return 0
  const file = await loadRuleFile(siteUrl)
  if (!file) return 0

  const { data, error } = await db.rpc('rule_updates_claim', { p_ids: file.changes.map((c) => c.id), p_hash: file.hash })
  if (error) throw error
  const claimed = data as { new: string[]; text_changed: boolean }
  const fresh = file.changes.filter((c) => claimed.new.includes(c.id))
  if (fresh.length) {
    try {
      await sendMessage(channel, ruleUpdateMessage(fresh, siteUrl))
    } catch (err) {
      const { error: releaseError } = await db.rpc('rule_updates_release', { p_ids: claimed.new })
      if (releaseError) console.error('rule_updates_release', releaseError.message)
      throw err
    }
    return fresh.length
  }
  if (claimed.text_changed && channels.admin) await sendMessage(channels.admin, unlistedChangeMessage(staffRole, siteUrl))
  return 0
}
