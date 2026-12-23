/**
 * #team-applications: a pending team's application for Staff (migration team_applications). The first
 * message is the overview (edited to the outcome later), then the written answers. Pure builders, tested in
 * application_messages_test.ts; application_flow.ts does the I/O. Question texts mirror the site's
 * lib/teamApplication.ts, and the division advice mirrors lib/divisionRanks.ts.
 */
import type { MessagePayload } from './discord.ts'
import { HAL_LOSS, HAL_WIN, halEmbed } from './embeds.ts'
import { escapeMarkdown } from './audit_feed.ts'

export interface ApplicationPost {
  team_id: string
  name: string
  tag: string
  team_status: string
  season: string
  division_asked: string | null
  divisions: { name: string; tier: number; min_rank: string | null; max_rank: string | null }[]
  status: 'draft' | 'submitted' | 'changes'
  writer: string | null
  writer_role: 'captain' | 'manager'
  answers: Record<string, string>
  signals: Record<string, unknown>
  quiz_score: number
  submitted_at: string | null
  reviewer: string | null
  players: {
    user_id: string
    name: string
    role: string
    is_captain: boolean
    rank: string | null
    needs_proof: boolean
    proof: { kind: string; url: string | null } | null
  }[]
  discord_channel_id: string | null
  discord_message_id: string | null
  discord_answers_message_id: string | null
}

export const QUESTION_TEXT: [key: string, text: string][] = [
  ['why', 'Why do you want to run a team in HSL, and how did this roster come together?'],
  ['no_reply', "It's Tuesday, you have to agree on a match time by Wednesday at 5 PM ET, and the other captain hasn't answered you. What do you do?"],
  ['conduct', "Your best player is trash talking in match chat and it's getting personal. How do you handle it?"],
  ['close_loss', 'You lost a close map 3 and think the other team broke a rule. Walk us through your next hour.'],
  ['roster_loss', "Two of your starters quit in week 3. What's your plan?"],
  ['wrong', 'Tell us about a time you were wrong about something in a team or a game. What did you do after?'],
  ['division', "Why does your team belong in this division? Tell us about your players' ranks and experience."],
]

const WAITING = 0xd5a945
const FIELD_MAX = 1024
/** Discord allows 6000 characters of embed text per message; this leaves room for the title and footer. */
const MESSAGE_MAX = 5500

const RANKS: [key: string, label: string][] = [
  ['bronze', 'Bronze'],
  ['silver', 'Silver'],
  ['gold', 'Gold'],
  ['platinum', 'Platinum'],
  ['diamond', 'Diamond'],
  ['crimson', 'Crimson'],
  ['crimson_1', 'Crimson 1'],
  ['crimson_2', 'Crimson 2'],
  ['crimson_3', 'Crimson 3'],
  ['iridescent', 'Iridescent'],
  ['top250', 'Top 250'],
]
const pos = (r: string) => RANKS.findIndex(([k]) => k === r)
const label = (r: string | null) => RANKS.find(([k]) => k === r)?.[1] ?? 'No rank'
const PROOF: Record<string, string> = {
  current_cod: 'current CoD',
  last_cod: 'most recent CoD',
  cmg: 'CMG',
  console_kings: 'Console Kings',
}

const clip = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1).trimEnd() + '…' : s)
const num = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? Math.max(0, Math.round(v)) : 0)
const approvals = (siteUrl: string) => `${siteUrl}/admin/season#teams`

/** The division the roster's highest rank belongs in, and whether the one they asked for looks off. */
export function divisionAdvice(p: Pick<ApplicationPost, 'divisions' | 'division_asked' | 'players'>): { suggested: string | null; warning: string | null } {
  const ranks = p.players.map((x) => x.rank).filter((r): r is string => !!r && r !== 'crimson' && r !== 'top250')
  if (p.divisions.length < 2 || !ranks.length) return { suggested: null, warning: null }
  const top = ranks.reduce((hi, r) => (pos(r) > pos(hi) ? r : hi))
  const fits = (d: ApplicationPost['divisions'][number]) =>
    (!d.min_rank || pos(top) >= pos(d.min_rank)) && (!d.max_rank || pos(top) <= pos(d.max_rank))
  const suggested = p.divisions.find(fits)?.name ?? null
  const asked = p.divisions.find((d) => d.name === p.division_asked)
  if (asked?.max_rank && pos(top) > pos(asked.max_rank)) {
    return { suggested, warning: `Someone here is ${label(top)}, above ${asked.name}.` }
  }
  if (asked?.min_rank && pos(top) < pos(asked.min_rank)) {
    return { suggested, warning: `Playing up: the highest rank here is ${label(top)}, and ${asked.name} starts at ${label(asked.min_rank)}.` }
  }
  return { suggested, warning: null }
}

