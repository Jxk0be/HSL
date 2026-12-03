/**
 * Automated rule 3.13 warnings: a post in a team's own channel, pinging the whole roster, when
 * rostered players aren't in the league Discord. Pure schedule + message builder (tested in
 * discord_warning_test.ts); the scheduler does the I/O.
 *
 * Schedule (only while the team still has players missing, and only up to the season start):
 *  - `first`     as soon as the problem is seen,
 *  - `followup`  3 days after the first,
 *  - `day:5` … `day:0`  every day from 5 days before the season starts through the start day.
 * Posts go out only between 10 AM and 10 PM league time. When several slots are due at once
 * (say `followup` and `day:3`), one message covers them all.
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import { LEAGUE_TZ, zonedDate } from './time.ts'

export const FOLLOWUP_AFTER_DAYS = 3
export const COUNTDOWN_DAYS = 5
export const QUIET_BEFORE_HOUR = 10
export const QUIET_FROM_HOUR = 22
export const WARN_KIND_PREFIX = 'discord_warn:'

export interface WarningState {
  now: Date
  /** Season start date (YYYY-MM-DD, league time), or null when not set yet. */
  startsOn: string | null
  tz?: string
  /** Slots already sent for this team, with when ('first', 'followup', 'day:3'). */
  sent: { slot: string; at: string }[]
}

function hourIn(now: Date, tz: string): number {
  const h = new Intl.DateTimeFormat('en-US', { timeZone: tz, hour: 'numeric', hourCycle: 'h23' }).format(now)
  return Number(h) % 24
}

/** Whole days from `now`'s league date until the start date (negative once it has passed). */
export function daysUntil(startsOn: string, now: Date, tz: string = LEAGUE_TZ): number {
  const today = zonedDate(now, tz)
  return Math.round((Date.parse(`${startsOn}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / 86_400_000)
}

/** The slots due now (empty = post nothing). */
export function dueWarningSlots({ now, startsOn, tz = LEAGUE_TZ, sent }: WarningState): string[] {
  const hour = hourIn(now, tz)
  if (hour < QUIET_BEFORE_HOUR || hour >= QUIET_FROM_HOUR) return []
  const left = startsOn ? daysUntil(startsOn, now, tz) : null
  if (left !== null && left < 0) return [] // the season has started: the warnings stop

  const done = new Map(sent.map((s) => [s.slot, Date.parse(s.at)]))
  const due: string[] = []
  if (!done.has('first')) due.push('first')
  const firstAt = done.get('first')
  if (firstAt !== undefined && !done.has('followup') && now.getTime() - firstAt >= FOLLOWUP_AFTER_DAYS * 86_400_000) {
    due.push('followup')
  }
  if (left !== null && left <= COUNTDOWN_DAYS && !done.has(`day:${left}`)) due.push(`day:${left}`)
  return due
}

export interface WarningMessageInput {
  teamId: string
  teamName: string
  /** Names of rostered players who aren't in the server. */
  missing: string[]
  /** Season start (instant) for the deadline line, or null when not set. */
  startsAt: string | null
  daysLeft: number | null
  /** Discord ids of the roster members who are in the server (they get pinged). */
  rosterDiscordIds: string[]
  siteUrl: string
}

export function discordWarningMessage(i: WarningMessageInput, now = new Date()): MessagePayload {
  const list = i.missing.map((n) => `• **${n}**`).join('\n')
  const who = i.missing.length === 1 ? '1 player on your roster isn’t' : `${i.missing.length} players on your roster aren’t`
  const deadline = i.startsAt
    ? i.daysLeft === 0
      ? `The season starts **today** (${discordTime(i.startsAt, 'f')}). Get them in before your first match.`
      : `The season starts ${discordTime(i.startsAt, 'R')} (${discordTime(i.startsAt, 'f')}). Get them in before then to stay eligible.`
    : 'Get them in before the season starts to stay eligible.'
  const teamUrl = `${i.siteUrl}/teams/${i.teamId}`
  const ids = [...new Set(i.rosterDiscordIds)].slice(0, 100)
  return {
    content: ids.length ? ids.map((id) => `<@${id}>`).join(' ') : undefined,
    allowed_mentions: { parse: [], users: ids },
    embeds: [
      {
        ...halEmbed(
        {
          title: `⚠️ Roster warning: ${who} in the Discord`,
          color: HAL_LOSS,
          url: teamUrl,
          description: [
            `This is an automated message for **${i.teamName}**.`,
            '',
            list,
            '',
            `Every player on a roster, starters and subs alike, must be in the league Discord to compete ([rule 3.13](${i.siteUrl}/rules#3.13)). ${deadline}`,
            '',
            `Send them the server invite. Your [team page](${teamUrl}) shows who's still missing and has a Join button. Players get their roles a few minutes after they join.`,
          ].join('\n'),
        },
        now,
        ),
        footer: { text: 'Automated warning · repeats until everyone has joined' },
      },
    ],
  }
}
