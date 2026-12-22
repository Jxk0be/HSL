/** The player page's Trophy case: one trophy per season won. Pure, tested in __tests__/trophies.spec.ts. */

export interface TitleRow {
  season_id: string | null
  team_id: string | null
}
/** One of the player's roster spots, with its team and season. */
export interface RosterSpot {
  left_at: string | null
  team: { id: string; name: string; tag: string; logo_url: string | null }
  season: { id: string; name: string; ended_at: string | null }
}
/** What the Hall of Champions knows about a title. */
export interface TitleDetail {
  season_id: string
  team_id: string
  division_name: string | null
  opponent_name: string
  champion_series: number
  opponent_series: number
  final_at: string
}
export interface SeasonTrophy {
  key: string
  seasonId: string
  seasonName: string
  /** "Season 1 champion", with the division when the season had several champions. */
  title: string
  team: { id: string; name: string; tag: string; logoUrl: string | null }
  final: { opponent: string; score: string; at: string } | null
}

/**
 * The seasons a player won, newest first. They need to be on the champion's roster when the season ended,
 * the same rule as the Champion achievement and the championship XP.
 */
export function seasonTrophies(spots: RosterSpot[], titles: TitleRow[], details: TitleDetail[]): SeasonTrophy[] {
  const won = new Map<string, RosterSpot>()
  for (const s of spots) {
    if (!titles.some((t) => t.season_id === s.season.id && t.team_id === s.team.id)) continue
    if (s.left_at && (!s.season.ended_at || Date.parse(s.left_at) < Date.parse(s.season.ended_at))) continue
    won.set(`${s.season.id}:${s.team.id}`, s)
  }
  return [...won]
    .sort(([, a], [, b]) => (b.season.ended_at ?? '').localeCompare(a.season.ended_at ?? ''))
    .map(([key, { team, season }]) => {
      const d = details.find((x) => x.season_id === season.id && x.team_id === team.id)
      const several = titles.filter((t) => t.season_id === season.id).length > 1
      return {
        key,
        seasonId: season.id,
        seasonName: season.name,
        title: `${season.name}${several && d?.division_name ? ` ${d.division_name}` : ''} champion`,
        team: { id: team.id, name: team.name, tag: team.tag, logoUrl: team.logo_url },
        final: d ? { opponent: d.opponent_name, score: `${d.champion_series}–${d.opponent_series}`, at: d.final_at } : null,
      }
    })
}
