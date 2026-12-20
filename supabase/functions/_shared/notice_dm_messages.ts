/**
 * The DM that bundles a person's new site notifications (replies, mentions of them, team application and playoff news).
 * Pure: notice_dm_flow.ts does the I/O.
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'

export interface DmNotice {
  id: string
  kind: string
  title: string
  body: string | null
  link: string | null
  event_at: string | null
  created_at: string
}

/** Lines shown before "and N more". */
export const DM_MAX_LINES = 8
const BODY_MAX = 120

const clip = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1).trimEnd() + '…' : s)
const oneLine = (s: string) => s.replace(/\s+/g, ' ').trim()

/** "2 replies, a mention and playoff news". */
export function dmSummary(notices: readonly Pick<DmNotice, 'kind'>[]): string {
  const replies = notices.filter((n) => n.kind === 'comment_reply').length
  const mentions = notices.filter((n) => n.kind === 'comment_mention').length
  const applications = notices.filter((n) => n.kind === 'team_application').length
  const playoffs = notices.length - replies - mentions - applications
  const parts: string[] = []
  if (replies) parts.push(replies === 1 ? 'a reply' : `${replies} replies`)
  if (mentions) parts.push(mentions === 1 ? 'a mention' : `${mentions} mentions`)
  if (applications) parts.push('news on your team application')
  if (playoffs) parts.push('playoff news')
  if (parts.length <= 1) return parts[0] ?? 'news'
  return parts.slice(0, -1).join(', ') + ' and ' + parts[parts.length - 1]
}

/** A notice's text under its title: the snippet, the time it's about, the link. */
function details(n: DmNotice, siteUrl: string): string[] {
  const out: string[] = []
  if (n.body) out.push(escapeMarkdown(clip(oneLine(n.body), BODY_MAX)))
  if (n.event_at) out.push(`<t:${Math.floor(Date.parse(n.event_at) / 1000)}:f>`)
  if (n.link) out.push(`[Open on the site](${siteUrl}${n.link})`)
  return out
}

export function noticeDm(notices: readonly DmNotice[], siteUrl: string): MessagePayload | null {
  const only = notices.length === 1 ? notices[0]! : null
  let description: string
  if (only) {
    description = details(only, siteUrl).join('\n') || `[Open on the site](${siteUrl}/dashboard)`
  } else if (notices.length) {
    const blocks = notices.slice(0, DM_MAX_LINES).map((n) => [`**${escapeMarkdown(oneLine(n.title))}**`, ...details(n, siteUrl)].join('\n'))
    const more = notices.length - DM_MAX_LINES
    if (more > 0) blocks.push(`…and ${more} more: [see them all](${siteUrl}/dashboard)`)
    description = blocks.join('\n\n')
  } else {
    return null
  }
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: only ? clip(oneLine(only.title), 256) : `HSL: ${dmSummary(notices)}`,
        ...(only?.link ? { url: `${siteUrl}${only.link}` } : {}),
        description,
        fields: [{ name: '\u200b', value: `Don't want these DMs? [Turn them off on My Profile](${siteUrl}/profile).`, inline: false }],
      }),
    ],
  }
}
