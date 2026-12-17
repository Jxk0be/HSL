/**
 * /stats and /standings replies. Pure (tested in stats_messages_test.ts); the reads are in
 * discord-interactions/stats.ts. Stats are caster stats, regular season apart from playoffs, ranked
 * like the site's leaderboard (minMapsToRank in apps/web/src/lib/leaderboard.ts).
 */
import type { Embed, MessagePayload } from './discord.ts'
import { halEmbed } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'
import { standingsTable, type StandingRow } from './boards.ts'

export interface StatLine {
  player_key: string
  user_id: string | null
  name: string
  team_name: string | null
  team_tag: string | null
  maps_played: number
  kills: number
  deaths: number
  kd: number
  map_wins: number
  win_pct: number
}

export interface Career {
  maps: number
  kills: number
  deaths: number
  wins: number
  losses: number
  mvps: number
  seasons: number
}

/** Same as the site: half the most maps anyone has played, rounded up, never more than 5. */
export const ALWAYS_RANKED_MAPS = 5
export function minMapsToRank(rows: readonly { maps_played: number }[]): number {
  const most = rows.reduce((m, r) => Math.max(m, r.maps_played), 0)
  return Math.min(ALWAYS_RANKED_MAPS, Math.ceil(most / 2))
}

/** The player's K/D rank among ranked players (ties in K/D go to kills), or null if not ranked. */
export function kdRank(rows: readonly StatLine[], key: string): { rank: number; of: number; minMaps: number } | null {
  const minMaps = minMapsToRank(rows)
  const ranked = rows.filter((r) => r.maps_played >= minMaps && r.maps_played > 0).sort((a, b) => b.kd - a.kd || b.kills - a.kills)
  const i = ranked.findIndex((r) => r.player_key === key)
  return i < 0 ? null : { rank: i + 1, of: ranked.length, minMaps }
}

const kd = (k: number, d: number) => (d === 0 ? k : k / d).toFixed(2)

function seasonValue(line: StatLine, rank: { rank: number; of: number } | null, minMaps: number | null): string {
  const parts = [
    `**${kd(line.kills, line.deaths)} K/D** · ${line.kills} kills · ${line.deaths} deaths`,
    `${line.maps_played} ${line.maps_played === 1 ? 'map' : 'maps'} · ${line.map_wins} won (${line.win_pct.toFixed(1)}%)`,
  ]
  if (rank) parts.push(`**#${rank.rank}** of ${rank.of} by K/D`)
  else if (minMaps) parts.push(`Not ranked yet (needs ${minMaps} maps)`)
  return parts.join('\n')
}

export function statsMessage(
  d: {
    name: string
    profileId: string | null
    seasonName: string
    regular: StatLine | null
    regularRank: { rank: number; of: number; minMaps: number } | null
    minMaps: number
    playoff: StatLine | null
    career: Career | null
  },
  siteUrl: string,
): MessagePayload {
  const name = escapeMarkdown(d.name)
  const line = d.regular ?? d.playoff
  const fields: Embed['fields'] = []
  if (d.regular) fields.push({ name: `${d.seasonName} · regular season`, value: seasonValue(d.regular, d.regularRank, d.minMaps) })
  if (d.playoff) fields.push({ name: `${d.seasonName} · playoffs`, value: seasonValue(d.playoff, null, null) })
  if (d.career && d.career.maps > 0) {
    fields.push({
      name: 'Career',
      value:
        `**${kd(d.career.kills, d.career.deaths)} K/D** · ${d.career.kills} kills · ${d.career.maps} maps\n` +
        `Series ${d.career.wins}–${d.career.losses} · ${d.career.mvps} MVP${d.career.mvps === 1 ? '' : 's'} · ${d.career.seasons} season${d.career.seasons === 1 ? '' : 's'}`,
    })
  }
  const team = line?.team_name ? `${escapeMarkdown(line.team_name)}${line.team_tag ? ` [${escapeMarkdown(line.team_tag)}]` : ''}` : null
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: d.name,
        url: d.profileId ? `${siteUrl}/players/${d.profileId}` : undefined,
        description: fields.length
          ? team
            ? `Plays for **${team}**. Caster stats from confirmed matches.`
            : 'Caster stats from confirmed matches.'
          : `No stats for **${name}** in ${escapeMarkdown(d.seasonName)} yet. They show up once casters enter a confirmed match.`,
        fields: fields.length ? fields : undefined,
      }),
    ],
  }
}

export function standingsMessage(
  d: { seasonName: string; playoffTeams: number | null; divisions: { name: string; rows: StandingRow[] }[] },
  siteUrl: string,
): MessagePayload {
  const multi = d.divisions.length > 1
  const embeds = d.divisions.map((div) =>
    halEmbed({
      title: multi ? `${d.seasonName} · ${div.name}` : `${d.seasonName} standings`,
      url: `${siteUrl}/standings`,
      description: div.rows.length
        ? `${standingsTable(div.rows, d.playoffTeams)}${d.playoffTeams ? `Top ${d.playoffTeams} make the playoffs (line above). Ranked by series win %.` : 'Ranked by series win %.'}`
        : 'No teams yet.',
    }),
  )
  return {
    allowed_mentions: { parse: [] },
    embeds: embeds.length ? embeds.slice(0, 10) : [halEmbed({ title: `${d.seasonName} standings`, description: 'No standings yet.' })],
  }
}