function signalLines(p: ApplicationPost): string[] {
  const minutes = Math.round(num(p.signals.seconds) / 60)
  const out = [minutes < 1 ? 'Under a minute writing' : `${minutes} ${minutes === 1 ? 'minute' : 'minutes'} writing`]
  const pastes = num(p.signals.pastes)
  if (pastes) out.push(`Tried to paste ${pastes === 1 ? 'once' : `${pastes} times`} (blocked)`)
  if (num(p.signals.bursts)) out.push(`${num(p.signals.burst_chars)} characters appeared all at once`)
  return out
}

/** What happened to it, for the edited post; null while it's waiting for Staff. */
export function applicationOutcome(p: Pick<ApplicationPost, 'status' | 'team_status' | 'reviewer'>): { text: string; color: number } | null {
  const by = p.reviewer ? ` by ${escapeMarkdown(p.reviewer)}` : ''
  if (p.team_status === 'approved') return { text: `Approved${by}`, color: HAL_WIN }
  if (p.team_status === 'removed') return { text: `Denied${by}`, color: HAL_LOSS }
  if (p.status === 'changes') return { text: `Sent back for more${by}`, color: 0x8d8983 }
  return null
}

export function applicationOverview(p: ApplicationPost, siteUrl: string): MessagePayload {
  const outcome = applicationOutcome(p)
  const advice = divisionAdvice(p)
  const roster = p.players.map((x) => {
    const spot = x.is_captain ? 'captain' : x.role === 'sub' ? 'sub' : null
    const proof = !x.needs_proof ? 'has league stats' : x.proof ? `proof: ${PROOF[x.proof.kind] ?? x.proof.kind}` : 'no proof'
    return `${escapeMarkdown(x.name)}${spot ? ` (${spot})` : ''}: **${label(x.rank)}**, ${proof}`
  })
  const fields = [
    { name: `Roster (${p.players.length})`, value: clip(roster.join('\n') || 'Nobody', FIELD_MAX), inline: false },
    { name: 'Rules check', value: `${p.quiz_score} of 3 right`, inline: true },
    { name: 'While writing', value: signalLines(p).join('\n'), inline: true },
  ]
  if (p.divisions.length >= 2) {
    fields.splice(1, 0, {
      name: 'Division',
      value: clip(
        `Asked for **${escapeMarkdown(p.division_asked ?? 'none')}**, ranks suggest **${escapeMarkdown(advice.suggested ?? 'none')}**` +
          (advice.warning ? `\n${escapeMarkdown(advice.warning)}` : ''),
        FIELD_MAX,
      ),
      inline: false,
    })
  }
  return {
    allowed_mentions: { parse: [] },
    embeds: [
      halEmbed({
        title: clip(`${outcome ? `${outcome.text}: ` : 'Team application: '}${p.name} [${p.tag}]`, 256),
        url: approvals(siteUrl),
        color: outcome?.color ?? WAITING,
        description:
          `Answered by **${escapeMarkdown(p.writer ?? 'someone')}** (${p.writer_role === 'manager' ? 'Manager' : 'Captain'}) for ${escapeMarkdown(p.season)}.` +
          (outcome ? '' : `\n[Review it on Team approvals](${approvals(siteUrl)}): approve, ask for more or deny.`),
        fields,
      }),
    ],
  }
}

/** The written answers, over as many messages as Discord's limits need. */
export function applicationAnswers(p: ApplicationPost): MessagePayload[] {
  const groups: { name: string; value: string; inline: boolean }[][] = [[]]
  let size = 0
  for (const [key, text] of QUESTION_TEXT) {
    const answer = (p.answers[key] ?? '').trim()
    if (!answer) continue
    const field = { name: text, value: clip(escapeMarkdown(answer), FIELD_MAX), inline: false }
    const length = field.name.length + field.value.length
    if (size + length > MESSAGE_MAX && groups[groups.length - 1]!.length) {
      groups.push([])
      size = 0
    }
    groups[groups.length - 1]!.push(field)
    size += length
  }
  return groups
    .filter((g) => g.length)
    .map((fields, i) => ({
      allowed_mentions: { parse: [] },
      embeds: [halEmbed({ title: `[${p.tag}] Answers${i ? ' (continued)' : ''}`, color: WAITING, fields })],
    }))
}

export function applicationNudge(t: { name: string; tag: string; hours: number }, siteUrl: string): MessagePayload {
  return {
    embeds: [
      halEmbed({
        title: clip(`Still waiting: ${t.name} [${t.tag}]`, 256),
        url: approvals(siteUrl),
        color: t.hours >= 48 ? HAL_LOSS : WAITING,
        description: `This application came in ${t.hours} hours ago. Teams are told 24 to 48 hours.\n[Team approvals](${approvals(siteUrl)})`,
      }),
    ],
  }
}
