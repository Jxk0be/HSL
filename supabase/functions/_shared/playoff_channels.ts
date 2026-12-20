/**
 * Playoff channels (owner, Dec 10, 2026). Pure builders and timing rules, tested in
 * playoff_channels_test.ts; the I/O is in matchday_flow.ts.
 *  - One matchup channel per playoff match, opened as soon as the match exists (both teams known:
 *    the quarterfinals when the bracket is made, later rounds the moment the round before ends),
 *    in the "Playoffs" category. It is archived like any match channel once the match is settled
 *    (a team advanced, or an overturned result canceled it).
 *  - One #playoff-general channel per bracket (one per division with 2+ divisions) for its playoff
 *    teams, HSL Staff and HSL Caster, opened when the bracket exists and deleted by the season cleanup.
 */
import type { MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import { boldText } from '../discord-sync/plan.ts'
import { OPEN_UNTIL, PLAYOFF_CATEGORY } from './matchday_messages.ts'

export { PLAYOFF_CATEGORY }
export const GENERAL_CHANNEL_NAME = 'playoff-general'
/** discord_boards family for the general channel: `playoffgen:<season>`, or `playoffgen:<season>:<division>` with 2+ divisions. */
export const GENERAL_FAMILY = 'playoffgen'
export const generalKey = (seasonId: string, divisionId?: string | null) => [GENERAL_FAMILY, seasonId, divisionId].filter(Boolean).join(':')
/** "playoff-general", or "playoff-general-hsl-genesis". */
export const generalChannelName = (division?: string | null) =>
  division ? `${GENERAL_CHANNEL_NAME}-${division.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')}` : GENERAL_CHANNEL_NAME

export interface PlayoffTeam {
  id: string
  name: string
  tag: string
}

/** Open from the moment the match exists until it's long over (the bot was down). */
export function shouldOpenPlayoff(scheduledAt: string, now: number): boolean {
  return now < new Date(scheduledAt).getTime() + OPEN_UNTIL
}

const SLOT_TITLES: Record<string, string> = { F: 'Final' }
/** "Quarterfinal 1", "Semifinal 2", "Final" (old slot names pass through). */
export function slotTitle(slot: string | null, round: number | null): string {
  if (!slot) return `Playoffs round ${round ?? 1}`
  if (SLOT_TITLES[slot]) return SLOT_TITLES[slot]!
  const m = slot.match(/^(QF|SF)(\d)$/)
  if (m) return `${m[1] === 'QF' ? 'Quarterfinal' : 'Semifinal'} ${m[2]}`
  return slot
}

const slug = (s: string) =>
  s
    .normalize('NFKD')
    .replace(/[^A-Za-z0-9]+/g, '')
    .slice(0, 12)

/** "QF1-𝗘𝗩𝗔𝗣-vs-𝗗𝗘𝗦", "F-𝗦𝗡𝗧-vs-𝗚𝗕" (bold keeps the tags' capitals). */
export function playoffChannelName(slot: string | null, round: number | null, home: PlayoffTeam, away: PlayoffTeam): string {
  const tag = (t: PlayoffTeam) => boldText(slug(t.tag) || 'team')
  return `${slot ?? `P${round ?? 1}`}-${tag(home)}-vs-${tag(away)}`
}

/**
 * A playoff match channel was made for another pair: a result overturned upstream re-paired the match
 * in place (playoff_advance), so one of its two team roles has no overwrite on the channel. Unknown
 * overwrites (an older read) or a team without a role yet never count as a change.
 */
export function playoffPairChanged(
  overwrites: { id: string; type: number }[] | undefined,
  homeRoleId: string | null,
  awayRoleId: string | null,
): boolean {
  if (!overwrites || !homeRoleId || !awayRoleId) return false
  const roles = new Set(overwrites.filter((o) => o.type === 0).map((o) => o.id))
  return !roles.has(homeRoleId) || !roles.has(awayRoleId)
}

/** "Hardpoint → Search & Destroy → Hijack"; empty when no map has a fixed mode. */
export const modeOrderText = (modes: (string | null)[]) => modes.map((m) => m ?? 'Any mode').join(' → ')

export function playoffIntro(
  m: { id: string; slot: string | null; round: number | null; bestOf: number; scheduledAt: string; playBy?: string | null; home: PlayoffTeam; away: PlayoffTeam; modes: (string | null)[] },
  siteUrl: string,
  now: number,
): MessagePayload {
  const title = slotTitle(m.slot, m.round)
  const when =
    new Date(m.scheduledAt).getTime() > now
      ? `Starts ${discordTime(m.scheduledAt)}.`
      : 'You play now: straight after the round before. Staff will call the match.'
  const order = m.modes.some(Boolean) ? `\nMode order: ${modeOrderText(m.modes)}.` : ''
  // Rounds 1 and 2: play_by is the latest time the teams can agree on (rule 6.8), an hour ahead at least.
  const schedule = m.playBy && Date.parse(m.playBy) > now + 3_600_000
    ? `**Want another time?** A captain or co-captain proposes it here with **/schedule** or on the [match page](${siteUrl}/matches/${m.id}), and the other team's captain presses Accept. The latest you can pick is ${discordTime(m.playBy)}. If you don't agree on one, the time above stands. If you play before the playoff night, report the score with **/report**.\n\n`
    : ''
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: `${title}: ${m.home.name} vs ${m.away.name}`,
        url: `${siteUrl}/matches/${m.id}`,
        description:
          `Best of ${m.bestOf}. ${m.home.name} is the higher seed: home, and picks the first map.${order}\n${when}\n\n` +
          schedule +
          'Use this channel for lobbies, invites and anything both teams need before and during the series. Lose and you are out; the winner moves on and this channel is archived once the result is in.\n\n' +
          "• Only players on your team's roster on the site who played at least 1 regular-season match for your team can play (5.6).\n" +
          `• Staff score each match on the [bracket](${siteUrl}/playoffs) as it ends.\n` +
          '• Problem with the other team? Tell staff here, or captains use `/dispute`.',
      }),
    ],
  }
}

