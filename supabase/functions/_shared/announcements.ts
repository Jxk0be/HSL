/**
 * Season announcements for #announcements, built from the season settings. Pure (no I/O):
 * tested in announcements_test.ts. Used by the admin page (preview / post now, via discord-sync)
 * and by the scheduler (automatic posts a week and a day before each date).
 *
 * Keep the wording in step with rules/rulebook.md (section numbers are quoted).
 */
import { PLAYOFFS_TBD } from './playoffs_tbd.ts'
import type { MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { addDays, mondayOf, zonedToUtc } from './time.ts'

export interface AnnouncementSeason {
  id: string
  name: string
  status: string
  signupsOpenAt: string | null
  /** Regular season start (YYYY-MM-DD); week 1 is the Monday of that week. */
  startsOn: string | null
  regularWeeks: number
  playoffTeams: number
  matchNights: string[]
  /** "21:00:00" */
  matchTime: string
  /** Teams set their own times each week (rule 6); matchNights/matchTime are then unused. */
  teamScheduling?: boolean
  /** Weekly deadline on Sunday, "19:00:00". */
  playByTime?: string
  timezone: string
  rosterLockAt: string | null
  /** 2+ divisions: each has its own bracket on the same night. */
  divisions?: boolean
  /** When playoff round 1 starts (playoff_brackets.deadlines.start), once there's a bracket. */
  playoffsAt?: string | null
  maxStarters: number
  maxSubs: number
  prize: string | null
}

export type AnnouncementKey = 'signups_open' | 'season_countdown' | 'roster_lock' | 'playoffs'

export const ANNOUNCEMENTS: { key: AnnouncementKey; label: string; summary: string }[] = [
  { key: 'signups_open', label: 'Signups are open', summary: 'How to join, build a team and get approved.' },
  { key: 'season_countdown', label: 'Season countdown', summary: 'Days until the regular season, match nights and roster reminders.' },
  { key: 'roster_lock', label: 'Roster lock', summary: 'When rosters lock and what that means.' },
  { key: 'playoffs', label: 'Playoffs countdown', summary: 'Days until playoffs, who qualifies and player eligibility.' },
]

/** Automatic posts: days before the date (0 = on the day). */
export const AUTO_OFFSETS: Record<AnnouncementKey, number[]> = {
  signups_open: [0],
  season_countdown: [7, 1],
  roster_lock: [7, 1],
  playoffs: [7, 1],
}

const NIGHT_NAMES: Record<string, string> = { mon: 'Monday', tue: 'Tuesday', wed: 'Wednesday', thu: 'Thursday', fri: 'Friday', sat: 'Saturday', sun: 'Sunday' }
const DAY = 86_400_000

const ts = (d: Date, style: 'D' | 'F' | 'R' = 'D') => `<t:${Math.floor(d.getTime() / 1000)}:${style}>`

const clock = (hhmm: string) => {
  const [h = 21, m = 0] = hhmm.split(':').map(Number)
  return `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`
}

/** When matches are played: "set by the two teams each week, …" or "Tuesday and Thursday at 9:00 PM ET". */
function nights(s: AnnouncementSeason): string {
  if (s.teamScheduling) return `set by the two teams each week: any time that week, starting by Sunday ${clock(s.playByTime ?? '19:00')} ET`
  const names = s.matchNights.map((n) => NIGHT_NAMES[n] ?? n)
  const list = names.length > 1 ? `${names.slice(0, -1).join(', ')} and ${names.at(-1)}` : (names[0] ?? 'match nights')
  const [h = 21, m = 0] = s.matchTime.split(':').map(Number)
  const time = `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`
  return `${list} at ${time} ET`
}

/** The date each announcement is about, or null when the season doesn't have it set. */
export function eventTime(key: AnnouncementKey, s: AnnouncementSeason): Date | null {
  switch (key) {
    case 'signups_open':
      return s.signupsOpenAt ? new Date(s.signupsOpenAt) : null
    case 'season_countdown':
      return s.startsOn ? zonedToUtc(mondayOf(s.startsOn), '00:00', s.timezone) : null
    case 'roster_lock':
      return s.rosterLockAt ? new Date(s.rosterLockAt) : null
    case 'playoffs':
      // The bracket's start time; before it's set, the Saturday after the regular season at 8:30 PM.
      if (s.playoffsAt) return new Date(s.playoffsAt)
      return s.startsOn ? zonedToUtc(addDays(mondayOf(s.startsOn), 7 * s.regularWeeks + 5), '20:30', s.timezone) : null
  }
}

/** Whole days from now until the date (0 = today or passed). */
export function daysUntil(at: Date, now: Date): number {
  return Math.max(0, Math.ceil((at.getTime() - now.getTime()) / DAY))
}

const inDays = (n: number) => (n === 0 ? 'today' : n === 1 ? 'tomorrow' : `in ${n} days`)

export interface AnnouncementPreview {
  key: AnnouncementKey
  label: string
  /** Null when it can be posted; otherwise why not (shown on the admin page). */
  unavailable: string | null
  at: string | null
  payload: MessagePayload | null
}

export function buildAnnouncement(key: AnnouncementKey, s: AnnouncementSeason, now: Date, siteUrl: string): AnnouncementPreview {
  const label = ANNOUNCEMENTS.find((a) => a.key === key)?.label ?? key
  if (key === 'playoffs' && PLAYOFFS_TBD) return { key, label, unavailable: 'The playoffs are TBD.', at: null, payload: null }
  const at = eventTime(key, s)
  if (!at) {
    const missing: Record<AnnouncementKey, string> = {
      signups_open: 'Set "Signups open" in Season settings first.',
      season_countdown: 'Set "Regular season starts" in Season settings first.',
      roster_lock: 'Set "Roster lock" in Season settings first.',
      playoffs: 'Set "Regular season starts" in Season settings first.',
    }
    return { key, label, unavailable: missing[key], at: null, payload: null }
  }
  const days = daysUntil(at, now)
  const links = `[Rules](${siteUrl}/rules) · [Schedule](${siteUrl}/matches) · [Standings](${siteUrl}/standings)`

  let title = ''
  let lines: string[] = []
  switch (key) {
    case 'signups_open':
      title = `${s.name}: signups are open`
      lines = [
        `Signups ${at.getTime() <= now.getTime() ? 'are open' : `open ${ts(at)} (${ts(at, 'R')})`}. NA only, Gold to Iridescent.`,
        `**Join:** log in on the site with Discord and finish your profile: ${siteUrl}/login`,
        `**Build a team:** create one on the site and invite players. Rosters are up to ${s.maxStarters} starters and ${s.maxSubs} subs (3.2). A team needs **4 players** before admins can approve it (3.5).`,
        `**Entry:** $25 per team, paid by the captain once the team is approved, to keep its spot in the league (1.5).`,
        `**Need a team?** Press **Post as free agent** in the free agents channel.`,
        s.startsOn ? `The regular season starts ${ts(eventTime('season_countdown', s)!)}. Matches are ${nights(s)}.` : '',
        s.prize ? `**Prize:** ${s.prize}` : '',
      ]
      break
    case 'season_countdown':
      title = days === 0 ? `${s.name} starts today` : `${s.name} starts ${inDays(days)}`
      lines = [
        `The regular season starts ${ts(at)} (${ts(at, 'R')}): ${s.regularWeeks} weeks, matches ${nights(s)}.`,
        `**Get your roster right now.** Adds and drops have no limit until the roster lock (3.10).`,
        `New players can play as soon as they're on the roster (4.2).`,
        `Teams still pending need **4 players** to be approved (3.5).`,
      ]
      break
    case 'roster_lock':
      title = days === 0 ? 'Rosters lock today' : `Rosters lock ${inDays(days)}`
      lines = [
        `Rosters lock ${ts(at, 'F')} (${ts(at, 'R')}). After that, no players can be added or dropped except by league staff (3.10).`,
        `Make any last moves before then.`,
        `There are **no emergency subs** after the lock (4.3).`,
      ]
      break
    case 'playoffs':
      title = days === 0 ? 'Playoffs start today' : `Playoffs start ${inDays(days)}`
      lines = [
        `The playoffs start ${ts(at, 'F')} (${ts(at, 'R')}). The top **${s.playoffTeams}** teams ${s.divisions ? 'of each division' : 'in the standings'} qualify.`,
        `**One night, single elimination${s.divisions ? ', a bracket per division' : ''}:** 1 v 8, 4 v 5, 2 v 7 and 3 v 6, then the semifinals and the final. Lose once and you're out. Quarterfinals and semifinals are best of 5 and the final is best of 7, in CDL mode order (5.3, 8.2).`,
        `Round 1 must start within 90 minutes of the start time; each later round is played straight after the one before. The two teams in a round 1 or 2 match can agree on another time, up to 6 PM ET that day, with **/schedule** or on the match page (6.8). No emergency subs (4.3).`,
        `To play in a playoff match, a player must be **on their team's roster on the site** and have played at least **1 regular-season match** for that team (5.6).`,
        s.rosterLockAt ? `Rosters lock ${ts(new Date(s.rosterLockAt))} (3.10).` : '',
        s.prize ? `**Prize:** ${s.prize}` : '',
      ]
      break
  }
  return {
    key,
    label,
    unavailable: null,
    at: at.toISOString(),
    payload: {
      embeds: [halEmbed({ title, url: `${siteUrl}/rules`, description: [...lines.filter(Boolean), '', links].join('\n') }, now)],
    },
  }
}

/** Adds an @everyone ping (manual posts only, when the admin ticks it). */
export function withEveryone(payload: MessagePayload): MessagePayload {
  return { ...payload, content: '@everyone', allowed_mentions: { parse: ['everyone'] } }
}

/**
 * Automatic posts due now: an offset fires once, within 12 hours after its moment and before the
 * date itself (so a late-enabled toggle doesn't post a stale "7 days" notice the day before).
 */
export function dueOffsets(key: AnnouncementKey, at: Date, now: Date): number[] {
  return AUTO_OFFSETS[key].filter((days) => {
    const moment = at.getTime() - days * DAY
    const end = days === 0 ? moment + 12 * 3600_000 : Math.min(moment + 12 * 3600_000, at.getTime())
    return now.getTime() >= moment && now.getTime() < end
  })
}

// ---- Custom announcements (pasted on Admin → Announcements) -------------------------------------

export const CUSTOM_TITLE_MAX = 256
export const CUSTOM_BODY_MAX = 4000

/**
 * Splits pasted text into an embed title and body. A first line that is all bold (**Title**) or a
 * heading (# Title) becomes the title; otherwise there is no title. Mirrored in
 * apps/web/src/lib/announcements.ts for the preview.
 */
export function parseCustomAnnouncement(text: string): { title: string | null; body: string } {
  const lines = text.replace(/\r\n/g, '\n').trim().split('\n')
  const first = (lines[0] ?? '').trim()
  const m = first.match(/^\*\*(.+)\*\*$/) ?? first.match(/^#{1,3}\s+(.+)$/)
  if (m && m[1] && !m[1].includes('**')) {
    return { title: m[1].trim(), body: lines.slice(1).join('\n').trim() }
  }
  return { title: null, body: lines.join('\n').trim() }
}

/** The announcement embed, or an error message for text that doesn't fit. */
export function customAnnouncement(text: string): { payload: MessagePayload | null; error: string | null } {
  const { title, body } = parseCustomAnnouncement(text)
  if (!title && !body) return { payload: null, error: 'Write the announcement first.' }
  if (title && title.length > CUSTOM_TITLE_MAX) return { payload: null, error: `The title is too long (max ${CUSTOM_TITLE_MAX} characters).` }
  if (body.length > CUSTOM_BODY_MAX) return { payload: null, error: `The text is too long (max ${CUSTOM_BODY_MAX} characters).` }
  return {
    payload: {
      embeds: [halEmbed({ ...(title ? { title } : {}), ...(body ? { description: body } : {}) })],
      allowed_mentions: { parse: [] },
    },
    error: null,
  }
}
