/**
 * Players checking in for themselves (matches with schedule_by): the live post in the matchup channel,
 * the reminders for a team short of 4, and the alert about someone who played without checking in.
 * Pure builders, tested in checkin_messages_test.ts; the I/O is in checkin_flow.ts. Matches without
 * schedule_by keep the captain's check-in (match_messages.ts).
 * Buttons: checkin:in:<matchId> / checkin:out:<matchId>
 */
import { withAdminPing } from './admin_alerts.ts'
import type { MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'
import { discordTime, matchDayWord, weekLabel, withMentions, type MsgMatch, type MsgTeam } from './match_messages.ts'

/** Players a team needs (mirrors team_checked_in). */
export const NEEDED = 4

export interface CheckinPerson {
  id: string
  team_id: string
  discord_username: string | null
  activision_id: string | null
  emergency: boolean
  checked_in: boolean
  at: string | null
  by_staff: boolean
}
/** checkin_state(match). */
export interface CheckinState {
  /** The match time in seconds: a new time is a new check-in. */
  key: number
  open: boolean
  status: string
  people: CheckinPerson[]
}

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }
const nameOf = (p: CheckinPerson) => (p.discord_username ?? p.activision_id ?? 'Player').replace(/([*_`~|\\])/g, '\\$1')
const matchUrl = (siteUrl: string, id: string) => `${siteUrl}/matches/${id}#check-in`

export const teamPeople = (s: CheckinState, teamId: string) => s.people.filter((p) => p.team_id === teamId)
export const checkedIn = (s: CheckinState, teamId: string) => teamPeople(s, teamId).filter((p) => p.checked_in)
export const isReady = (s: CheckinState, teamId: string) => checkedIn(s, teamId).length >= NEEDED

export const checkinButtons = (matchId: string) => ({
  type: 1,
  components: [
    { type: 2, style: 3, label: 'Check in', custom_id: `checkin:in:${matchId}` },
    { type: 2, style: 2, label: "I can't play", custom_id: `checkin:out:${matchId}` },
  ],
})

function teamField(s: CheckinState, t: MsgTeam) {
  const inside = checkedIn(s, t.id)
  const names = inside.map((p) => `✅ ${nameOf(p)}${p.emergency ? ' (emergency sub)' : ''}`)
  return {
    name: `${t.name} · ${inside.length} in${inside.length >= NEEDED ? '' : ` (needs ${NEEDED})`}`,
    value: (names.length ? names.join('\n') : 'Nobody yet').slice(0, 1024),
    inline: true,
  }
}

/** The one post per match time, redrawn on every change. */
export function checkinPost(m: MsgMatch, s: CheckinState, siteUrl: string): MessagePayload {
  const ready = isReady(s, m.home.id) && isReady(s, m.away.id)
  const over = ['forfeit', 'cancelled'].includes(s.status)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: s.open ? `Check in: ${m.home.tag} vs ${m.away.tag}` : `Check-in closed: ${m.home.tag} vs ${m.away.tag}`,
        url: matchUrl(siteUrl, m.id),
        ...(ready ? { color: HAL_WIN } : {}),
        description: s.open
          ? [
              `Match: ${discordTime(m.scheduledAt)} (${discordTime(m.scheduledAt, 'R')}). Check-in closes when it starts.`,
              `**Every player presses Check in for themselves.** Each team needs at least ${NEEDED}, and only players who are checked in can play or sub in, so subs should check in too.`,
            ].join('\n')
          : over
            ? 'This match won’t be played.'
            : 'Only these players can play. Someone missing? Only Staff can add them now.',
        ...(over ? {} : { fields: [teamField(s, m.home), teamField(s, m.away)] }),
      }),
    ],
    components: s.open ? [checkinButtons(m.id)] : [],
  }
}

/** The post of an earlier match time. */
export const movedPost = (): MessagePayload => ({
  allowed_mentions: NO_PINGS,
  embeds: [halEmbed({ title: 'Check-in started over', description: 'The match has a new time, so everyone checks in again in the newer post.' })],
  components: [],
})

/** The private answer to a button. */
export function checkinReply(r: { checked_in: boolean; count: number }): string {
  const team = r.count >= NEEDED ? `Your team has ${r.count} players in.` : `Your team has ${r.count} of the ${NEEDED} players it needs.`
  return r.checked_in
    ? `You're checked in. ${team} If the match gets a new time, you'll have to check in again.`
    : `You're not checked in, so you can't play in this match. ${team} You can check in again until it starts.`
}

