/**
 * Map veto posts (pure; tested in veto_messages_test.ts). The database runs the veto; this reads its
 * rows. Wording mirrors apps/web/src/lib/veto.ts. Buttons: "veto:act:<matchId>:<turn>-<choice>".
 */
import type { MessagePayload } from './discord.ts'
import { HAL_WIN, halEmbed } from './embeds.ts'

export interface VetoTeam {
  id: string
  name: string
  tag: string
  /** Captain, co-captain and manager: everyone who can act for the team. */
  captainDiscordIds: string[]
  channelId: string | null
}
export interface BotVeto {
  matchId: string
  home: VetoTeam
  away: VetoTeam
  seconds: number
  /** 'last': the only map left, set by itself; 'control': the cutoff passed. Neither is ever on the clock. */
  turns: { team: 'A' | 'B' | null; action: 'ban' | 'pick' | 'side' | 'last' | 'control'; mode_id: string; mode: string; map: number | null }[]
  pool: { mode_id: string; map_id: string; map: string }[]
  chooserTeamId: string
  coinFlip: boolean
  teamAId: string | null
  status: 'running' | 'done'
  /** 0 = Team A or B, then 1..n of turns. */
  position: number
  endsAt: string | null
  paused: boolean
  /** Regular season from Season 2 on: no clock per turn, but a cutoff. Null = the short clock. */
  early: {
    /** The team that used more time loses its turns here. */
    cutoffAt: string
    /** What's still open here is random. */
    randomAt: string
    homeSeconds: number
    awaySeconds: number
    turnStartedAt: string | null
    /** Chooses everything since the cutoff. */
    controlTeamId: string | null
  } | null
  lineup: { number: number; mode: string; map: string; picked_by: string | null; team1_id: string | null }[]
  played: { position: number; team_id: string | null; action: string; mode_id: string | null; map_number: number | null; map_id: string | null; value: string; auto: boolean; by_staff: boolean }[]
  startedAt: string
  version: number
}

const NO_PINGS = { parse: [] as [] }
const url = (siteUrl: string, v: BotVeto) => `${siteUrl}/matches/${v.matchId}`
const teamOf = (v: BotVeto, id: string | null) => (id === v.home.id ? v.home : v.away)

/** Whose turn it is (public.veto_turn_team). */
export function turnTeam(v: BotVeto): VetoTeam {
  if (v.early?.controlTeamId) return teamOf(v, v.early.controlTeamId)
  const turn = v.turns[v.position - 1]
  if (!turn) return teamOf(v, v.chooserTeamId)
  const a = teamOf(v, v.teamAId)
  return turn.team === 'A' ? a : a.id === v.home.id ? v.away : v.home
}

export function turnText(v: BotVeto): string {
  const t = v.turns[v.position - 1]
  if (!t) return 'choose Team A or Team B'
  if (t.action === 'ban') return `ban a ${t.mode} map`
  if (t.action === 'pick') return `pick map ${t.map} (${t.mode})`
  return `choose the side on map ${t.map} (${v.lineup.find((l) => l.number === t.map)?.map ?? t.mode})`
}

function playedText(p: BotVeto['played'][number]): string {
  if (p.action === 'choose') return `is Team ${p.value}`
  if (p.action === 'ban') return `banned ${p.value}`
  if (p.action === 'pick') return `picked **${p.value}** as map ${p.map_number}`
  return `is Team ${p.value} on map ${p.map_number}`
}

export function lineupLines(v: BotVeto): string[] {
  return v.lineup.map((l) => {
    const one = l.team1_id ? teamOf(v, l.team1_id) : null
    const sides = one ? ` · Team 1 **${one.tag}**, Team 2 **${(one.id === v.home.id ? v.away : v.home).tag}**` : ''
    return `**${l.number}.** ${l.mode}: **${l.map}** (${l.picked_by ? `${teamOf(v, l.picked_by).tag} pick` : 'the last map left'})${sides}`
  })
}

