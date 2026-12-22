/**
 * Team-scheduled matches (rule 6): the weekly matchup channel, proposed times, deadline reminders
 * and the no-show outcome. Pure builders and timing rules, tested in matchup_messages_test.ts; the
 * I/O is in matchup_flow.ts (proposals, reminders) and matchday_flow.ts (opening the channel).
 * Buttons ("feature:action:id"):
 *   mtime:accept:<proposalId> / mtime:decline:<proposalId>   the other team answers a proposed time
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'
import { discordTime, weekLabel } from './match_messages.ts'
import { addDays, dayLabel, LEAGUE_TZ, mondayOf, zonedDate, zonedToUtc } from './time.ts'

export interface MuTeam {
  id: string
  name: string
  tag: string
}

export interface MuMatch {
  id: string
  week: number
  stage: string
  /** The latest start of the match's week. */
  playBy: string
  /**
   * When the teams have to agree on a time by (Wednesday 5 PM ET). Set = the Season 2 rules: 5 hours'
   * notice, 2 hours between league matches, Staff set what's left. Null = the older rules.
   */
  scheduleBy?: string | null
  bestOf?: number
  home: MuTeam
  away: MuTeam
}

export type ProposalStatus = 'pending' | 'accepted' | 'declined' | 'cancelled' | 'expired'

const MIN = 60_000
const HOUR = 60 * MIN
/** Proposals made later than this before the deadline don't count when deciding who forfeits (mirrors enforce_match_deadlines). */
export const PROPOSAL_CUTOFF_HOURS = 24
/** Each team needs this long between its own matches (mirrors match_time_problem). */
export const TEAM_GAP_HOURS = 1
/** With scheduleBy: hours between any two league matches, and how far ahead a time has to be. */
export const LEAGUE_GAP_HOURS = 2
export const NOTICE_HOURS = 5

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }
const button = (style: 1 | 2 | 3 | 4, label: string, custom_id: string) => ({ type: 2, style, label, custom_id })
const linkButton = (label: string, url: string) => ({ type: 2, style: 5, label, url })
const row = (...components: unknown[]) => ({ type: 1, components })
const matchUrl = (siteUrl: string, id: string) => `${siteUrl}/matches/${id}`
const roundLabel = (m: { week: number; stage: string }) => (m.stage === 'playoff' ? 'Playoffs' : weekLabel(m.week))

// ---- Timing ----------------------------------------------------------------------------------

/** Monday 12:00 AM (league time) of the league week the deadline falls in. */
export function weekStartOf(playBy: string, tz: string = LEAGUE_TZ): Date {
  return zonedToUtc(mondayOf(zonedDate(playBy, tz)), '00:00', tz)
}

/** The matchup channel opens at the start of the match's league week. */
export function shouldOpenMatchup(playBy: string, now: number, tz: string = LEAGUE_TZ): boolean {
  return now >= weekStartOf(playBy, tz).getTime()
}

export type ReminderSlot = '48h' | '24h' | 'day_before' | 'day_of'

/** With scheduleBy: from 10 AM ET the day before, and from 10 AM on the day, until an hour before. */
export function dueAgreeReminder(scheduleBy: string, now: number, tz: string = LEAGUE_TZ): ReminderSlot | null {
  const day = zonedDate(scheduleBy, tz)
  if (now >= Date.parse(scheduleBy) - HOUR || now < zonedToUtc(addDays(day, -1), '10:00', tz).getTime()) return null
  return now >= zonedToUtc(day, '10:00', tz).getTime() ? 'day_of' : 'day_before'
}

/** The reminder due now for a match with no agreed time (the latest one only, so a late run never posts two). */
export function dueDeadlineReminder(playBy: string, now: number): ReminderSlot | null {
  const t = new Date(playBy).getTime()
  if (now >= t - 24 * HOUR && now < t - HOUR) return '24h'
  if (now >= t - 48 * HOUR && now < t - 24 * HOUR) return '48h'
  return null
}