/** 24 hours and 1 hour before, in the team channel. A team short of 4 pings whoever isn't in yet. */
export function checkinReminder(m: MsgMatch, teamId: string, s: CheckinState, discordIds: Map<string, string>, hoursBefore: 24 | 1, siteUrl: string, now: number = Date.now()): MessagePayload {
  const opp = m.home.id === teamId ? m.away : m.home
  const n = checkedIn(s, teamId).length
  const missing = teamPeople(s, teamId).filter((p) => !p.checked_in)
  const short = n < NEEDED
  const payload: MessagePayload = {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: hoursBefore === 24 ? `Match ${matchDayWord(m.scheduledAt, now)} vs ${opp.name}` : `Match in 1 hour vs ${opp.name}`,
        url: matchUrl(siteUrl, m.id),
        ...(short ? { color: HAL_LOSS } : {}),
        description: [
          `**${weekLabel(m.week)}** · ${discordTime(m.scheduledAt)} (${discordTime(m.scheduledAt, 'R')})`,
          '',
          short ? `**Only ${n} of the ${NEEDED} players you need are checked in.**` : `**${n} players are checked in**, so your team is ready.`,
          ...(missing.length ? [`Not checked in: ${missing.map(nameOf).join(', ')}`] : []),
          'Every player who might play or sub in checks in for themselves, before the match starts.',
        ].join('\n'),
      }),
    ],
    components: [checkinButtons(m.id)],
  }
  return short ? withMentions(payload, missing.map((p) => discordIds.get(p.id)).filter((x): x is string => Boolean(x))) : payload
}

/** The match started with fewer than 4 in. */
export function shortAtStart(m: MsgMatch, teamId: string, count: number, captainDiscordIds: string[], siteUrl: string): MessagePayload {
  const opp = m.home.id === teamId ? m.away : m.home
  return withMentions(
    {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: `Only ${count} of ${NEEDED} players checked in`,
          url: matchUrl(siteUrl, m.id),
          color: HAL_LOSS,
          description: `Your match vs **${opp.name}** has started and check-in is closed. Only Staff can add a player now, so ask them right away. They've been told. From 15 minutes after the match time the other captain can report a no-show, which is a series forfeit.`,
        }),
      ],
    },
    captainDiscordIds,
  )
}

export function adminShortAtStart(m: MsgMatch, teams: { team: MsgTeam; count: number }[], siteUrl: string, staffRole: string | null): MessagePayload {
  return withAdminPing(
    {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: `Short at the start: ${m.home.tag} vs ${m.away.tag}`,
          url: matchUrl(siteUrl, m.id),
          color: HAL_LOSS,
          description: [
            ...teams.map((t) => `**${t.team.name}** has ${t.count} of ${NEEDED} players checked in.`),
            'If someone is there and ready, add them under **Check-in** on the match page. From 15 minutes after the start the other captain can report a no-show, which you can overturn there.',
          ].join('\n'),
        }),
      ],
    },
    staffRole,
  )
}

export interface UncheckedPlayer {
  name: string
  team_id: string
  maps: number[]
}

/** #admin-only: the stat sheet has players who weren't checked in. Edited once that's settled. */
export function uncheckedAlert(m: MsgMatch, players: readonly UncheckedPlayer[], siteUrl: string, staffRole: string | null): MessagePayload {
  const url = matchUrl(siteUrl, m.id)
  if (!players.length) {
    return {
      content: '',
      allowed_mentions: NO_PINGS,
      embeds: [halEmbed({ title: `Settled: ${m.home.tag} vs ${m.away.tag}`, url, color: HAL_WIN, description: 'Everyone on the stat sheet is checked in now.' })],
    }
  }
  const tag = (id: string) => (id === m.home.id ? m.home.tag : m.away.tag)
  const lines = players.map((p) => `• **${p.name.replace(/([*_`~|\\])/g, '\\$1')}** [${tag(p.team_id)}] · map ${p.maps.join(', ')}`)
  return withAdminPing(
    {
      allowed_mentions: NO_PINGS,
      embeds: [
        halEmbed({
          title: `Played without checking in: ${m.home.tag} vs ${m.away.tag}`,
          url,
          color: HAL_LOSS,
          description: [
            `The caster's stat sheet for ${weekLabel(m.week).toLowerCase()} has ${players.length === 1 ? 'a player who wasn’t' : 'players who weren’t'} checked in:`,
            ...lines,
            '',
            'If it was fine, add them under **Check-in** on the match page. Otherwise it’s a Staff decision.',
          ].join('\n'),
        }),
      ],
    },
    staffRole,
  )
}
