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
  turns: { team: 'A' | 'B'; action: 'ban' | 'pick' | 'side'; mode_id: string; mode: string; map: number | null }[]
  pool: { mode_id: string; map_id: string; map: string }[]
  chooserTeamId: string
  coinFlip: boolean
  teamAId: string | null
  status: 'running' | 'done'
  /** 0 = Team A or B, then 1..n of turns. */
  position: number
  endsAt: string | null
  paused: boolean
  lineup: { number: number; mode: string; map: string; picked_by: string; team1_id: string | null }[]
  played: { position: number; team_id: string; action: string; mode_id: string | null; map_number: number | null; map_id: string | null; value: string; auto: boolean; by_staff: boolean }[]
  startedAt: string
  version: number
}

const NO_PINGS = { parse: [] as [] }
const url = (siteUrl: string, v: BotVeto) => `${siteUrl}/matches/${v.matchId}`
const teamOf = (v: BotVeto, id: string | null) => (id === v.home.id ? v.home : v.away)

/** Whose turn it is (public.veto_turn_team). */
export function turnTeam(v: BotVeto): VetoTeam {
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
    return `**${l.number}.** ${l.mode}: **${l.map}** (${teamOf(v, l.picked_by).tag} pick)${sides}`
  })
}

/** What being Team A or B means, for the first choice. */
function sideSummary(v: BotVeto, team: 'A' | 'B'): string {
  const of = (action: string) => v.turns.filter((t) => t.team === team && t.action === action && t.map).map((t) => t.map).sort().join(', ')
  return `**Team ${team}** picks map ${of('pick') || 'none'} and chooses the side on map ${of('side') || 'none'}.`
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
export function vetoMessage(v: BotVeto, siteUrl: string): MessagePayload {
  const up = turnTeam(v)
  const lines: string[] = []
  if (v.status === 'done') lines.push('The maps are set. Report these maps and sides only.')
  else if (v.paused) lines.push('**Paused by League Staff.**')
  else {
    const ends = v.endsAt ? ` Random choice <t:${Math.floor(new Date(v.endsAt).getTime() / 1000)}:R>.` : ''
    lines.push(`**${up.name}**: ${turnText(v)}.${ends}`)
    if (v.position === 0) {
      lines.push(v.coinFlip ? `${up.tag} won the coin flip.` : `${up.tag} is the higher seed.`, sideSummary(v, 'A'), sideSummary(v, 'B'))
    }
  }
  const fields = []
  if (v.lineup.length) fields.push({ name: 'Maps', value: lineupLines(v).join('\n').slice(0, 1024) })
  if (v.status === 'running' && v.played.length) {
    const log = v.played
      .filter((p) => p.action === 'choose' || p.action === 'ban')
      .map((p) => `${teamOf(v, p.team_id).tag} ${playedText(p)}${p.auto ? ' (random)' : p.by_staff ? ' (League Staff)' : ''}`)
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

/** Short ping for the team on the clock; it's deleted once the turn is over. */
export function turnPing(v: BotVeto, siteUrl: string): MessagePayload {
  const up = turnTeam(v)
  const ids = up.captainDiscordIds
  return {
    content: `${ids.map((id) => `<@${id}>`).join(' ') || `**${up.name}**`} your turn: ${turnText(v)}. Use the buttons above or [the match page](<${url(siteUrl, v)}>).`,
    allowed_mentions: { users: ids },
  }
}

/** A veto that was started over, or whose match moved. */
export const stoppedMessage = (): MessagePayload => ({
  allowed_mentions: NO_PINGS,
  embeds: [halEmbed({ title: 'Map veto', description: 'This veto was stopped. If a new one starts, it gets its own post.' })],
  components: [],
})
