/**
 * Casters in Discord: one post per upcoming match in the private #caster-claims channel, with a
 * button to claim it, and what both teams are told in their match channel. Pure builders and
 * timing rules, tested in caster_messages_test.ts; the I/O is in caster_flow.ts.
 * Buttons: cast:claim|drop:<matchId>
 */
import { perms, PERMISSIONS, type MessagePayload, type PermissionOverwrite } from './discord.ts'
import { HAL_WIN, halEmbed } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { discordTime, weekLabel } from './match_messages.ts'
import { slotTitle } from './playoff_channels.ts'

const MIN = 60_000
/** The teams post the lobby code this long before the start. */
export const CODE_LEAD = 10 * MIN
/** Matches this far ahead are listed. */
export const LIST_AHEAD = 14 * 24 * 60 * MIN
/** A match can still be claimed here this long after its start (later playoff rounds start at once). */
export const LIST_AFTER = 60 * MIN

export interface CastTeam {
  id: string
  name: string
  tag: string
}

export interface Caster {
  id: string
  discordId: string | null
  name: string
  streamUrl: string | null
}

export interface CastMatch {
  id: string
  week: number
  stage: string
  status: string
  slot: string | null
  round: number | null
  bestOf: number | null
  scheduledAt: string
  timeTbd: boolean
  live: boolean
  /** Only with 2+ divisions. */
  division: string | null
  caster: Caster | null
  home: CastTeam
  away: CastTeam
}

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }

/** Has an agreed time and hasn't been played: it belongs in #caster-claims. */
export function isListed(m: Pick<CastMatch, 'status' | 'timeTbd' | 'scheduledAt'>, now: number): boolean {
  if (m.timeTbd || !['scheduled', 'checkin_open'].includes(m.status)) return false
  const at = Date.parse(m.scheduledAt)
  return now < at + LIST_AFTER && at < now + LIST_AHEAD
}

/** The teams still need to know: before the start. Later playoff rounds are made at their start time. */
export function shouldTellTeams(m: CastMatch, now: number): boolean {
  return isListed(m, now) && !m.live && (m.stage === 'playoff' || now < Date.parse(m.scheduledAt))
}

/** bot_events kind of the post in the match channel: a new caster or a new time is another kind. */
export const casterKind = (casterId: string, scheduledAt: string) => `caster:${casterId}:${Math.floor(Date.parse(scheduledAt) / 1000)}`
export const casterOfKind = (kind: string) => kind.split(':')[1] ?? ''

const casterText = (c: Caster) => (c.discordId ? `<@${c.discordId}>` : `**${escapeMarkdown(c.name)}**`)
const label = (m: CastMatch) => (m.stage === 'playoff' ? slotTitle(m.slot, m.round) : weekLabel(m.week))

/** Hidden from everyone but casters, Staff and the bot; only the bot writes. */
export function claimsChannelOverwrites(o: { guildId: string; roleIds: (string | null)[]; botUserId: string }): PermissionOverwrite[] {
  const read = perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.READ_MESSAGE_HISTORY)
  return [
    { id: o.guildId, type: 0, deny: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.SEND_MESSAGES) },
    ...o.roleIds.filter((x): x is string => Boolean(x)).map((id) => ({ id, type: 0 as const, allow: read })),
    { id: o.botUserId, type: 1, allow: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.SEND_MESSAGES, PERMISSIONS.READ_MESSAGE_HISTORY, PERMISSIONS.EMBED_LINKS) },
  ]
}

/** The first post in the channel. */
export function claimsIntro(siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Claim a match to cast',
        url: `${siteUrl}/caster`,
        description: [
          'Every match with a set time in the next two weeks is listed below. Press **Claim this match** to take it and **Drop it** if you can\'t make it.',
          'When you claim one, both teams are told in their match channel that you\'re casting, and to post the lobby code there 10 minutes before the start.',
          `It's the same list as the [caster section](${siteUrl}/caster) on the site, so you can claim in either place. You can't cast your own team's match unless you're an Admin.`,
        ].join('\n\n'),
      }),
    ],
  }
}

/** One match in #caster-claims. */
export function claimPost(m: CastMatch, siteUrl: string): MessagePayload {
  const c = m.caster
  const button = c
    ? { type: 2, style: 2, label: 'Drop it', custom_id: `cast:drop:${m.id}` }
    : { type: 2, style: 3, label: 'Claim this match', custom_id: `cast:claim:${m.id}` }
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `${m.home.name} [${m.home.tag}] vs ${m.away.name} [${m.away.tag}]`.slice(0, 250),
        url: `${siteUrl}/matches/${m.id}`,
        ...(c ? { color: HAL_WIN } : {}),
        description: [
          [`**${label(m)}**`, m.division ? escapeMarkdown(m.division) : null, m.bestOf ? `Best of ${m.bestOf}` : null].filter(Boolean).join(' · '),
          `${discordTime(m.scheduledAt)} (${discordTime(m.scheduledAt, 'R')})`,
          '',
          c ? `🎙️ ${casterText(c)} is casting${m.live ? ' (live now)' : ''}` : '**No caster yet**',
        ].join('\n'),
      }),
    ],
    // A live broadcast is ended on the site first.
    components: m.live ? [] : [{ type: 1, components: [button] }],
  }
}

/** Posted in the match channel, pinging both teams and the caster (withMentions). */
export function casterNotice(m: CastMatch, caster: Caster, siteUrl: string, now: number): MessagePayload {
  const codeAt = Date.parse(m.scheduledAt) - CODE_LEAD
  const when = now < codeAt
    ? `at **${discordTime(new Date(codeAt).toISOString(), 't')}**, 10 minutes before the start`
    : 'as soon as the lobby is open'
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Your caster is ${caster.name}`.slice(0, 250),
        url: `${siteUrl}/matches/${m.id}`,
        color: HAL_WIN,
        description: [
          `${casterText(caster)} is casting **${m.home.tag} vs ${m.away.tag}** on ${discordTime(m.scheduledAt)}.`,
          `**Post the lobby code in this channel ${when}**, so they can join. The higher seed hosts unless you agreed otherwise.`,
          ...(caster.streamUrl ? [`Watch on [their stream](${caster.streamUrl}).`] : []),
        ].join('\n\n'),
      }),
    ],
  }
}

/** The caster dropped the match and nobody else has it. No pings. */
export function casterDropped(m: CastMatch, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Your caster can\'t make it',
        url: `${siteUrl}/matches/${m.id}`,
        description: 'Nobody needs the lobby code for now. If another caster claims the match, you\'ll be told here.',
      }),
    ],
  }
}
