/**
 * Map veto rules the site needs (pure, tested). The database runs the veto (veto_act, veto_tick);
 * this reads its rows, says whose turn it is and what's left, and mirrors veto_template_problem().
 */
export type VetoSide = 'A' | 'B'
/** 'last': the only map left in a mode, picked by nobody. 'control': the cutoff passed and one team chooses the rest. */
export type VetoAction = 'choose' | 'ban' | 'pick' | 'side' | 'last' | 'control'

export interface VetoTurn {
  /** Null for 'last' and 'control'. */
  team: VetoSide | null
  action: Exclude<VetoAction, 'choose'>
  modeId: string
  mode: string
  /** The map number a pick fills or a side is for; null for a ban. */
  map: number | null
}
export interface PoolMap {
  modeId: string
  mapId: string
  map: string
}
export interface LineupMap {
  number: number
  modeId: string
  mode: string
  mapId: string
  map: string
  /** Team id; empty for a mode's last map, which nobody picks. */
  pickedBy: string
  /** The team in the lobby's Team 1 slot; null until the side is chosen. */
  team1Id: string | null
}
export interface PlayedTurn {
  position: number
  /** Empty for 'last'. For 'control' it's the team that chooses from there. */
  teamId: string
  action: VetoAction
  modeId: string | null
  mapNumber: number | null
  mapId: string | null
  /** A/B, the map's name, or 1/2. */
  value: string
  auto: boolean
  byStaff: boolean
}
export interface Veto {
  matchId: string
  homeTeamId: string
  awayTeamId: string
  seconds: number
  turns: VetoTurn[]
  pool: PoolMap[]
  chooserTeamId: string
  coinFlip: boolean
  teamAId: string | null
  status: 'running' | 'done'
  /** 0 = Team A or B, then 1..n of turns. */
  position: number
  endsAt: string | null
  paused: boolean
  /** Regular season from Season 2 on: no clock per turn; each team's turn time counts until the cutoff. */
  early: EarlyVeto | null
  lineup: LineupMap[]
  played: PlayedTurn[]
}

export interface EarlyVeto {
  /** The team that used more turn time loses its turns here. */
  cutoffAt: string
  /** What's still open here is random. */
  randomAt: string
  homeSeconds: number
  awaySeconds: number
  /** Since when the running turn counts; null while paused or finished. */
  turnStartedAt: string | null
  /** The team that chooses everything since the cutoff. */
  controlTeamId: string | null
}

type Row = Record<string, unknown>
const list = (x: unknown) => (Array.isArray(x) ? (x as Row[]) : [])
const str = (x: unknown) => (typeof x === 'string' ? x : '')
const orNull = (x: unknown) => (typeof x === 'string' ? x : null)

export function toLineup(json: unknown): LineupMap[] {
  return list(json).map((x) => ({
    number: Number(x.number),
    modeId: str(x.mode_id),
    mode: str(x.mode),
    mapId: str(x.map_id),
    map: str(x.map),
    pickedBy: str(x.picked_by),
    team1Id: orNull(x.team1_id),
  }))
}

export function toVeto(row: Row, steps: Row[]): Veto {
  return {
    matchId: str(row.match_id),
    homeTeamId: str(row.home_team_id),
    awayTeamId: str(row.away_team_id),
    seconds: Number(row.seconds),
    turns: list(row.steps).map((x) => ({
      team: x.team === 'A' || x.team === 'B' ? x.team : null,
      action: x.action as VetoTurn['action'],
      modeId: str(x.mode_id),
      mode: str(x.mode),
      map: x.map == null ? null : Number(x.map),
    })),
    pool: list(row.pool).map((x) => ({ modeId: str(x.mode_id), mapId: str(x.map_id), map: str(x.map) })),
    chooserTeamId: str(row.chooser_team_id),
    coinFlip: row.coin_flip === true,
    teamAId: orNull(row.team_a_id),
    status: row.status === 'done' ? 'done' : 'running',
    position: Number(row.position),
    endsAt: orNull(row.step_ends_at),
    paused: row.paused_at != null,
    early: row.cutoff_at
      ? {
          cutoffAt: str(row.cutoff_at),
          randomAt: str(row.random_at),
          homeSeconds: Number(row.home_seconds),
          awaySeconds: Number(row.away_seconds),
          turnStartedAt: orNull(row.turn_started_at),
          controlTeamId: orNull(row.control_team_id),
        }
      : null,
    lineup: toLineup(row.lineup),
    played: steps
      .map((x) => ({
        position: Number(x.position),
        teamId: str(x.team_id),
        action: x.action as VetoAction,
        modeId: orNull(x.mode_id),
        mapNumber: x.map_number == null ? null : Number(x.map_number),
        mapId: orNull(x.map_id),
        value: str(x.value),
        auto: x.auto === true,
        byStaff: x.by_staff === true,
      }))
      .sort((a, b) => a.position - b.position),
  }
}