/**
 * Days a time can be picked on: from today (or the week's Monday) to the deadline's day. `hardLimit`:
 * nothing after the deadline's day (playoffs, rule 6.8).
 */
export function scheduleDays(playBy: string, now: Date, tz: string = LEAGUE_TZ, hardLimit = false): { date: string; label: string }[] {
  const monday = mondayOf(zonedDate(playBy, tz))
  const today = zonedDate(now, tz)
  // Through the deadline day, and at least a week from today: a time after the deadline is allowed
  // (the deadline is a written rule staff enforce by hand).
  const deadlineDay = zonedDate(playBy, tz)
  const weekOut = addDays(today, 6)
  const last = !hardLimit && weekOut > deadlineDay ? weekOut : deadlineDay
  const out: { date: string; label: string }[] = []
  for (let date = monday; date <= last; date = addDays(date, 1)) {
    if (date >= today) out.push({ date, label: dayLabel(date) })
  }
  return out
}

const pad = (n: number) => String(n).padStart(2, '0')

/** "9:00 PM ET" for "21:00". */
export function timeLabel(hhmm: string): string {
  const [h, m] = hhmm.split(':').map(Number) as [number, number]
  const h12 = h % 12 === 0 ? 12 : h % 12
  return `${h12}:${pad(m)} ${h < 12 ? 'AM' : 'PM'} ET`
}

/**
 * A typed start time as "HH:MM", or null. Accepts "21:00", "9pm", "9:30 PM", "930pm", "9:30 pm et".
 * A bare hour from 1 to 11 means PM (league matches are evening games); "12" is noon.
 */
export function parseTimeInput(input: string): string | null {
  const s = input.trim().toLowerCase().replace(/\s*(et|est|edt|eastern)\.?$/, '').replace(/\s+/g, ' ').trim()
  const m = s.match(/^(\d{1,2})(?::?(\d{2}))?\s*(am|pm|a|p)?$/)
  if (!m) return null
  let h = Number(m[1])
  const min = m[2] ? Number(m[2]) : 0
  const ap = m[3]?.[0]
  if (min > 59) return null
  if (ap) {
    if (h < 1 || h > 12) return null
    if (ap === 'a') h = h === 12 ? 0 : h
    else h = h === 12 ? 12 : h + 12
  } else if (h >= 1 && h <= 11) {
    h += 12
  } else if (h > 23) {
    return null
  }
  return `${pad(h)}:${pad(min)}`
}

const SLOTS = Array.from({ length: 48 }, (_, i) => `${pad(Math.floor(i / 2))}:${i % 2 ? '30' : '00'}`)

/** Autocomplete for the time option: what was typed (if it parses) first, then matching 30-minute slots. Max 25. `latest` (HH:MM) leaves out later times. */
export function timeChoices(query: string, latest: string | null = null): { name: string; value: string }[] {
  const q = query.trim()
  const parsed = q ? parseTimeInput(q) : null
  const pool = q
    ? SLOTS.filter((s) => timeLabel(s).toLowerCase().replace(/\s+/g, '').includes(q.toLowerCase().replace(/\s+/g, '')) || s.startsWith(q))
    : SLOTS.filter((s) => s >= '12:00') // afternoon and evening first
  const values = [...new Set([...(parsed ? [parsed] : []), ...pool])].filter((v) => !latest || v <= latest).slice(0, 25)
  return values.map((v) => ({ name: timeLabel(v), value: v }))
}

// ---- Messages --------------------------------------------------------------------------------