/** What being Team A or B means, for the first choice. */
function sideSummary(v: BotVeto, team: 'A' | 'B'): string {
  const of = (action: string) => v.turns.filter((t) => t.team === team && t.action === action && t.map).map((t) => t.map).sort().join(', ')
  return `**Team ${team}** picks map ${of('pick') || 'none'} and chooses the side on map ${of('side') || 'none'}.`
}

const unix = (at: string) => Math.floor(new Date(at).getTime() / 1000)
/** "45 min", "3h 20m". */
export function spent(seconds: number): string {
  const min = Math.round(seconds / 60)
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)}h ${min % 60}m`
}
/** "Turn time so far: ALP 3h 20m, BRV 45 min.", with the running turn. */
export function turnTimes(v: BotVeto, now = Date.now()): string {
  const e = v.early
  if (!e) return ''
  const running = e.turnStartedAt && !e.controlTeamId ? Math.max(0, (now - new Date(e.turnStartedAt).getTime()) / 1000) : 0
  const of = (t: VetoTeam, s: number) => `${t.tag} ${spent(s + (turnTeam(v).id === t.id ? running : 0))}`
  return `Turn time so far: ${of(v.home, e.homeSeconds)}, ${of(v.away, e.awaySeconds)}.`
}

const button = (style: 1 | 2 | 3 | 4, label: string, v: BotVeto, choice: string) => ({
  type: 2,
  style,
  label: label.slice(0, 80),
  custom_id: `veto:act:${v.matchId}:${v.position}-${choice}`,
})

export function vetoButtons(v: BotVeto): unknown[] {
  if (v.status !== 'running' || v.paused) return []
  const turn = v.turns[v.position - 1]
  const buttons = !turn
    ? [button(1, 'Team A', v, 'A'), button(1, 'Team B', v, 'B')]
    : turn.action === 'side'
      ? [button(1, 'Team 1', v, '1'), button(1, 'Team 2', v, '2')]
      : v.pool
        .filter((p) => p.mode_id === turn.mode_id && !v.played.some((x) => x.mode_id === p.mode_id && x.map_id === p.map_id))
        .slice(0, 25)
        .map((p) => button(turn.action === 'ban' ? 4 : 3, `${turn.action === 'ban' ? 'Ban' : 'Pick'} ${p.map}`, v, p.map_id))
  const rows: unknown[] = []
  for (let i = 0; i < buttons.length; i += 5) rows.push({ type: 1, components: buttons.slice(i, i + 5) })
  return rows
}

/** The one live post of a veto; finished, it's the lineup. */
export function vetoMessage(v: BotVeto, siteUrl: string, now = Date.now()): MessagePayload {
  const up = turnTeam(v)
  const lines: string[] = []
  if (v.status === 'done') lines.push('The maps are set. Report these maps and sides only.')
  else if (v.paused) lines.push('**Paused by League Staff.**')
  else {
    const e = v.early
    const ends = !e && v.endsAt ? ` Random choice <t:${unix(v.endsAt)}:R>.` : ''
    lines.push(`**${up.name}**: ${turnText(v)}.${ends}`)
    if (e?.controlTeamId) {
      lines.push(`The time to finish is over and ${(up.id === v.home.id ? v.away : v.home).tag} used more of it, so ${up.tag} chooses every map and side that's left. Anything not chosen <t:${unix(e.randomAt)}:R> is random.`)
    } else if (e) {
      lines.push(`Finish by <t:${unix(e.cutoffAt)}:F> (<t:${unix(e.cutoffAt)}:R>). If it isn't done then, the team that used more turn time loses its turns and the other team chooses the rest.`, turnTimes(v, now))
    }
    if (v.position === 0) {
      lines.push(v.coinFlip ? `${up.tag} won the coin flip.` : `${up.tag} is the higher seed.`, sideSummary(v, 'A'), sideSummary(v, 'B'))
    }
  }
  const fields = []
  if (v.lineup.length) fields.push({ name: 'Maps', value: lineupLines(v).join('\n').slice(0, 1024) })
  if (v.status === 'running' && v.played.length) {
    const log = v.played
      .filter((p) => p.action === 'choose' || p.action === 'ban' || p.action === 'control')
      .map((p) => p.action === 'control' ? `Time ran out: ${teamOf(v, p.team_id).tag} chooses the rest` : `${teamOf(v, p.team_id).tag} ${playedText(p)}${p.auto ? ' (random)' : p.by_staff ? ' (League Staff)' : ''}`)
    fields.push({ name: 'So far', value: log.join('\n').slice(0, 1024) })
  }
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `${v.status === 'done' ? 'Maps' : 'Map veto'}: ${v.home.tag} vs ${v.away.tag}`,
        url: url(siteUrl, v),
        description: lines.join('\n'),
        fields,
        ...(v.status === 'done' ? { color: HAL_WIN } : {}),
      }),
    ],
    components: vetoButtons(v),
  }
}

