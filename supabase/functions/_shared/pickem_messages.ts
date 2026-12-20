/**
 * Pick'em posts: when one is due and what it says. Pure (tested in pickem_messages_test.ts); I/O in
 * pickem_flow.ts. No pings: the point is a link back to /pickem.
 */
import type { MessagePayload } from './discord.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { halEmbed } from './embeds.ts'
import { addDays, mondayOf, zonedDate, zonedToUtc } from './time.ts'

const GOLD = 0xd5a945
const LAST_CALL_MS = 3 * 3600_000
const WEEKLY_POST_TIME = '10:00'
const LISTED = 5

/** The exclusive calling card each season's playoff winner gets (mirrors apps/web/src/config/pickem.ts). */
const PRIZE_CARDS: Record<string, string> = { 'Season 1': 'Season 1 Oracle' }

export type PlayoffPost = 'open' | 'last_call' | 'qf' | 'sf' | 'final'

export interface PickemMatch {
  stage: string
  week: number
  status: string
  scheduledAt: string
  slot: string | null
  winnerTeamId: string | null
  counted: boolean
}
export interface PickemLine {
  rank: number
  name: string
  points: number
}

/**
 * When the bracket really starts: its earliest match (its teams can agree on their own time), else
 * the night's start. Picks close then (pickem_bracket_open; roundOneStart on the site).
 */
export function roundOneStart(matches: readonly PickemMatch[], start: string): string {
  const times = matches.filter((m) => m.slot && m.status !== 'cancelled').map((m) => Date.parse(m.scheduledAt))
  return times.length ? new Date(Math.min(...times)).toISOString() : start
}

/** Quarterfinal slot → its lower seed: with fewer teams than that there's no match (a bye). */
const QUARTERFINALS: [string, number][] = [['QF1', 8], ['QF2', 5], ['QF3', 7], ['QF4', 6]]

/** The one playoff post that fits this moment; null between round 1 starting and its last result. `teams` = seeds. */
export function playoffPost(startAt: string, matches: readonly PickemMatch[], now: Date, teams = 8): PlayoffPost | null {
  const decided = (slots: string[]) =>
    slots.every((s) => matches.some((m) => m.slot === s && (m.status === 'confirmed' || m.status === 'forfeit') && m.winnerTeamId))
  if (decided(['F'])) return 'final'
  if (decided(['SF1', 'SF2'])) return 'sf'
  const quarterfinals = QUARTERFINALS.filter(([, seed]) => seed <= teams).map(([slot]) => slot)
  if (quarterfinals.length && decided(quarterfinals)) return 'qf'
  const left = Date.parse(startAt) - now.getTime()
  if (left <= 0 || matches.some((m) => m.slot && !['scheduled', 'checkin_open', 'cancelled'].includes(m.status))) return null
  return left <= LAST_CALL_MS ? 'last_call' : 'open'
}

/** The regular-season week to post about: this league week's, from Monday 10 AM, while a match is still open. */
export function weekToPost(matches: readonly PickemMatch[], now: Date, tz: string): number | null {
  const monday = mondayOf(zonedDate(now, tz))
  if (now < zonedToUtc(monday, WEEKLY_POST_TIME, tz)) return null
  const nextMonday = zonedToUtc(addDays(monday, 7), '00:00', tz)
  const weeks = matches
    .filter((m) => m.stage === 'regular' && m.counted && (m.status === 'scheduled' || m.status === 'checkin_open'))
    .filter((m) => new Date(m.scheduledAt) > now && new Date(m.scheduledAt) < nextMonday)
    .map((m) => m.week)
  return weeks.length ? Math.min(...weeks) : null
}

const gamertag = (name: string) => escapeMarkdown(name.replace(/#\d+$/, ''))
const points = (n: number) => `${n} ${n === 1 ? 'point' : 'points'}`
const board = (lines: readonly PickemLine[]) =>
  lines.slice(0, LISTED).map((l) => `${l.rank}. **${gamertag(l.name)}** · ${points(l.points)}`).join('\n')
const unix = (iso: string) => Math.floor(Date.parse(iso) / 1000)
const people = (n: number) => `${n} ${n === 1 ? 'person has' : 'people have'}`

function post(title: string, parts: (string | null)[], button: string, siteUrl: string, tab: string, now: Date): MessagePayload {
  const url = `${siteUrl}/pickem#${tab}`
  return {
    allowed_mentions: { parse: [] },
    embeds: [halEmbed({ title, url, description: parts.filter(Boolean).join('\n\n'), color: GOLD }, now)],
    components: [{ type: 1, components: [{ type: 2, style: 5, label: button, url }] }],
  }
}

/** Null when there's nothing worth saying (nobody played). */
export function playoffMessage(
  kind: PlayoffPost,
  d: { season: string; /** Only with 2+ divisions. */ division?: string | null; startAt: string; lines: readonly PickemLine[]; siteUrl: string },
  now = new Date(),
): MessagePayload | null {
  const send = (title: string, parts: (string | null)[], button: string) => post(d.division ? `${title} · ${d.division}` : title, parts, button, d.siteUrl, 'playoffs', now)
  const closes = `Picks close <t:${unix(d.startAt)}:R>, when round 1 starts (<t:${unix(d.startAt)}:F>).`
  const card = PRIZE_CARDS[d.season]
  const prize = card ? `The winner gets **${card}**, a calling card nobody else can have.` : null
  if (kind === 'open') {
    return send(
      "Playoff pick'em is open",
      ["Call every playoff match, quarterfinals to final. You don't need a team, just your Discord account.", prize, closes],
      'Make your picks',
    )
  }
  if (kind === 'last_call') {
    return send("Last call for playoff pick'em", [d.lines.length ? `${people(d.lines.length)} sent in a bracket.` : null, prize, closes], 'Make your picks')
  }
  if (!d.lines.length) return null
  if (kind !== 'final') {
    const title = kind === 'qf' ? "Pick'em after the quarterfinals" : "Pick'em after the semifinals"
    return send(title, [board(d.lines), kind === 'qf' ? 'Semifinals are worth 2 points each, the final 4.' : 'The final is worth 4 points.'], 'See the leaderboard')
  }
  const winners = d.lines.filter((l) => l.rank === 1).map((l) => gamertag(l.name))
  const first = winners[0]!
  const title = winners.length === 1 ? `${first} wins the playoff pick'em` : `${winners.length} people tie for first in the playoff pick'em`
  return send(title, [board(d.lines), card && winners.length === 1 ? `**${card}** goes to ${first}.` : null], 'See the leaderboard')
}

export function weekMessage(
  week: number,
  d: { lastWeek: readonly PickemLine[]; siteUrl: string },
  now = new Date(),
): MessagePayload {
  return post(
    `Week ${week} pick'em is open`,
    [
      'Pick the winner of each match this week. Each pick closes when its match starts.',
      d.lastWeek.length ? `Best of week ${week - 1}:\n${board(d.lastWeek.filter((l) => l.rank <= 3))}` : null,
    ],
    'Make your picks',
    d.siteUrl,
    'weekly',
    now,
  )
}
