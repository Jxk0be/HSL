/**
 * Season award posts: when one is due and what it says. Pure (tested in award_messages_test.ts); I/O in
 * award_flow.ts. No pings.
 */
import type { MessagePayload } from './discord.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { halEmbed } from './embeds.ts'

const GOLD = 0xd5a945
const LAST_DAY_MS = 24 * 3600_000
/** Winners aren't announced if this much time passed (the bot was down, or a tie took that long to settle). */
const RESULT_GRACE_MS = 14 * 24 * 3600_000

/** Ballot order and labels (mirrors AWARDS in apps/web/src/lib/awards.ts). */
const AWARDS: readonly [string, string][] = [
  ['mvp', 'MVP'],
  ['best_captain', 'Best Captain'],
  ['most_improved', 'Most Improved'],
  ['best_sub', 'Best Sub'],
  ['all_hsl', 'All-HSL Team'],
  ['caster', 'Caster of the Season'],
]

export type AwardPost = 'open' | 'last_day' | 'winners'
export interface AwardWinnerLine {
  category: string
  division_name: string | null
  name: string
  team_tag: string | null
}

/** The one post that fits this moment. Winners wait until no tie is left for an Admin. */
export function awardPost(closesAt: string, tied: boolean, now: Date): AwardPost | null {
  const left = Date.parse(closesAt) - now.getTime()
  if (left > LAST_DAY_MS) return 'open'
  if (left > 0) return 'last_day'
  return tied || left < -RESULT_GRACE_MS ? null : 'winners'
}

const gamertag = (name: string) => escapeMarkdown(name.replace(/#\d+$/, ''))

function post(title: string, lines: (string | null)[], button: string, url: string, now: Date): MessagePayload {
  return {
    allowed_mentions: { parse: [] },
    embeds: [halEmbed({ title, url, description: lines.filter(Boolean).join('\n\n'), color: GOLD }, now)],
    components: [{ type: 1, components: [{ type: 2, style: 5, label: button, url }] }],
  }
}

/** Null when there's nothing to say (nobody voted). */
export function awardMessage(
  kind: AwardPost,
  d: { season: string; seasonId: string; closesAt: string; ballots: number; winners: readonly AwardWinnerLine[]; siteUrl: string },
  now = new Date(),
): MessagePayload | null {
  const url = `${d.siteUrl}/awards?season=${d.seasonId}`
  const unix = Math.floor(Date.parse(d.closesAt) / 1000)
  const closes = `Voting closes <t:${unix}:F> (<t:${unix}:R>).`
  if (kind === 'open') {
    return post(
      `Vote for the ${d.season} awards`,
      ['MVP, Best Captain, Most Improved, Best Sub, the All-HSL Team and Caster of the Season. Everyone who played a map this season gets one ballot.', closes],
      'Vote now',
      url,
      now,
    )
  }
  if (kind === 'last_day') {
    const inSoFar = d.ballots ? `${d.ballots} ${d.ballots === 1 ? 'ballot is' : 'ballots are'} in so far.` : null
    return post(`Last day to vote for the ${d.season} awards`, [inSoFar, closes], 'Vote now', url, now)
  }
  if (!d.winners.length) return null
  const groups = new Map<string, { label: string; names: string[] }>()
  for (const [key, label] of AWARDS) {
    for (const w of d.winners.filter((x) => x.category === key)) {
      const id = `${key}:${w.division_name ?? ''}`
      const g = groups.get(id) ?? { label: [w.division_name && escapeMarkdown(w.division_name), label].filter(Boolean).join(' '), names: [] }
      g.names.push(`**${gamertag(w.name)}**${w.team_tag && key !== 'caster' ? ` [${w.team_tag}]` : ''}`)
      groups.set(id, g)
    }
  }
  const list = [...groups.values()].map((g) => `${g.label}: ${g.names.join(', ')}`).join('\n')
  return post(`The ${d.season} award winners`, [list, 'Voted by the players.'], 'See the results', url, now)
}
