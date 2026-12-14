/**
 * Turns a scoreboard the read-scoreboard function read off a screenshot into stat sheet lines.
 * Pure. Nothing here is trusted: the caster sees what to check, and saving is still up to them.
 *
 * Boards list the teams in lobby order, which says nothing about home and away, and their headers are
 * often wrong ("ALPHA", last week's team), so the sides come from which roster the names fit.
 */
import { SIDE_MAX, emptyLine, type Side, type StatLine } from './casterStats'
import { matchScore, normalize } from './siteSearch'

export interface BoardPlayer {
  name: string
  kills: number | null
  deaths: number | null
}
export interface BoardTeam {
  name: string | null
  score: number | null
  players: BoardPlayer[]
}
export interface Board {
  mode: string | null
  map: string | null
  teams: BoardTeam[]
}

export interface RosterName {
  key: string
  name: string
}
export interface SideRoster {
  tag: string
  name: string
  roster: RosterName[]
}

/** A row the caster should look at. `pick`: no player found. `check`: a likely but not exact match. */
export interface ReadItem {
  side: Side
  index: number
  board: string
  kind: 'pick' | 'check'
}
export interface BoardFill {
  home: StatLine[]
  away: StatLine[]
  items: ReadItem[]
  warnings: string[]
  /** The board's scores put on our sides. */
  scores: Record<Side, number | null>
}

/** "[GB]Xander" → "Xander", "glare#5860427" → "glare". */
export const bare = (s: string) => s.replace(/^\s*\[[^\]]{1,6}\]\s*(?=\S)/, '').replace(/#\d+$/, '')
const same = (a: string, b: string) => normalize(a) !== '' && normalize(a) === normalize(b)

/** How well a name on the board fits a player: 100 is the same name. */
export function nameScore(board: string, player: string): number {
  const a = bare(board)
  const b = bare(player)
  const score = Math.max(matchScore(a, b), matchScore(b, a))
  // "Ac" is inside "Oracle": names under 4 letters have to be the same.
  return score < 100 && Math.min(normalize(a).length, normalize(b).length) < 4 ? 0 : score
}
/** Only the same name, or one that starts with the other, goes in without a "check". */
const isSure = (score: number) => score >= 85

/** The name a player is remembered by after the caster picked them for an unknown board name. */
export const aliasKey = (board: string) => normalize(bare(board)) || board.trim().toLowerCase()
export type Aliases = Record<string, RosterName>

type Found = { player: RosterName; sure: boolean } | null

/** Best roster player per row, best fits first, nobody twice. */
function matchSide(rows: BoardPlayer[], roster: RosterName[], aliases: Aliases): { found: Found[]; score: number } {
  const found: Found[] = rows.map(() => null)
  const pairs = rows
    .flatMap((r, row) =>
      roster.map((player) => {
        const known = aliases[aliasKey(r.name)]?.key === player.key
        const score = nameScore(r.name, player.name)
        // An exact name beats a remembered one: two people can use the same name.
        return { row, player, score: known ? Math.max(score, 99) : score, sure: known || isSure(score) }
      }),
    )
    .filter((p) => p.score > 0)
    .sort((a, b) => b.score - a.score)
  const used = new Set<string>()
  let total = 0
  for (const p of pairs) {
    if (found[p.row] || used.has(p.player.key)) continue
    const tie = pairs.some((q) => q !== p && q.row === p.row && q.score === p.score && !used.has(q.player.key))
    found[p.row] = { player: p.player, sure: p.sure && !tie }
    used.add(p.player.key)
    total += p.score
  }
  return { found, score: total }
}

const headerScore = (team: BoardTeam | undefined, side: SideRoster) =>
  team?.name ? Math.max(matchScore(team.name, side.name), matchScore(side.name, team.name), same(team.name, side.tag) ? 100 : 0) / 2 : 0

export function fillFromBoard(board: Board, home: SideRoster, away: SideRoster, aliases: Aliases = {}): BoardFill {
  const [first, second] = board.teams
  const fit = (h: BoardTeam | undefined, a: BoardTeam | undefined) => {
    const hm = matchSide(h?.players ?? [], home.roster, aliases)
    const am = matchSide(a?.players ?? [], away.roster, aliases)
    return { home: h, away: a, hm, am, score: hm.score + am.score + headerScore(h, home) + headerScore(a, away) }
  }
  const asShown = fit(first, second)
  const swapped = fit(second, first)
  const best = swapped.score > asShown.score ? swapped : asShown

  const items: ReadItem[] = []
  const warnings: string[] = []
  if (asShown.score === swapped.score) {
    warnings.push(`Couldn’t tell which team is ${home.tag} and which is ${away.tag}. Make sure they aren’t swapped.`)
  }

  const lines = (side: Side, team: BoardTeam | undefined, found: Found[]): StatLine[] => {
    const rows = (team?.players ?? []).slice(0, SIDE_MAX).map((p, index) => {
      const f = found[index]
      if (!f?.sure) items.push({ side, index, board: p.name || '(no name)', kind: f ? 'check' : 'pick' })
      return { key: f?.player.key ?? '', name: f?.player.name ?? '', kills: p.kills, deaths: p.deaths }
    })
    const tag = side === 'home' ? home.tag : away.tag
    if (rows.length < SIDE_MAX) warnings.push(`Only ${rows.length} of 4 players found for ${tag}.`)
    if (rows.some((r) => r.kills == null)) warnings.push(`Some kills for ${tag} couldn’t be read. Type them in.`)
    if (rows.some((r) => r.deaths == null)) warnings.push(`This screenshot doesn’t show every death for ${tag}. Type them in.`)
    return [...rows, ...Array.from({ length: SIDE_MAX - rows.length }, emptyLine)]
  }
  return {
    home: lines('home', best.home, best.hm.found),
    away: lines('away', best.away, best.am.found),
    items,
    warnings,
    scores: { home: best.home?.score ?? null, away: best.away?.score ?? null },
  }
}

export interface ResultMap {
  number: number
  mode: string
  map: string
  homeScore: number | null
  awayScore: number | null
}

const words = (s: string | null) => normalize((s ?? '').replace(/&/g, ' and ').replace(/\bCDL\b/gi, ''))

/** The board's map is another one than this tab's: probably the wrong screenshot. Null when it fits. */
export function wrongMapWarning(board: Board, current: ResultMap | undefined, all: ResultMap[]): string | null {
  if (!current) return null
  // The reader sometimes swaps the two labels, so each is looked for in both.
  const seen = [words(board.mode), words(board.map)].filter(Boolean)
  const fits = (m: ResultMap) => seen.filter((s) => s === words(m.mode) || s === words(m.map)).length
  if (seen.length < 2 || fits(current) === 2) return null
  const shown = [board.mode, board.map].filter(Boolean).join(', ')
  const other = all.find((m) => m.number !== current.number && fits(m) === 2)
  return `This screenshot shows ${shown}${other ? `, which is Map ${other.number}` : ''}, but Map ${current.number} is ${current.mode} on ${current.map}. Is it the right one?`
}

/** The board's score isn't the result's: often a screenshot from before the map ended. */
export function scoreWarning(scores: Record<Side, number | null>, current: ResultMap | undefined, tags: Record<Side, string>): string | null {
  if (!current || current.homeScore == null || current.awayScore == null || scores.home == null || scores.away == null) return null
  if (scores.home === current.homeScore && scores.away === current.awayScore) return null
  return `The screenshot shows ${tags.home} ${scores.home}–${scores.away} ${tags.away}, but the result is ${current.homeScore}–${current.awayScore}. It may be from before the map ended.`
}