/** First post in the weekly matchup channel (both rosters are pinged with it). */
export function matchupIntro(m: MuMatch, siteUrl: string): MessagePayload {
  if (m.scheduleBy) return agreeIntro(m, m.scheduleBy, siteUrl)
  const cutoff = new Date(new Date(m.playBy).getTime() - PROPOSAL_CUTOFF_HOURS * HOUR).toISOString()
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `${roundLabel(m)}: ${m.home.name} vs ${m.away.name}`,
        url: matchUrl(siteUrl, m.id),
        description: [
          "This is your shared channel for this week's match. Use it to agree on a time, set up the lobby and talk during the match. League admins and casters can read it.",
          '',
          `**Deadline:** the match has to **start by ${discordTime(m.playBy)}** (${discordTime(m.playBy, 'R')}).`,
          '',
          '**How to set the time**',
          '1. Agree on a time with the other team here.',
          '2. A captain or co-captain types **`/schedule`** in this channel and picks the day and time (Eastern). You can also do it on the match page.',
          "3. The other team's captain or co-captain presses **Accept**. That's it: reminders and check-in follow as usual.",
          '',
          `Times must be at least 1 hour away, and each team needs ${TEAM_GAP_HOURS} hour${TEAM_GAP_HOURS === 1 ? '' : 's'} between its own matches. A new proposal replaces one that hasn't been answered, and you can move an agreed time the same way until an hour before it starts.`,
          '',
          '**If no time is agreed by the deadline**',
          `• A team that never proposed a time (by ${discordTime(cutoff, 'f')}, 24 hours before the deadline) forfeits, as long as the other team did.`,
          m.stage === 'playoff'
            ? '• If neither team proposed a time, or both did, **the higher seed advances** and the lower seed forfeits.'
            : '• If neither team proposed a time, or both did, **both teams forfeit**.',
          '• Every forfeit counts toward the 2-forfeit limit: 2 forfeits in a season and a team is removed (rule 12.2).',
          '',
          '**Match day:** check in from your team channel 15 minutes before the start, then report with `/report`. Problems go through `/dispute`.',
        ].join('\n'),
      }),
    ],
    components: [row(linkButton('Match page', matchUrl(siteUrl, m.id)), linkButton('Scheduling rules', `${siteUrl}/rules#6`))],
  }
}

function agreeIntro(m: MuMatch, scheduleBy: string, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `${roundLabel(m)}: ${m.home.name} vs ${m.away.name}`,
        url: matchUrl(siteUrl, m.id),
        description: [
          `This is your shared channel for this week's match${m.bestOf ? `, a best of ${m.bestOf}` : ''}. Use it to agree on a time, set up the lobby and talk during the match. Staff and casters can read it.`,
          '',
          `**Agree on a time by ${discordTime(scheduleBy)}** (${discordTime(scheduleBy, 'R')}). After that, Staff pick the time and both teams have to play it.`,
          '',
          '**How to set the time**',
          '1. Agree on a time with the other team here.',
          '2. A captain or co-captain types **`/schedule`** in this channel and picks the day and time (Eastern). You can also do it on the match page.',
          "3. The other team's captain or co-captain presses **Accept**.",
          '',
          '**Which times work**',
          `• At least ${NOTICE_HOURS} hours away, and starting by ${discordTime(m.playBy)}.`,
          `• At least ${LEAGUE_GAP_HOURS} hours from every other league match, in both divisions. The first time that's accepted gets the slot, so don't wait.`,
          '• You can move an agreed time the same way until the deadline. After that, or once Staff set the time, only Staff can change it.',
          '',
          '**Check-in** opens here as soon as there is a time. Every player checks in for themselves, and each team needs at least 4.',
          '**After the match:** report with `/report`. Problems go through `/dispute`.',
        ].join('\n'),
      }),
    ],
    components: [row(linkButton('Match page', matchUrl(siteUrl, m.id)), linkButton('Scheduling rules', `${siteUrl}/rules#6`))],
  }
}

export interface TimeProposalView {
  id: string
  proposer: MuTeam
  other: MuTeam
  proposedAt: string
  status: ProposalStatus
  responder: string | null
  /** The agreed time this would move (only while pending). */
  currentAt: string | null
  /** Set when the proposal was closed because another match of one of these teams took the slot. */
  conflict?: TimeConflict | null
  /** The match's scheduleBy: another league match, not only the teams' own, can take the slot. */
  scheduleBy?: string | null
  /** Closed because the teams' time to agree ran out. */
  deadlinePassed?: boolean
}

