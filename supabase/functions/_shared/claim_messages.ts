/**
 * Season 1 account claims (imported players). Pure builders, tested in claim_messages_test.ts.
 *   - #admin-only alert when a player claims an imported row (pings HSL Staff via withAdminPing);
 *     edited to the outcome once the claim is approved, denied or canceled
 *   - DM to the player with the decision
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }

export type ClaimStatus = 'pending' | 'approved' | 'denied' | 'cancelled'

export interface ClaimInfo {
  id: string
  status: ClaimStatus
  note: string | null
  reviewNote: string | null
  reviewer: string | null
  /** The claiming account. */
  player: { name: string; activisionId: string | null; discordId: string | null }
  /** The imported (old site) row they picked. */
  imported: { name: string; activisionId: string | null; team: string | null }
  /** That season has ended: approving moved the stats only, not a roster spot. */
  seasonOver?: boolean
  /** 'match' / 'mismatch' when the old site had a Discord id, 'none' otherwise. */
  discordCheck: 'match' | 'mismatch' | 'none'
}

const quote = (s: string) => s.split('\n').map((l) => `> ${l}`).join('\n')
const importedLabel = (c: ClaimInfo) => `**${c.imported.name}**${c.imported.team ? ` (${c.imported.team})` : ''}`
const ids = (c: ClaimInfo) =>
  `Activision ID on the account: ${c.player.activisionId ?? 'not set'}\nActivision ID on the old site: ${c.imported.activisionId ?? 'none'}`

const DISCORD_CHECK: Record<ClaimInfo['discordCheck'], string | null> = {
  match: 'The old site\'s Discord id matches this account.',
  mismatch: '⚠️ The old site has a **different** Discord id for this player.',
  none: null,
}

/** #admin-only: someone claims an imported player (pinged with withAdminPing by the caller). */
export function claimAdminAlert(c: ClaimInfo, siteUrl: string): MessagePayload {
  const url = `${siteUrl}/admin/imported#claims`
  const lines = [
    `${c.player.discordId ? `<@${c.player.discordId}>` : c.player.name} says they're Season 1 player ${importedLabel(c)}.`,
    ids(c),
    DISCORD_CHECK[c.discordCheck],
    c.note ? `Their note:\n${quote(c.note)}` : null,
    `Approve or deny it on Imported players → Claims.\n[Claims](${url})`,
  ]
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title: `Season 1 claim: ${c.imported.name}`, description: lines.filter(Boolean).join('\n\n'), url, color: HAL_LOSS })],
  }
}

/** The admin alert once it's settled (no ping: the edit keeps the original content line). */
export function claimAdminClosed(c: ClaimInfo, siteUrl: string): MessagePayload {
  const outcome =
    c.status === 'approved'
      ? `Approved${c.reviewer ? ` by ${c.reviewer}` : ''}: linked to ${importedLabel(c)}.`
      : c.status === 'denied'
        ? `Denied${c.reviewer ? ` by ${c.reviewer}` : ''}${c.reviewNote ? `: ${c.reviewNote}` : '.'}`
        : 'Canceled by the player.'
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Season 1 claim: ${c.imported.name} (${c.status === 'cancelled' ? 'canceled' : c.status})`,
        description: `${c.player.name} claimed ${importedLabel(c)}.\n\n${outcome}`,
        url: `${siteUrl}/admin/imported#claims`,
        color: c.status === 'approved' ? HAL_WIN : undefined,
      }),
    ],
  }
}

/** DM to the player with the decision. Null for a canceled claim (they did it themselves). */
export function claimDecisionDm(c: ClaimInfo, siteUrl: string): MessagePayload | null {
  if (c.status === 'approved') {
    return {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: 'Your Season 1 claim was approved',
          description:
            `Your account is now linked to ${importedLabel(c)}. Your Season 1 stats are on your profile` +
            `${c.imported.team && !c.seasonOver ? ` and you're back on the ${c.imported.team} roster` : ''}.` +
            `${c.reviewNote ? `\n\nStaff note:\n${quote(c.reviewNote)}` : ''}\n\n[Your profile](${siteUrl}/profile)`,
          url: `${siteUrl}/profile`,
          color: HAL_WIN,
        }),
      ],
    }
  }
  if (c.status === 'denied') {
    return {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: 'Your Season 1 claim was denied',
          description:
            `League Staff didn't link your account to ${importedLabel(c)}.` +
            `${c.reviewNote ? `\n\nReason:\n${quote(c.reviewNote)}` : ''}\n\n` +
            `If this is a mistake, you can send a new claim from your profile or ask League Staff.\n[Your profile](${siteUrl}/profile)`,
          url: `${siteUrl}/profile`,
          color: HAL_LOSS,
        }),
      ],
    }
  }
  return null
}