const mention = (t: VetoTeam) => t.captainDiscordIds.map((id) => `<@${id}>`).join(' ') || `**${t.name}**`

/** Short ping for the team on the clock; it's deleted once the turn is over. `again`: the 12-hour reminder. */
export function turnPing(v: BotVeto, siteUrl: string, again = false): MessagePayload {
  const up = turnTeam(v)
  const ids = up.captainDiscordIds
  const what = again ? 'the map veto is still waiting for you' : v.early?.controlTeamId ? `the other team ran out of time, so you choose every map and side that's left. First` : 'your turn'
  return {
    content: `${mention(up)} ${what}: ${turnText(v)}. Use the buttons above or [the match page](<${url(siteUrl, v)}>).`,
    allowed_mentions: { users: ids },
  }
}

interface VetoNotice {
  kind: string
  /** 'turn' goes to the team on turn, 'cutoff' to both. */
  to: 'turn' | 'cutoff'
}
const HOUR = 3600_000
/** Reminders of an early veto that are due: one after 12 hours on a turn, and 24 and 2 hours before the cutoff. */
export function dueNotices(v: BotVeto, now: number): VetoNotice[] {
  const e = v.early
  if (!e || v.status !== 'running' || v.paused) return []
  const key = unix(v.startedAt)
  const out: VetoNotice[] = []
  if (!e.controlTeamId) {
    const cutoff = new Date(e.cutoffAt).getTime()
    const hours = now >= cutoff - 2 * HOUR ? 2 : 24
    // Only when the veto had been open for a while by then: a fresh one just said when it ends.
    if (now >= cutoff - hours * HOUR && now < cutoff && new Date(v.startedAt).getTime() < cutoff - hours * HOUR) {
      out.push({ kind: `veto_cut${hours}:${key}:${unix(e.cutoffAt)}`, to: 'cutoff' })
    }
  }
  if (e.turnStartedAt && now >= new Date(e.turnStartedAt).getTime() + 12 * HOUR) out.push({ kind: `veto_remind:${key}:${v.position}`, to: 'turn' })
  return out
}
/** Both teams' captains, before the cutoff. */
export function cutoffPing(v: BotVeto, siteUrl: string, now = Date.now()): MessagePayload {
  return {
    content: `${mention(v.home)} ${mention(v.away)} the map veto has to be finished <t:${unix(v.early!.cutoffAt)}:R>. It's **${turnTeam(v).name}**'s turn. ${turnTimes(v, now)} If it isn't done, the team that used more loses its turns. [Match page](<${url(siteUrl, v)}>)`,
    allowed_mentions: { users: [...new Set([...v.home.captainDiscordIds, ...v.away.captainDiscordIds])] },
  }
}

/** A post in a team channel once the match has a channel of its own. */
export const movedMessage = (channelId: string): MessagePayload => ({
  allowed_mentions: NO_PINGS,
  embeds: [halEmbed({ title: 'Map veto', description: `The map veto goes on in <#${channelId}>.` })],
  components: [],
})
/** A veto that was started over, or whose match moved. */
export const stoppedMessage = (): MessagePayload => ({
  allowed_mentions: NO_PINGS,
  embeds: [halEmbed({ title: 'Map veto', description: 'This veto was stopped. If a new one starts, it gets its own post.' })],
  components: [],
})
