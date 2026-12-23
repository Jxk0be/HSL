/**
 * #rules: the server rules and the short version of the rulebook, one message per heading of
 * rules/discord-summary.md, which the site build publishes in /rule-changes.json. The messages are live
 * boards ("rules:1", ...), so a change edits them in place and nobody is pinged (the @everyone post about a
 * rule change is rule_updates.ts). Nothing happens until the #rules channel is set in Admin -> Discord.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { reconcile } from './board_sync.ts'
import type { MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { loadRuleFile, RULE_RE } from './rule_updates.ts'

/** Discord's limit for an embed's text. */
const MAX = 4096

/** Rule numbers link to the rule, as long as that fits. */
export function summaryMessage(part: { title: string; body: string }, siteUrl: string, now = new Date()): MessagePayload {
  const text = part.body.replaceAll('{site}', siteUrl)
  // Only inside parentheses: elsewhere "2.5 sec" is a setting, not a rule.
  const linked = text.replace(/\([^()]*\)/g, (group) => group.replace(RULE_RE, `[$1](${siteUrl}/rules#$1)`))
  return {
    allowed_mentions: { parse: [] },
    embeds: [halEmbed({ title: part.title, url: `${siteUrl}/rules`, description: linked.length <= MAX ? linked : text.slice(0, MAX) }, now)],
  }
}

/** Posts or edits what changed. Returns how many messages did. */
export async function runRulesSummary(db: SupabaseClient, channelId: string | null, siteUrl: string): Promise<number> {
  if (!channelId) return 0
  const file = await loadRuleFile(siteUrl)
  // An empty summary is a build that doesn't have one, never a reason to take the rules down.
  if (!file?.summary.length) return 0
  return await reconcile(db, 'rules', file.summary.map((part, i) => ({ key: `rules:${i + 1}`, channelId, payload: summaryMessage(part, siteUrl) })))
}
