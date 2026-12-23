/**
 * No-show reports (matches with schedule_by): the quiet post in the matchup channel, the private
 * "are you sure", and what both teams, Staff and #results are told. Pure builders, tested in
 * no_show_messages_test.ts; the I/O is in no_show_flow.ts. The rules live in public.no_show_problem().
 * Buttons: noshow:ask:<matchId> → noshow:yes:<matchId>
 */
import { withAdminPing } from './admin_alerts.ts'
import type { MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import type { MuMatch, MuTeam } from './matchup_messages.ts'

const MIN = 60_000
/** The window for reporting (mirrors no_show_problem). */
export const REPORT_FROM = 15 * MIN
export const REPORT_UNTIL = 60 * MIN
/** The post goes up a little earlier: the scheduler runs every 5 minutes. */
export const PROMPT_FROM = 10 * MIN
/** A no-show's channel stays open this long, so the teams and Staff can sort it out there. */
export const KEEP_CHANNEL = 24 * 60 * MIN

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }
const matchUrl = (siteUrl: string, id: string) => `${siteUrl}/matches/${id}#no-show`
const winsFor = (m: MuMatch) => Math.floor((m.bestOf ?? 5) / 2) + 1

export type NoShowMatch = MuMatch & { scheduledAt: string }

export const noShowPromptDue = (scheduledAt: string, now: number) => {
  const late = now - Date.parse(scheduledAt)
  return late >= PROMPT_FROM && late < REPORT_UNTIL
}

/** Seconds of a match time plus some minutes, as Discord shows it. */
const at = (iso: string, plus: number) => discordTime(new Date(Date.parse(iso) + plus).toISOString(), 't')

/** Goes away once a score is in, someone reports, or the hour is over. */
export function noShowPrompt(m: NoShowMatch, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Is the other team missing?',
        url: matchUrl(siteUrl, m.id),
        description:
          `If they aren't ready by ${at(m.scheduledAt, REPORT_FROM)}, a captain with 4 players checked in can report a no-show until ${at(m.scheduledAt, REPORT_UNTIL)}. ` +
          'It’s a series forfeit right away. Already playing? Ignore this.',
      }),
    ],
    components: [{ type: 1, components: [{ type: 2, style: 4, label: 'Report a no-show', custom_id: `noshow:ask:${m.id}` }] }],
  }
}

/** Private: the captain confirms. */
export function noShowConfirm(m: NoShowMatch, reporter: MuTeam, absent: MuTeam): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Report ${absent.name} as a no-show?`,
        color: HAL_LOSS,
        description: [
          `**${absent.name}** forfeits the series and **${reporter.name}** wins ${winsFor(m)}–0, right away. It counts toward their 2-forfeit limit.`,
          'Both teams and Staff are told, and Staff can overturn it.',
          'If they are here and you’re only waiting for a player or a lobby, don’t report it.',
        ].join('\n'),
      }),
    ],
    components: [{ type: 1, components: [{ type: 2, style: 4, label: `Yes, ${absent.tag} didn't show up`, custom_id: `noshow:yes:${m.id}` }] }],
  }
}

export interface NoShow {
  reporter: MuTeam
  absent: MuTeam
  /** The absent team's forfeits this season, this one included. */
  forfeits: number
  by: string | null
}

const countLine = (n: NoShow) =>
  n.forfeits >= 2
    ? `This is **forfeit ${n.forfeits}** for ${n.absent.name} this season. A team with 2 forfeits is removed from the league (rule 12.2); Staff will be in touch.`
    : `This is forfeit ${n.forfeits} of 2 for ${n.absent.name} this season. A second one removes the team from the league (rule 12.2).`

/** The matchup channel (forTeam null) and each team's own channel. */
export function noShowNotice(m: NoShowMatch, n: NoShow, forTeam: string | null, siteUrl: string): MessagePayload {
  const lost = forTeam === n.absent.id
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `No-show: ${n.absent.tag}`,
        url: matchUrl(siteUrl, m.id),
        ...(forTeam === null ? {} : { color: lost ? HAL_LOSS : HAL_WIN }),
        description: [
          `**${n.reporter.name}** reported that **${n.absent.name}** wasn't ready 15 minutes after the match time (${discordTime(m.scheduledAt)}). **${n.reporter.name}** wins ${winsFor(m)}–0 by forfeit.`,
          ...(lost ? [countLine(n), '', '**Were you there?** Tell Staff now and keep your proof (screenshots, a clip, the lobby). Only Staff can overturn it.'] : []),
        ].join('\n'),
      }),
    ],
  }
}

/** #admin-only, edited if it's overturned. */
export function noShowAlert(m: NoShowMatch, n: NoShow, siteUrl: string, staffRole: string | null): MessagePayload {
  return withAdminPing(
    {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: `No-show reported: ${m.home.tag} vs ${m.away.tag}`,
          url: matchUrl(siteUrl, m.id),
          color: HAL_LOSS,
          description: [
            `**${n.reporter.name}**${n.by ? ` (${n.by.replace(/([*_`~|\\])/g, '\\$1')})` : ''} reported **${n.absent.name}**. It's recorded as a series forfeit.`,
            `Forfeits this season for ${n.absent.tag}: ${n.forfeits}.`,
            ...(n.forfeits >= 2 ? [`⚠️ ${n.absent.name} reached 2 forfeits: removal under rule 12.2.`] : []),
            '',
            'If the report is wrong, press **Overturn the no-show** on the match page. The match and the forfeit count go back to how they were.',
          ].join('\n'),
        }),
      ],
    },
    staffRole,
  )
}

/** After Staff overturn it: both teams' channels and the matchup channel. */
export function overturnedNotice(m: NoShowMatch, absent: MuTeam, reason: string, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'No-show overturned',
        url: matchUrl(siteUrl, m.id),
        color: HAL_WIN,
        description: [
          `**${m.home.name}** vs **${m.away.name}** is open again, and the forfeit doesn't count against ${absent.name}.`,
          `**Staff decision:** ${reason}`,
          'Play it now if both teams are ready. Otherwise Staff set a new time.',
        ].join('\n'),
      }),
    ],
  }
}

/** Replaces the alert in #admin-only. The old ping is dropped. */
export const overturnedAlert = (m: NoShowMatch, absent: MuTeam, reason: string, siteUrl: string): MessagePayload => ({
  content: '',
  allowed_mentions: NO_PINGS,
  embeds: [
    halEmbed({
      title: `No-show overturned: ${m.home.tag} vs ${m.away.tag}`,
      url: matchUrl(siteUrl, m.id),
      description: `The forfeit by **${absent.name}** was taken back: ${reason}\nThe match still needs a result or a new time ([Scheduling desk](${siteUrl}/admin/scheduling)).`,
    }),
  ],
})

/** Replaces the forfeit in #results until the match has a real result (which edits this post again). */
export const overturnedResult = (m: NoShowMatch, siteUrl: string): MessagePayload => ({
  content: '',
  allowed_mentions: NO_PINGS,
  embeds: [
    halEmbed({
      title: `${m.home.tag} vs ${m.away.tag}: result taken back`,
      url: `${siteUrl}/matches/${m.id}`,
      description: 'Staff overturned the forfeit. The new result will be posted here.',
    }),
  ],
})