/** The match whose agreed time made a pending proposal impossible (closed_reason 'time_conflict'). */
export interface TimeConflict {
  home: MuTeam
  away: MuTeam
  at: string
}

const conflictLine = (c: TimeConflict, league: boolean) =>
  `**${c.home.tag} vs ${c.away.tag}** is now set for ${discordTime(c.at)}, and ${
    league ? `league matches start at least ${LEAGUE_GAP_HOURS} hours apart` : `a team needs ${TEAM_GAP_HOURS} hour${TEAM_GAP_HOURS === 1 ? '' : 's'} between its matches`
  }.`
/** What's left to do and by when, after a proposal fell through. */
const limitLine = (playBy: string, scheduleBy?: string | null) =>
  scheduleBy ? `You have until ${discordTime(scheduleBy)} to agree on a time. After that Staff set it.` : `The match has to start by ${discordTime(playBy)}.`

export function timeProposalMessage(p: TimeProposalView, siteUrl: string, matchId: string): MessagePayload {
  const when = `**${discordTime(p.proposedAt)}** (${discordTime(p.proposedAt, 'R')})`
  const by = p.responder ? ` by **${p.responder}**` : ''
  const lines = [`**${p.proposer.name}** proposes ${when}.`]
  if (p.currentAt) lines.push(`Currently set for ${discordTime(p.currentAt)}.`)
  switch (p.status) {
    case 'pending':
      lines.push(`Captain or co-captain of **${p.other.name}**: accept or decline below. To suggest a different time instead, use **/schedule**.`)
      break
    case 'accepted':
      lines.push(`✅ Accepted${by}. The match time is set.`)
      break
    case 'declined':
      lines.push(`❌ Declined${by}.`)
      break
    case 'cancelled':
      lines.push(`Withdrawn by ${p.proposer.name}.`)
      break
    case 'expired':
      lines.push(
        p.conflict
          ? `No longer available: ${conflictLine(p.conflict, Boolean(p.scheduleBy))}`
          : p.deadlinePassed
            ? 'Closed: the time to agree ran out. Only Staff can set or move the time now.'
            : 'Expired: that time came too close to accept.',
      )
      break
  }
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Proposed time: ${p.proposer.tag} vs ${p.other.tag}`,
        url: matchUrl(siteUrl, matchId),
        description: lines.join('\n'),
        ...(p.status === 'accepted' ? { color: HAL_WIN } : p.status === 'declined' ? { color: HAL_LOSS } : {}),
      }),
    ],
    components:
      p.status === 'pending'
        ? [row(button(3, 'Accept', `mtime:accept:${p.id}`), button(4, 'Decline', `mtime:decline:${p.id}`))]
        : [],
  }
}

/** `currentAt`: the time that stands because the new one was declined; null when none is agreed yet. */
export function timeDeclinedNotice(p: TimeProposalView, playBy: string, currentAt: string | null = null): MessagePayload {
  // A time that already stands past the limit is a playoff match still on the playoff night (rule 6.8).
  const limit =
    currentAt && Date.parse(currentAt) > Date.parse(playBy)
      ? `The latest time you can agree on is ${discordTime(playBy)}.`
      : limitLine(playBy, p.scheduleBy)
  const stands = currentAt ? `Until then it stays set for ${discordTime(currentAt)}. ` : ''
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Time declined',
        color: HAL_LOSS,
        description: `**${p.other.name}** declined ${discordTime(p.proposedAt)}. Agree on another time here and propose it with **/schedule**. ${stands}${limit}`,
      }),
    ],
  }
}

/** In the matchup channel when another match took a pending proposal's slot (both teams' captains pinged). */
export function timeConflictNotice(p: TimeProposalView & { conflict: TimeConflict }, playBy: string, siteUrl: string, matchId: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Proposed time no longer available',
        url: matchUrl(siteUrl, matchId),
        color: HAL_LOSS,
        description: [
          `**${p.proposer.name}** proposed ${discordTime(p.proposedAt)}, but ${conflictLine(p.conflict, Boolean(p.scheduleBy))}`,
          "That proposal can't be accepted any more, so it was closed. Agree on another time here and propose it with **/schedule** (or on the match page).",
          limitLine(playBy, p.scheduleBy),
        ].join('\n'),
      }),
    ],
    components: [row(linkButton('Match page', matchUrl(siteUrl, matchId)))],
  }
}

export function timeSetNotice(d: { home: MuTeam; away: MuTeam; at: string; matchId: string; moved: boolean; scheduleBy?: string | null }, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: d.moved ? 'Match moved' : 'Match time set',
        url: matchUrl(siteUrl, d.matchId),
        color: HAL_WIN,
        description: [
          `**${d.home.name}** vs **${d.away.name}** · ${discordTime(d.at)} (${discordTime(d.at, 'R')})`,
          d.scheduleBy
            ? `**Check-in is open${d.moved ? ' again, so everyone has to check in for the new time' : ''}.** Every player checks in for themselves in this channel or on the match page, before the match starts. Each team needs at least 4.`
            : 'Reminders (24 hours and 1 hour before) and the check-in button land in your team channels. Check-in opens 15 minutes before the start.',
          `[Match page](${matchUrl(siteUrl, d.matchId)})`,
        ].join('\n'),
      }),
    ],
  }
}

/** In the matchup channel when no time is agreed yet, 48 and 24 hours before the deadline (with scheduleBy: the day before and the day). */
export function deadlineReminder(m: MuMatch, slot: ReminderSlot, siteUrl: string): MessagePayload {
  if (m.scheduleBy) {
    return {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: slot === 'day_of' ? '⏰ Last day to agree on a time' : '⏰ Agree on a time by tomorrow',
          url: matchUrl(siteUrl, m.id),
          description: [
            `**${m.home.name}** vs **${m.away.name}** has no agreed time. You have until ${discordTime(m.scheduleBy)} (${discordTime(m.scheduleBy, 'R')}).`,
            'Captains and co-captains: agree on a time here and propose it with **/schedule**. After the deadline Staff pick the time, and both teams have to play it.',
          ].join('\n'),
        }),
      ],
    }
  }
  const lines = [
    `**${m.home.name}** vs **${m.away.name}** still has no agreed time. It has to **start by ${discordTime(m.playBy)}** (${discordTime(m.playBy, 'R')}).`,
    'Captains and co-captains: agree on a time here and propose it with **/schedule**.',
  ]
  if (slot === '24h') {
    lines.push(
      '',
      m.stage === 'playoff'
        ? 'Proposals from now on no longer protect you: if no time is agreed by the deadline, a team that never proposed one forfeits, and if neither team did, the higher seed advances.'
        : 'Proposals from now on no longer protect you: if no time is agreed by the deadline, a team that never proposed one forfeits, and if neither team did, both forfeit.',
    )
  }
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: slot === '24h' ? '⏰ 24 hours left to play this match' : '⏰ 2 days left to set a time',
        url: matchUrl(siteUrl, m.id),
        description: lines.join('\n'),
      }),
    ],
  }
}

/** One #admin-only post for every match whose teams ran out of time to agree. */
export function needsTimeAlert(matches: readonly MuMatch[], siteUrl: string): MessagePayload {
  const url = `${siteUrl}/admin/scheduling`
  const shown = matches.slice(0, 25)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: matches.length === 1 ? 'A match needs a time from Staff' : `${matches.length} matches need a time from Staff`,
        url,
        color: HAL_LOSS,
        description: [
          "The teams didn't agree on a time by the deadline.",
          '',
          ...shown.map((m) => `• [${m.home.tag} vs ${m.away.tag}](${matchUrl(siteUrl, m.id)}) · ${roundLabel(m)}, start by ${discordTime(m.playBy, 'f')}`),
          ...(matches.length > shown.length ? [`…and ${matches.length - shown.length} more`] : []),
          '',
          `Pick their times on the [scheduling desk](${url}): it shows the open slots.`,
        ].join('\n'),
      }),
    ],
  }
}

/**
 * single: the loser never proposed a time in time. seed: playoffs, neither (or both) did, so the
 * higher seed advanced. double: regular season, neither (or both) did, so both forfeited.
 */
export type UnplayedOutcome = { kind: 'single' | 'seed'; loser: MuTeam; winner: MuTeam } | { kind: 'double' }

/** To each team channel once the deadline passed with no agreed time. */
export function unplayedTeamNotice(m: MuMatch, outcome: UnplayedOutcome, forTeam: MuTeam, forfeits: number, siteUrl: string): MessagePayload {
  const lost = outcome.kind === 'double' || outcome.loser.id === forTeam.id
  const why =
    outcome.kind === 'double'
      ? 'Neither team proposed a time in time (or both did and none was agreed), so **both teams forfeit**.'
      : outcome.kind === 'seed'
        ? `Neither team proposed a time in time (or both did and none was agreed), so the higher seed, **${outcome.winner.name}**, advances 2–0.`
        : `**${outcome.loser.name}** never proposed a time, so they forfeit and **${outcome.winner.name}** wins 2–0.`
  const lines = [`No time was agreed for **${m.home.name}** vs **${m.away.name}** (${roundLabel(m)}) by the deadline. ${why}`]
  if (lost) {
    lines.push(
      '',
      forfeits >= 2
        ? `This is **forfeit ${forfeits}** for ${forTeam.name} this season. Under rule 12.2 a team with 2 forfeits is removed from the league; admins will be in touch.`
        : `This is forfeit ${forfeits} of 2 for ${forTeam.name} this season. A second forfeit removes the team from the league (rule 12.2).`,
    )
  }
  lines.push('', `Think this is wrong? Your captain can open a dispute on the [match page](${matchUrl(siteUrl, m.id)}) within 24 hours.`)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title: lost ? 'Match forfeited' : 'Win by forfeit', url: matchUrl(siteUrl, m.id), color: lost ? HAL_LOSS : HAL_WIN, description: lines.join('\n') })],
  }
}

/** #admin-only, so staff can check the outcome and act on rule 12.2. */
export function unplayedAdminNotice(
  m: MuMatch,
  outcome: UnplayedOutcome,
  forfeitCounts: { team: MuTeam; count: number }[],
  siteUrl: string,
): MessagePayload {
  const who =
    outcome.kind === 'double'
      ? 'Both teams forfeit (double forfeit).'
      : outcome.kind === 'seed'
        ? `Neither team scheduled it: the higher seed, ${outcome.winner.name}, advances; ${outcome.loser.name} forfeits.`
        : `${outcome.loser.name} forfeits (never proposed a time); ${outcome.winner.name} wins.`
  const atLimit = forfeitCounts.filter((c) => c.count >= 2)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Unplayed: ${m.home.tag} vs ${m.away.tag} · ${roundLabel(m)}`,
        url: matchUrl(siteUrl, m.id),
        description: [
          `No time agreed by the deadline (${discordTime(m.playBy, 'f')}). ${who}`,
          `Forfeits this season: ${forfeitCounts.map((c) => `${c.team.tag} ${c.count}`).join(' · ')}`,
          ...(atLimit.length ? ['', `⚠️ ${atLimit.map((c) => c.team.name).join(' and ')} reached 2 forfeits: removal under rule 12.2.`] : []),
          '',
          'To change the outcome, use Admin → Content → Matches on the site.',
        ].join('\n'),
      }),
    ],
  }
}

