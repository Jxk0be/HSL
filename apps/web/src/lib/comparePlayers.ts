import { kd, type Breakdown, type NamedLine } from './playerStats'

/** One player's match line (player_match_history). */
export interface HistoryLine {
  matchId: string
  scheduledAt: string
  won: boolean | null
  kills: number
  deaths: number
  maps: number
}

export type Side = 'a' | 'b'

export interface CompareRow {
  label: string
  a: string
  b: string
  /** Which side the number favors; null for a tie, no data or a row that isn't better-or-worse. */
  better: Side | null
  /**
   * 0–1 share of the bar for side a (b is the rest); null hides the bar. The better side always gets
   * the bigger part: a's own number when higher is better, b's when lower is (deaths).
   */
  share: number | null
}

const pct = (part: number, whole: number) => (whole > 0 ? (part / whole) * 100 : null)
const fmtPct = (v: number | null) => (v == null ? '—' : `${Math.round(v)}%`)

function row(label: string, a: number | null, b: number | null, fmt: (v: number) => string, higher = true): CompareRow {
  const better = a == null || b == null || a === b ? null : (a > b) === higher ? 'a' : 'b'
  const share = a == null || b == null || a + b <= 0 ? null : (higher ? a : b) / (a + b)
  return { label, a: a == null ? '—' : fmt(a), b: b == null ? '—' : fmt(b), better, share }
}

/** The side-by-side numbers for two players' careers (or one season each). */
export function compareRows(a: Breakdown, b: Breakdown): CompareRow[] {
  const ca = a.career
  const cb = b.career
  const has = (c: Breakdown['career']) => c.maps > 0
  const n = (c: Breakdown['career'], v: number) => (has(c) ? v : null)
  return [
    row('K/D', n(ca, kd(ca.kills, ca.deaths)), n(cb, kd(cb.kills, cb.deaths)), (v) => v.toFixed(2)),
    row('Kills', n(ca, ca.kills), n(cb, cb.kills), String),
    row('Deaths', n(ca, ca.deaths), n(cb, cb.deaths), String, false),
    row('Kills per map', n(ca, ca.kills / Math.max(ca.maps, 1)), n(cb, cb.kills / Math.max(cb.maps, 1)), (v) => v.toFixed(1)),
    row('Maps', n(ca, ca.maps), n(cb, cb.maps), String),
    row('Map win %', has(ca) ? pct(ca.map_wins, ca.maps) : null, has(cb) ? pct(cb.map_wins, cb.maps) : null, (v) => fmtPct(v)),
    {
      ...row('Series win %', ca.matches ? pct(ca.wins, ca.wins + ca.losses) : null, cb.matches ? pct(cb.wins, cb.wins + cb.losses) : null, (v) => fmtPct(v)),
      a: ca.matches ? `${ca.wins}–${ca.losses}` : '—',
      b: cb.matches ? `${cb.wins}–${cb.losses}` : '—',
    },
    row('MVPs', n(ca, ca.mvps), n(cb, cb.mvps), String),
  ]
}

export interface ModeCompare {
  name: string
  a: NamedLine | null
  b: NamedLine | null
}

/** Modes or maps either player has played, by the most maps between them. */
export function compareLines(a: NamedLine[], b: NamedLine[]): ModeCompare[] {
  const names = [...new Set([...a.map((l) => l.name), ...b.map((l) => l.name)])]
  const total = (n: string) => (a.find((l) => l.name === n)?.maps ?? 0) + (b.find((l) => l.name === n)?.maps ?? 0)
  return names
    .sort((x, y) => total(y) - total(x) || x.localeCompare(y))
    .map((name) => ({ name, a: a.find((l) => l.name === name) ?? null, b: b.find((l) => l.name === name) ?? null }))
}

export interface SharedMatch {
  matchId: string
  scheduledAt: string
  a: { kills: number; deaths: number }
  b: { kills: number; deaths: number }
  /** Who won when they were on opposite teams. */
  winner: Side | null
}

export interface HeadToHead {
  /** Matches where both played, on opposite teams (both teams' results differ). */
  against: SharedMatch[]
  /** Matches where both played on the same team. */
  together: SharedMatch[]
  wins: Record<Side, number>
  /** Total kills and deaths in the matches against each other. */
  totals: Record<Side, { kills: number; deaths: number }>
}

/**
 * Matches both players have stats in. Their results tell the sides apart: a different result means
 * opposite teams, the same result the same team (a forfeit has no stats, so it never shows up).
 */
export function headToHead(a: HistoryLine[], b: HistoryLine[]): HeadToHead {
  const byId = new Map(b.map((l) => [l.matchId, l]))
  const out: HeadToHead = { against: [], together: [], wins: { a: 0, b: 0 }, totals: { a: { kills: 0, deaths: 0 }, b: { kills: 0, deaths: 0 } } }
  for (const la of a) {
    const lb = byId.get(la.matchId)
    if (!lb || la.won == null || lb.won == null) continue
    const opposite = la.won !== lb.won
    const m: SharedMatch = {
      matchId: la.matchId,
      scheduledAt: la.scheduledAt,
      a: { kills: la.kills, deaths: la.deaths },
      b: { kills: lb.kills, deaths: lb.deaths },
      winner: opposite ? (la.won ? 'a' : 'b') : null,
    }
    if (opposite) {
      out.against.push(m)
      out.wins[m.winner!]++
      for (const s of ['a', 'b'] as const) {
        out.totals[s].kills += m[s].kills
        out.totals[s].deaths += m[s].deaths
      }
    } else {
      out.together.push(m)
    }
  }
  const newest = (x: SharedMatch, y: SharedMatch) => Date.parse(y.scheduledAt) - Date.parse(x.scheduledAt)
  out.against.sort(newest)
  out.together.sort(newest)
  return out
}