/** Changes whenever the 8 teams' roles change (new seeds, a role made again), so access is redone. */
export const generalAccessHash = (roleIds: string[]) => [...roleIds].sort().join(',')

export function generalIntro(
  o: { seasonName: string; seeds: PlayoffTeam[]; start: string | null; startBy: string | null },
  siteUrl: string,
): MessagePayload {
  const seed = (n: number) => {
    const t = o.seeds[n - 1]
    return t ? `${n}. ${t.name} [${t.tag}]` : `${n}. ?`
  }
  // Fewer than 8 teams (a small division): the seeds without an opponent start in the semifinals.
  const size = o.seeds.length
  const all: [number, number][] = [[1, 8], [4, 5], [2, 7], [3, 6]]
  const pairs = all.filter(([, b]) => b <= size)
  const byes = all.filter(([, b]) => b > size).map(([a]) => o.seeds[a - 1]?.tag ?? String(a))
  const pairLine = ([a, b]: [number, number]) => `${o.seeds[a - 1]?.tag ?? a} v ${o.seeds[b - 1]?.tag ?? b}`
  const night = o.start
    ? `Round 1 starts ${discordTime(o.start)}${o.startBy ? ` and must start by ${discordTime(o.startBy)}` : ''}. The two teams in a round 1 or 2 match can agree on another time, up to 6 PM ET that day, with **/schedule** in their matchup channel or on the match page.`
    : 'The playoff night is on the bracket.'
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: `${o.seasonName} playoffs`,
        url: `${siteUrl}/playoffs`,
        description:
          `Welcome to the playoffs. This channel is for all ${size} teams and staff: questions, announcements and anything for the whole night.\n\n` +
          `**Seeds**\n${Array.from({ length: size }, (_, i) => seed(i + 1)).join('\n')}\n\n` +
          (pairs.length ? `**Quarterfinals:** ${pairs.map(pairLine).join(', ')}\n` : '') +
          (byes.length ? `**Straight to the semifinals:** ${byes.join(', ')}\n` : '') +
          `${night}\n\n` +
          'Each series gets its own matchup channel when both teams are known; later rounds are played straight after the round before. Quarterfinals are best of 3, semifinals best of 5 and the final best of 7.\n\n' +
          "**Who can play:** only players on their team's roster on the site who played at least 1 regular-season match for that team (5.6).\n\n" +
          `[Live bracket](${siteUrl}/playoffs)`,
      }),
    ],
  }
}