/** Admin → Scheduling actions (outbox `match_staff_action`), as queued by the database. */
export type StaffAction =
  | { action: 'time_set'; reason: string; at: string; moved: boolean }
  /** `agree`: the new deadline is to agree on a time, not to start the match. */
  | { action: 'deadline_extended'; reason: string; playBy: string; agree: boolean }
  | { action: 'forfeit'; reason: string; side: 'home' | 'away' | 'both'; overturned: boolean }

/** Reads the outbox payload; null when it's malformed. */
export function parseStaffAction(p: Record<string, unknown>): StaffAction | null {
  const reason = typeof p.reason === 'string' ? p.reason : ''
  if (p.action === 'time_set' && typeof p.at === 'string') return { action: 'time_set', reason, at: p.at, moved: p.moved === true }
  if (p.action === 'deadline_extended' && typeof p.play_by === 'string') return { action: 'deadline_extended', reason, playBy: p.play_by, agree: p.agree === true }
  if (p.action === 'forfeit' && (p.side === 'home' || p.side === 'away' || p.side === 'both'))
    return { action: 'forfeit', reason, side: p.side, overturned: p.overturned === true }
  return null
}

/**
 * The staff decision, in the matchup channel (forTeam null) and each team channel (forTeam set,
 * with that team's forfeit count after a forfeit).
 */