/** Who a turn belongs to (public.veto_turn_team). */
export function turnTeamId(v: Veto, position = v.position): string | null {
  if (v.early?.controlTeamId) return v.early.controlTeamId
  if (position === 0) return v.chooserTeamId
  const turn = v.turns[position - 1]
  if (!turn || !v.teamAId) return null
  if (turn.team === 'A') return v.teamAId
  return v.teamAId === v.homeTeamId ? v.awayTeamId : v.homeTeamId
}

export const currentTurn = (v: Veto): VetoTurn | null => (v.position === 0 ? null : (v.turns[v.position - 1] ?? null))
export const currentAction = (v: Veto): VetoAction => currentTurn(v)?.action ?? 'choose'

/** The maps of a mode, each with what already happened to it. */
export function modeBoard(v: Veto, modeId: string): (PoolMap & { used: PlayedTurn | null })[] {
  return v.pool
    .filter((p) => p.modeId === modeId)
    .map((p) => ({ ...p, used: v.played.find((x) => x.modeId === modeId && x.mapId === p.mapId && x.action !== 'side') ?? null }))
}

/** "Ban a Hardpoint map", "Pick map 2 (Hijack)", "Choose the side on map 1 (Sentry)". */
export function turnText(turn: VetoTurn | null, lineup: LineupMap[] = []): string {
  if (!turn) return 'Choose Team A or Team B'
  if (turn.action === 'ban') return `Ban a ${turn.mode} map`
  if (turn.action === 'pick') return `Pick map ${turn.map} (${turn.mode})`
  const map = lineup.find((l) => l.number === turn.map)
  return `Choose the side on map ${turn.map} (${map?.map ?? turn.mode})`
}

/** "banned Sentry", "picked Lotus as map 2", "took Team 1 on map 1", "chose to be Team A". */
export function playedText(p: PlayedTurn): string {
  if (p.action === 'choose') return `chose to be Team ${p.value}`
  if (p.action === 'ban') return `banned ${p.value}`
  if (p.action === 'pick') return `picked ${p.value} as map ${p.mapNumber}`
  if (p.action === 'last') return `${p.value} is map ${p.mapNumber}, the last one left`
  if (p.action === 'control') return 'chooses the rest: time ran out'
  return `took Team ${p.value} on map ${p.mapNumber}`
}

/** A countdown of any length: "2d 4h", "3h 12m", "4:05". */
export function clockText(seconds: number): string {
  if (seconds >= 86_400) return `${Math.floor(seconds / 86_400)}d ${Math.floor((seconds % 86_400) / 3600)}h`
  if (seconds >= 3600) return `${Math.floor(seconds / 3600)}h ${Math.floor((seconds % 3600) / 60)}m`
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
}
/** Seconds each team has spent on its turns, the running one included. */
export function turnTime(v: Veto, now: number): { home: number; away: number } {
  const e = v.early
  if (!e) return { home: 0, away: 0 }
  const on = v.status === 'running' && e.turnStartedAt && !e.controlTeamId ? Math.max(0, Math.floor((now - new Date(e.turnStartedAt).getTime()) / 1000)) : 0
  const up = turnTeamId(v)
  return { home: e.homeSeconds + (up === v.homeTeamId ? on : 0), away: e.awaySeconds + (up === v.awayTeamId ? on : 0) }
}

const numbers = (xs: number[]) => (xs.length < 2 ? xs.join('') : `${xs.slice(0, -1).join(', ')} and ${xs[xs.length - 1]}`)
const mapsWord = (xs: number[]) => `map${xs.length === 1 ? '' : 's'} ${numbers(xs)}`
/** What being Team A or B means: "Picks map 1. Chooses the side on maps 2 and 3." */
export function sideSummary(turns: Pick<VetoTurn, 'team' | 'action' | 'map'>[], team: VetoSide): string {
  const of = (action: string) => turns.filter((t) => t.team === team && t.action === action && t.map).map((t) => t.map!).sort((a, b) => a - b)
  const picks = of('pick')
  const sides = of('side')
  return [picks.length ? `Picks ${mapsWord(picks)}.` : '', sides.length ? `Chooses the side on ${mapsWord(sides)}.` : ''].filter(Boolean).join(' ')
}

/** "S&D" for Search & Destroy; one-word modes stay as they are. */
export function modeShort(name: string): string {
  const words = name.trim().split(/\s+/)
  return words.length < 2 ? name : words.map((w) => (/^and$/i.test(w) ? '&' : (w[0] ?? '').toUpperCase())).join('')
}
export const lineupText = (lineup: LineupMap[]) => lineup.map((l) => `${modeShort(l.mode)} ${l.map}`).join(' · ')

