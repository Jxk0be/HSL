/**
 * Availability poll (pure; tested in availability_messages_test.ts): which hours the two teams can play a
 * match that has no agreed time. A helper only: captains still set the time with a proposal.
 * Buttons and selects:
 *   avail:day:<matchId>:<date>      on the post: opens that day's hours, only for you
 *   avail:go:<matchId>:<date>       in that private reply: another day, in the same reply
 *   avail:hours:<matchId>:<date>    the hours select
 *   avail:propose:<matchId>:<unix>  a best time: a captain proposes it like /schedule
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed, noticeEmbed } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import { timeLabel } from './matchup_messages.ts'
import { dayLabel, LEAGUE_TZ, zonedDate, zonedTime } from './time.ts'

type Sides = { home: number; away: number }
/** public.availability_state(match). Days and hours are league time. */
export interface PollState {
  open: boolean
  slots: ({ day: string; at: string } & Sides)[]
  best: string[]
  players: Sides
  answered: Sides
  people: { id: string; slots: string[] }[]
}
export interface PollMatch {
  id: string
  home: { tag: string }
  away: { tag: string }
}

const NO_PINGS = { parse: [] as [] }
const ms = (iso: string) => new Date(iso).getTime()
const row = (components: unknown[]) => ({ type: 1, components })
const days = (s: PollState) => [...new Set(s.slots.map((x) => x.day))]

function dayRows(matchId: string, s: PollState, action: 'day' | 'go', current?: string) {
  const buttons = days(s).map((d) => ({ type: 2, style: d === current ? 1 : 2, label: dayLabel(d), custom_id: `avail:${action}:${matchId}:${d}` }))
  const rows: unknown[] = []
  for (let i = 0; i < buttons.length; i += 5) rows.push(row(buttons.slice(i, i + 5)))
  return rows
}

/** "Tue, Jan 12, 8:00 PM ET" for a button. */
export const slotLabel = (at: string) => `${dayLabel(zonedDate(at, LEAGUE_TZ))}, ${timeLabel(zonedTime(at, LEAGUE_TZ))}`

/** The poll in the matchup channel. */
export function pollMessage(m: PollMatch, s: PollState, siteUrl: string): MessagePayload {
  const url = `${siteUrl}/matches/${m.id}#availability`
  const lines = [
    'Pick a day, then tick every hour you could start. Change it any time.',
    'This only helps you find a time: the match is set when a captain proposes one and the other accepts.',
    '',
    `Answered: **${m.home.tag}** ${s.answered.home} of ${s.players.home} · **${m.away.tag}** ${s.answered.away} of ${s.players.away}`,
  ]
  const fields: { name: string; value: string }[] = []
  const at = (iso: string) => s.slots.find((x) => ms(x.at) === ms(iso))
  if (s.best.length) {
    const best = s.best.map((iso) => {
      const c = at(iso)
      return `**${discordTime(iso)}**${c ? ` · ${m.home.tag} ${c.home}, ${m.away.tag} ${c.away}` : ''}`
    })
    fields.push({ name: 'Best times', value: `${best.join('\n')}\nCaptains: press one below to propose it.` })
  } else if (s.answered.home + s.answered.away > 0) {
    fields.push({ name: 'Best times', value: 'No time works for 4 on each team yet. Captains, work it out here.' })
  }
  for (const d of days(s)) {
    const picked = s.slots.filter((x) => x.day === d && x.home + x.away > 0)
    if (picked.length) fields.push({ name: `${dayLabel(d)} (${m.home.tag}–${m.away.tag})`, value: picked.map((x) => `${discordTime(x.at, 't')} **${x.home}–${x.away}**`).join(' · ') })
  }
  const propose = s.best.map((iso) => ({ type: 2, style: 3, label: `Propose ${slotLabel(iso)}`, custom_id: `avail:propose:${m.id}:${ms(iso) / 1000}` }))
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title: `When can you play? ${m.home.tag} vs ${m.away.tag}`, url, description: lines.join('\n'), fields })],
    components: [...dayRows(m.id, s, 'day'), ...(propose.length ? [row(propose)] : [])],
  }
}

export function pollClosedMessage(m: PollMatch): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title: `When can you play? ${m.home.tag} vs ${m.away.tag}`, description: 'This poll is closed.' })],
    components: [],
  }
}

/** The private reply: one day's hours, with your earlier answer ticked. `saved` after a change. */
export function dayMessage(matchId: string, s: PollState, userId: string, day: string, saved = false): MessagePayload {
  const offered = s.slots.filter((x) => x.day === day)
  const mine = new Set((s.people.find((p) => p.id === userId)?.slots ?? []).map(ms))
  if (!offered.length) return { embeds: [noticeEmbed('No hours are left on that day. Pick another one.', 'error')], components: dayRows(matchId, s, 'go') }
  const ticked = offered.filter((x) => mine.has(ms(x.at)))
  const what = ticked.length ? ticked.map((x) => timeLabel(zonedTime(x.at, LEAGUE_TZ)).replace(':00', '').replace(' ET', '')).join(', ') : 'no hours'
  return {
    embeds: [noticeEmbed(saved ? `Saved **${dayLabel(day)}**: ${what}. Pick another day, or you're done.` : `**${dayLabel(day)}**: tick every hour you could start (Eastern).`, saved ? 'success' : 'info')],
    components: [
      row([
        {
          type: 3,
          custom_id: `avail:hours:${matchId}:${day}`,
          placeholder: 'Hours you can start (Eastern)',
          min_values: 0,
          max_values: offered.length,
          options: offered.map((x) => ({ label: timeLabel(zonedTime(x.at, LEAGUE_TZ)), value: String(ms(x.at) / 1000), default: mine.has(ms(x.at)) })),
        },
      ]),
      ...dayRows(matchId, s, 'go', day),
    ],
  }
}