export function staffActionNotice(
  m: MuMatch,
  a: StaffAction,
  forTeam: { team: MuTeam; forfeits: number } | null,
  siteUrl: string,
): MessagePayload {
  const url = matchUrl(siteUrl, m.id)
  const vs = `**${m.home.name}** vs **${m.away.name}** (${roundLabel(m)})`
  const decision = `**Staff decision:** ${a.reason || 'no reason given'}`
  let title: string
  let color: number | undefined
  const lines: string[] = []
  if (a.action === 'time_set') {
    title = a.moved ? 'Staff moved the match' : 'Staff set the match time'
    color = HAL_WIN
    lines.push(
      `${vs} starts ${discordTime(a.at)} (${discordTime(a.at, 'R')}).`,
      decision,
      '',
      ...(m.scheduleBy
        ? [
            `**Every player checks in for themselves${a.moved ? ', again for the new time' : ''}:** in the matchup channel or on the match page, before the match starts. Each team needs at least 4.`,
            'Only Staff can change a time that Staff set.',
          ]
        : ['Any time that was waiting for an answer is closed. Reminders and the check-in button land in your team channels; check-in opens 15 minutes before the start.']),
    )
  } else if (a.action === 'deadline_extended') {
    title = 'Deadline extended'
    lines.push(
      a.agree
        ? `${vs}: you now have until **${discordTime(a.playBy)}** (${discordTime(a.playBy, 'R')}) to agree on a time.`
        : `${vs} now has to **start by ${discordTime(a.playBy)}** (${discordTime(a.playBy, 'R')}).`,
      decision,
      '',
      'Captains and co-captains: agree on a time and propose it with **/schedule**.',
    )
  } else {
    const wins = Math.floor((m.bestOf ?? 3) / 2) + 1
    const loser = a.side === 'home' ? m.home : a.side === 'away' ? m.away : null
    const winner = a.side === 'home' ? m.away : a.side === 'away' ? m.home : null
    title = loser ? `Forfeit: ${loser.tag}` : 'Double forfeit'
    const lost = !loser || (forTeam !== null && forTeam.team.id === loser.id)
    color = forTeam === null ? undefined : lost ? HAL_LOSS : HAL_WIN
    lines.push(
      loser && winner
        ? `${vs}: staff recorded a forfeit by **${loser.name}**. **${winner.name}** wins ${wins}–0.`
        : `${vs}: staff recorded a **double forfeit**. Both teams lose 0–${wins}.`,
      decision,
    )
    if (a.overturned) lines.push('This replaces the earlier result.')
    if (forTeam && lost && m.stage !== 'preseason') {
      lines.push(
        '',
        forTeam.forfeits >= 2
          ? `This is **forfeit ${forTeam.forfeits}** for ${forTeam.team.name} this season. Under rule 12.2 a team with 2 forfeits is removed from the league; admins will be in touch.`
          : `This is forfeit ${forTeam.forfeits} of 2 for ${forTeam.team.name} this season. A second forfeit removes the team from the league (rule 12.2).`,
      )
    }
  }
  lines.push('', `[Match page](${url})`)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title, url, ...(color === undefined ? {} : { color }), description: lines.join('\n') })],
  }
}