// ---- Orders (Control center) -------------------------------------------------------------------
export interface OrderStep {
  /** Null for 'last': the map nobody picks. */
  team: VetoSide | null
  action: 'ban' | 'pick' | 'side' | 'last'
  /** Bans: the mode, as game_modes.series_slot. */
  slot?: number
  /** Picks and sides: the map number. */
  map?: number
}
export interface VetoTemplate {
  key: string
  seconds: number
  steps: OrderStep[]
}
/** The series formats; `order` is the series_slot of each map (public.veto_mode_order). */
export const VETO_FORMATS = [
  { key: 'bo3_regular', label: 'Best of 3', hint: 'Season 1 regular season', order: [1, 2, 3] },
  { key: 'bo3_quarterfinal', label: 'Quarterfinals', hint: 'Best of 3', order: [1, 3, 2] },
  { key: 'bo5_regular', label: 'Best of 5', hint: 'Regular season and preseason', order: [1, 3, 2, 1, 3] },
  { key: 'bo5', label: 'Semifinals', hint: 'Best of 5', order: [1, 3, 2, 1, 3] },
  { key: 'bo7', label: 'Final', hint: 'Best of 7', order: [1, 3, 2, 1, 3, 2, 3] },
] as const

export const SECONDS_MIN = 15
export const SECONDS_MAX = 300

export function toSteps(json: unknown): OrderStep[] {
  return list(json).map((x) => ({
    team: x.action === 'last' ? null : x.team === 'B' ? 'B' : 'A',
    action: x.action as OrderStep['action'],
    ...(x.action === 'ban' ? { slot: Number(x.slot) } : { map: Number(x.map) }),
  }))
}

/** The mode (series_slot) a step is about. */
export const stepSlot = (step: OrderStep, order: readonly number[]): number | null =>
  step.action === 'ban' ? (step.slot ?? null) : (order[(step.map ?? 0) - 1] ?? null)

/**
 * What's wrong with an order, or null: the same checks as public.veto_template_problem().
 * `modes`: per series_slot, the active mode and how many of its maps are in the veto pool.
 */
export function templateProblem(order: readonly number[], steps: OrderStep[], modes: Map<number, { name: string; pool: number }>): string | null {
  if (!steps.length) return 'The order has no turns.'
  const pickers = new Map<number, VetoSide | null>()
  /** Modes whose last map is set: nothing may follow, nothing may be left over. */
  const last = new Set<number>()
  const sides = new Set<number>()
  const used = new Map<number, number>()
  for (const [i, s] of steps.entries()) {
    const slot = stepSlot(s, order)
    if (slot === null || !order.includes(slot)) return `Turn ${i + 1}: choose a ${s.action === 'ban' ? 'mode' : 'map number'}.`
    if (s.action !== 'side' && last.has(slot)) return `Turn ${i + 1}: that mode’s last map is already set.`
    if (s.action !== 'side') used.set(slot, (used.get(slot) ?? 0) + 1)
    if (s.action === 'ban') continue
    const n = s.map!
    if (s.action === 'pick' || s.action === 'last') {
      if (s.action === 'last') last.add(slot)
      if (pickers.has(n)) return `Map ${n} is picked twice.`
      pickers.set(n, s.team)
    } else {
      if (!pickers.has(n)) return `Turn ${i + 1}: the side on map ${n} comes before the map is picked.`
      if (sides.has(n)) return `The side on map ${n} is chosen twice.`
      if (pickers.get(n) === s.team) return `Map ${n}: the team that didn’t pick it chooses the side.`
      sides.add(n)
    }
  }
  for (let n = 1; n <= order.length; n++) {
    if (!pickers.has(n)) return `Nobody picks map ${n}.`
    if (!sides.has(n)) return `Nobody chooses the side on map ${n}.`
  }
  for (const [slot, needed] of [...used].sort(([a], [b]) => a - b)) {
    const mode = modes.get(slot)
    if (!mode) return `No active mode is set as series map ${slot}.`
    if (mode.pool < needed) return `${mode.name} needs ${needed} maps in the veto pool and has ${mode.pool}.`
    if (last.has(slot) && mode.pool > needed) return `${mode.name} needs exactly ${needed} maps in the veto pool and has ${mode.pool}, because its last map is the one left over.`
  }
  return null
}

/** "Team A bans a Hardpoint map", "Team B picks map 2 (Hijack)", "Team A chooses the side on map 2". */
export function stepText(step: OrderStep, order: readonly number[], modeName: (slot: number) => string): string {
  const slot = stepSlot(step, order)
  const mode = slot === null ? '' : modeName(slot)
  if (step.action === 'ban') return `Team ${step.team} bans a ${mode} map`
  if (step.action === 'last') return `The last ${mode} map left is map ${step.map}`
  if (step.action === 'pick') return `Team ${step.team} picks map ${step.map} (${mode})`
  return `Team ${step.team} chooses the side on map ${step.map}`
}
