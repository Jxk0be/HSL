/**
 * 8s (casual 4v4 pick-ups) messages. Pure builders, tested in eights_test.ts; the I/O is in
 * eights_flow.ts. Buttons ("feature:action:id"):
 *   eights:join / eights:leave / eights:board   queue post in #lf-8s (join is also "Queue again"); the
 *                                               queue post also has a link button to the site's /8s page
 *   eights:format:<matchId>:<1|3>               a player votes Best of 1 or Best of 3 (first 30 seconds)
 *   eights:team:<matchId>:<method>              a player votes how teams are made (balanced|random|captains)
 *   eights:vote:<matchId>:<modeId>              a player votes for the mode (Best of 1 only: the next 30 seconds)
 *   eights:pick:<matchId>:<userId>              the captain whose turn it is drafts a player
 *   eights:cancel:<matchId>                     a player requests (or withdraws) a cancel; 5 of 8 cancels
 *   eights:won:<matchId>:<a|b>                  a player in the match reports the winner
 *   eights:fix:<matchId>:<a|b|cancel>           HSL Staff settles a disputed match
 */
import type { ChannelMessage, MessagePayload } from './discord.ts'
import { halEmbed, HAL_LOSS, HAL_WIN } from './embeds.ts'

export const QUEUE_SIZE = 8
/** Reports needed from each team, all agreeing, to confirm a match. */
export const REPORTS_PER_TEAM = 2
/** Players (of 8) who must press Request cancel to cancel a match. */
export const CANCEL_VOTES = 5
/** Confirmed games before a player is ranked on the leaderboard (SQL eights_min_games). */
export const MIN_GAMES = 1
/** Seconds a captain has for each pick (SQL eights_pick_seconds). */
export const PICK_SECONDS = 30
/** Ranked rows shown by /8s leaderboard. */
export const BOARD_ROWS = 15

export type Team = 'a' | 'b'
export type EightsStatus = 'voting' | 'drafting' | 'live' | 'confirmed' | 'disputed' | 'cancelled'
export type TeamMethod = 'balanced' | 'random' | 'captains'

export const TEAM_METHODS: { method: TeamMethod; label: string; blurb: string }[] = [
  { method: 'balanced', label: '⚖️ Balanced', blurb: 'split by Elo so both teams are as even as possible' },
  { method: 'random', label: '🎲 Random', blurb: 'a straight shuffle' },
  { method: 'captains', label: '🧢 Captains', blurb: 'two random players draft the rest' },
]
export const methodName = (m: TeamMethod) => ({ balanced: 'Balanced', random: 'Random', captains: 'Captains' })[m]

export type BestOf = 1 | 3
/** The vote's stage (SQL eights_matches.vote_stage): Best of 1 / 3 first, then the mode if Best of 1 won. */
export type VoteStage = 'format' | 'mode'
export const FORMATS: { bestOf: BestOf; label: string }[] = [
  { bestOf: 1, label: '1️⃣ Best of 1' },
  { bestOf: 3, label: '3️⃣ Best of 3' },
]

/** Mirrors SQL eights_vote_format: a single top choice wins; a tie or no votes → Best of 1. */
export function formatWinner(options: FormatOption[]): BestOf {
  const max = Math.max(0, ...options.map((o) => o.votes))
  const top = options.filter((o) => o.votes === max && max > 0)
  return top.length === 1 ? top[0]!.bestOf : 1
}

/** Draft order by pick number (0-based), mirrors SQL eights_pick_team: A B B A A, the last to B. */
export const pickTeam = (n: number): Team => (['a', 'b', 'b', 'a', 'a', 'b'] as const)[n] ?? 'b'

/** Mirrors SQL eights_vote_method: a single top method wins; a tie or no votes → balanced. */
export function methodWinner(options: MethodOption[]): TeamMethod {
  const max = Math.max(0, ...options.map((o) => o.votes))
  const top = options.filter((o) => o.votes === max && max > 0)
  return top.length === 1 ? top[0]!.method : 'balanced'
}

export interface EightsPlayer {
  userId: string
  name: string
  discordId: string | null
  /** Elo going into the match (before the result), or the current one while it's open. */
  rating?: number
  /** Elo change from this match once it's confirmed. */
  ratingChange?: number | null
}

export interface EightsMatch {
  id: string
  number: number
  status: EightsStatus
  winner: Team | null
  mapName: string | null
  modeName: string | null
  teamA: EightsPlayer[]
  teamB: EightsPlayer[]
  /** Players without a team yet (voting, or left in the draft), highest Elo first. */
  pool?: EightsPlayer[]
  teamMethod?: TeamMethod | null
  /** Best of 1 or 3 once decided (null for matches from before the format vote). */
  bestOf?: BestOf | null
  /** Best of 3: the maps in play order. */
  maps?: SeriesMap[]
  /** Who reported which winner (for the reports count and the admin alert). */
  reports: { userId: string; team: Team; winner: Team }[]
  /** While voting: when it closes and the options with their vote counts. */
  vote?: {
    endsAt: string
    options: VoteOption[]
    methods?: MethodOption[]
    /** 'format' = Best of 1 / 3 and teams; 'mode' (default) = mode and teams. */
    stage?: VoteStage
    formats?: FormatOption[]
    /** The Best of 3 modes in order (to describe the choice). */
    bo3Modes?: string[]
  }
  /** While drafting: whose pick it is and when it times out. */
  draft?: { picking: Team; captainA: string | null; captainB: string | null; endsAt: string | null }
  /** How many players pressed Request cancel. */
  cancelRequests?: number
  /** Canceled by the players' vote (true) or by an admin (false). */
  cancelledByVote?: boolean
}

export interface VoteOption {
  modeId: string
  name: string
  votes: number
}

export interface MethodOption {
  method: TeamMethod
  votes: number
}

export interface FormatOption {
  bestOf: BestOf
  votes: number
}

export interface SeriesMap {
  number: number
  mode: string
  map: string
}

export interface LeaderboardRow {
  name: string
  discordId: string | null
  wins: number
  losses: number
  played: number
  winPct: number
  rating: number
  ranked: boolean
}

export const teamLabel = (t: Team) => (t === 'a' ? 'Team A' : 'Team B')
const signed = (n: number) => (n > 0 ? `+${n}` : n < 0 ? `−${Math.abs(n)}` : '±0')
const relTime = (iso: string) => `<t:${Math.floor(Date.parse(iso) / 1000)}:R>`
// Name first: these mentions don't ping, so Discord may show "@unknown-user" for the mention alone.
const who = (p: EightsPlayer) => (p.discordId ? `**${p.name}** <@${p.discordId}>` : `**${p.name}**`)
const elo = (p: EightsPlayer) =>
  p.rating === undefined ? '' : ` · ${p.rating}${p.ratingChange != null ? ` (${signed(p.ratingChange)})` : ''}`
const line = (p: EightsPlayer) => `${who(p)}${elo(p)}`
const button = (style: 1 | 2 | 3 | 4, label: string, custom_id: string) => ({ type: 2, style, label, custom_id })
const row = (...components: unknown[]) => ({ type: 1, components })

/** Average Elo of a side (rounded), or null if the ratings aren't known. */
export function teamRating(players: EightsPlayer[]): number | null {
  const r = players.map((p) => p.rating).filter((x): x is number => typeof x === 'number')
  return r.length ? Math.round(r.reduce((a, b) => a + b, 0) / r.length) : null
}

/** Average Elo change of a side after a confirmed match, or null before. */
export function teamChange(players: EightsPlayer[]): number | null {
  const c = players.map((p) => p.ratingChange).filter((x): x is number => typeof x === 'number')
  return c.length ? Math.round(c.reduce((a, b) => a + b, 0) / c.length) : null
}

/** Mode and map(s) of a match whose vote is over, e.g. "**Hardpoint** on **Rooftops**". */
export function settingText(m: Pick<EightsMatch, 'bestOf' | 'maps' | 'modeName' | 'mapName'>): string {
  if (m.bestOf === 3 && m.maps?.length) {
    return `**Best of 3** (first to 2): ${m.maps.map((x) => `${x.number}. ${x.mode} on **${x.map}**`).join(' · ')}`
  }
  return m.mapName && m.modeName ? `**${m.modeName}** on **${m.mapName}**` : 'Map and mode: your call'
}

/** Every queue post's title starts with this (how the bot finds its old ones in the channel). */
export const QUEUE_TITLE = '8s queue'

/**
 * The queue post in #lf-8s. The bot keeps it the newest message in the channel (planQueueBump), so
 * it is short. The site's /8s page is a link button; with `linkButton: false` (Discord refused the
 * button's address, e.g. a local one) it's a text link in the post instead.
 */
export function queueBoard(queue: EightsPlayer[], siteUrl = '', opts: { linkButton?: boolean } = {}): MessagePayload {
  const page = /^https?:\/\//.test(siteUrl) ? `${siteUrl.replace(/\/+$/, '')}/8s` : null
  const asButton = page !== null && opts.linkButton !== false
  const list = queue.length ? queue.map((p, i) => `${i + 1}. ${who(p)}`).join('\n') : 'Nobody yet. Be the first.'
  const buttons: unknown[] = [
    button(3, 'Join queue', 'eights:join'),
    button(4, 'Leave queue', 'eights:leave'),
    button(2, 'Leaderboard', 'eights:board'),
  ]
  if (asButton) buttons.push({ type: 2, style: 5, label: '8s on the site', url: page })
  return {
    embeds: [
      halEmbed({
        title: `${QUEUE_TITLE} · ${queue.length}/${QUEUE_SIZE}`,
        description:
          `Press **Join queue**, then hop in **🔊 8s Waiting Room**. At ${QUEUE_SIZE} you vote Best of 1 or Best of 3 and ` +
          `how teams are made (Balanced, Random or Captains); for a Best of 1 you then vote the mode. Spots expire after 2 hours. \`/8s join\` and \`/8s leave\` work too.` +
          (page && !asButton ? `\n[See 8s on the site](${page}): live matches, results and the leaderboard.` : ''),
        fields: [{ name: `In the queue (${queue.length}/${QUEUE_SIZE})`, value: list }],
      }),
    ],
    components: [row(...buttons)],
    allowed_mentions: { parse: [] },
  }
}

/**
 * Keeps one queue post at the bottom of #lf-8s. Given the channel's newest messages (newest first),
 * the bot's user id and the post the bot last recorded: keep the newest message if it is a queue
 * post (edit it), otherwise post a new one; every other queue post found is deleted (old ones, or a
 * double post from two updates at once).
 */
export function planQueueBump(
  messages: ChannelMessage[],
  botId: string,
  storedId: string | null,
): { keepId: string | null; deleteIds: string[] } {
  const isBoard = (m: ChannelMessage) => m.author?.id === botId && Boolean(m.embeds?.[0]?.title?.startsWith(QUEUE_TITLE))
  const newest = messages[0]
  const keepId = newest && isBoard(newest) ? newest.id : null
  const ids = new Set(messages.filter(isBoard).map((m) => m.id))
  if (storedId) ids.add(storedId)
  if (keepId) ids.delete(keepId)
  return { keepId, deleteIds: [...ids] }
}

export function reportCounts(m: EightsMatch): Record<Team, number> {
  return {
    a: m.reports.filter((r) => r.team === 'a').length,
    b: m.reports.filter((r) => r.team === 'b').length,
  }
}

function statusLine(m: EightsMatch): string {
  const text = mainStatus(m)
  const n = m.cancelRequests ?? 0
  if ((m.status === 'voting' || m.status === 'drafting' || m.status === 'live') && n > 0) {
    return `${text}\nCancel requests: **${n}/${CANCEL_VOTES}**`
  }
  return text
}

const captainOf = (m: EightsMatch, t: Team) => {
  const id = t === 'a' ? m.draft?.captainA : m.draft?.captainB
  return [...m.teamA, ...m.teamB].find((p) => p.userId === id) ?? null
}

function mainStatus(m: EightsMatch): string {
  const c = reportCounts(m)
  switch (m.status) {
    case 'voting': {
      const closes = m.vote ? relTime(m.vote.endsAt) : 'soon'
      const options = m.vote?.options ?? []
      const methods = m.vote?.methods ?? TEAM_METHODS.map((t) => ({ method: t.method, votes: 0 }))
      const modeCast = options.reduce((n, o) => n + o.votes, 0)
      const teamCast = methods.reduce((n, o) => n + o.votes, 0)
      const teamsLine = `Teams (${teamCast}/8): ${methods.map((o) => `${methodName(o.method)} **${o.votes}**`).join(' · ')}`
      if (m.vote?.stage === 'format') {
        const formats = m.vote.formats ?? FORMATS.map((f) => ({ bestOf: f.bestOf, votes: 0 }))
        const formatCast = formats.reduce((n, o) => n + o.votes, 0)
        const order = m.vote.bo3Modes?.length ? m.vote.bo3Modes.join(' → ') : 'the league order'
        return (
          `🗳️ **Vote Best of 1 or Best of 3, and how teams are made.** Voting closes ${closes}, or as soon as all 8 ` +
          `have voted on both. You can change your votes until then.\n` +
          `Best of 1: one map; you vote on the mode next.\n` +
          `Best of 3: ${order}, first to 2 maps, a random map for each.\n` +
          TEAM_METHODS.map((t) => `${t.label}: ${t.blurb}.`).join('\n') +
          `\nMost votes wins: a tie on the format means Best of 1, a tie on teams means Balanced.\n\n` +
          `Format (${formatCast}/8): ${formats.map((o) => `Bo${o.bestOf} **${o.votes}**`).join(' · ')}\n` +
          teamsLine
        )
      }
      if (m.bestOf === 1) {
        return (
          `🗳️ **Best of 1 it is: vote on the mode.** Voting closes ${closes}, or as soon as all 8 have voted. ` +
          `A tie is random, then I pick a random map. You can still change your team vote.\n\n` +
          `Mode (${modeCast}/8): ${options.map((o) => `${o.name} **${o.votes}**`).join(' · ') || 'none yet'}\n` +
          teamsLine
        )
      }
      return (
        `🗳️ **Vote on how teams are made and on the mode.** Voting closes ${closes}, or as soon as all 8 have ` +
        `voted on both. You can change your votes until then.\n` +
        TEAM_METHODS.map((t) => `${t.label}: ${t.blurb}.`).join('\n') +
        `\nMost votes wins: a tie on teams means Balanced, a tie on mode is random, then I pick a random map.\n\n` +
        `${teamsLine}\n` +
        `Mode (${modeCast}/8): ${options.map((o) => `${o.name} **${o.votes}**`).join(' · ') || 'none yet'}`
      )
    }
    case 'drafting': {
      const t = m.draft?.picking ?? 'a'
      const cap = captainOf(m, t)
      const first = captainOf(m, 'a')
      const closes = m.draft?.endsAt ? `, closes ${relTime(m.draft.endsAt)}` : ''
      return (
        `🧢 **Captains draft.** ${first ? who(first) : 'Team A'} (lower Elo) picks first, then the order goes ` +
        `B, B, A, A and the last player goes to Team B. Each pick has ${PICK_SECONDS} seconds; when time runs out ` +
        `I pick the highest-rated player left.\n\n` +
        `**Now picking: ${teamLabel(t)}** · ${cap ? who(cap) : 'the captain'}${closes}.`
      )
    }
    case 'live':
      return (
        `When you're done, press who won${m.bestOf === 3 ? ' the series' : ''}. ${REPORTS_PER_TEAM} players from each team need to report.\n` +
        `Reports: Team A ${Math.min(c.a, REPORTS_PER_TEAM)}/${REPORTS_PER_TEAM} · Team B ${Math.min(c.b, REPORTS_PER_TEAM)}/${REPORTS_PER_TEAM}`
      )
    case 'confirmed': {
      const a = teamChange(m.teamA)
      const b = teamChange(m.teamB)
      const changes = a !== null && b !== null ? `\nElo: Team A ${signed(a)} · Team B ${signed(b)}` : ''
      return `🏆 **${teamLabel(m.winner!)} won.** It counts on the 8s leaderboard.${changes}`
    }
    case 'disputed':
      return "The reports don't match. An admin has been pinged and will decide the result."
    case 'cancelled':
      return m.cancelledByVote
        ? `Canceled: ${CANCEL_VOTES} players asked to cancel. It's as if it never happened. Press **Queue again** to play another.`
        : 'Canceled by an admin. No result counts.'
  }
}

const teamField = (m: EightsMatch, t: Team) => {
  const players = t === 'a' ? m.teamA : m.teamB
  const avg = teamRating(players)
  const cap = m.draft || m.teamMethod === 'captains' ? (t === 'a' ? m.draft?.captainA : m.draft?.captainB) : null
  return {
    name: `${m.winner === t ? '🏆 ' : ''}${teamLabel(t)} · 🔊 8s ${teamLabel(t)}${avg !== null ? ` · Elo ${avg}` : ''}`,
    value: players.map((p) => `${p.userId === cap ? '🧢 ' : ''}${line(p)}`).join('\n') || '—',
    inline: true,
  }
}

function fields(m: EightsMatch) {
  if (m.status === 'voting') {
    return [{ name: 'Players · Elo', value: (m.pool ?? []).map(line).join('\n') || '—' }]
  }
  const out = [teamField(m, 'a'), teamField(m, 'b')]
  if (m.status === 'drafting') out.push({ name: 'Still to pick · Elo', value: (m.pool ?? []).map(line).join('\n') || '—', inline: false })
  return out
}

/** The match post in #lf-8s. Pings the 8 players when first sent; later edits don't ping again. */
export function matchPost(m: EightsMatch): MessagePayload {
  const all = [...m.teamA, ...m.teamB, ...(m.pool ?? [])]
  const ids = all.map((p) => p.discordId).filter((x): x is string => Boolean(x))
  const setting =
    m.status === 'voting'
      ? m.vote?.stage === 'format'
        ? 'Best of 1 or 3 and teams: voting now'
        : m.bestOf === 1
          ? 'Best of 1 · Mode and teams: voting now'
          : 'Teams and mode: voting now'
      : settingText(m) + (m.teamMethod ? ` · Teams: ${methodName(m.teamMethod)}` : '')
  return {
    content: ids.length ? `8s match #${m.number} is on: ${ids.map((id) => `<@${id}>`).join(' ')}` : `8s match #${m.number} is on.`,
    embeds: [
      halEmbed({
        title: `8s match #${m.number}`,
        description: `${setting}\n\n${statusLine(m)}`,
        // Open matches keep the brand color (halEmbed's default); passing color: undefined would clear it.
        ...(['voting', 'drafting', 'live'].includes(m.status) ? {} : { color: m.status === 'confirmed' ? HAL_WIN : HAL_LOSS }),
        fields: fields(m),
      }),
    ],
    components: matchButtons(m),
    allowed_mentions: { parse: [], users: ids },
  }
}

const cancelButton = (m: EightsMatch) =>
  button(4, `Request cancel (${m.cancelRequests ?? 0}/${CANCEL_VOTES})`, `eights:cancel:${m.id}`)

const chunk = <T>(xs: T[], n: number): T[][] => Array.from({ length: Math.ceil(xs.length / n) }, (_, i) => xs.slice(i * n, i * n + n))

function matchButtons(m: EightsMatch): unknown[] {
  switch (m.status) {
    case 'voting': {
      const second =
        m.vote?.stage === 'format'
          ? FORMATS.map((f) => button(1, f.label, `eights:format:${m.id}:${f.bestOf}`))
          : (m.vote?.options ?? []).slice(0, 5).map((o) => button(1, o.name, `eights:vote:${m.id}:${o.modeId}`))
      return [
        row(...TEAM_METHODS.map((t) => button(2, t.label, `eights:team:${m.id}:${t.method}`))),
        ...(second.length ? [row(...second)] : []),
        row(cancelButton(m)),
      ]
    }
    case 'drafting': {
      // Discord allows 5 buttons per row and 80 characters per label; 6 players at most.
      const picks = (m.pool ?? []).map((p) =>
        button(1, `${p.name}${p.rating !== undefined ? ` · ${p.rating}` : ''}`.slice(0, 80), `eights:pick:${m.id}:${p.userId}`),
      )
      return [...chunk(picks, 5).map((r) => row(...r)), row(cancelButton(m))]
    }
    case 'live':
      return [row(button(1, 'Team A won', `eights:won:${m.id}:a`), button(1, 'Team B won', `eights:won:${m.id}:b`), cancelButton(m))]
    default:
      // Settled, or with an admin: everyone is free to play again.
      return [row(button(3, 'Queue again', 'eights:join'))]
  }
}

/** #admin-only alert for a disputed match, with buttons to settle it. */
export function disputeAlert(m: EightsMatch): MessagePayload {
  const all = [...m.teamA, ...m.teamB]
  const lines = m.reports.map((r) => {
    const p = all.find((x) => x.userId === r.userId)
    return `${p ? who(p) : 'A player'} (${teamLabel(r.team)}) says **${teamLabel(r.winner)} won**`
  })
  return {
    embeds: [
      halEmbed({
        title: `8s match #${m.number}: reports don't match`,
        description: `Pick the winner, or cancel the match so no result counts.\n\n${lines.join('\n') || 'No reports.'}`,
        color: HAL_LOSS,
        fields: [teamField(m, 'a'), teamField(m, 'b')],
      }),
    ],
    components: [
      row(
        button(1, 'Team A won', `eights:fix:${m.id}:a`),
        button(1, 'Team B won', `eights:fix:${m.id}:b`),
        button(4, 'Cancel match', `eights:fix:${m.id}:cancel`),
      ),
    ],
  }
}

/** The admin alert after it's settled (buttons removed). */
export function resolvedAlert(m: EightsMatch, adminName: string): MessagePayload {
  const outcome = m.status === 'cancelled' ? 'canceled the match' : `decided **${teamLabel(m.winner!)} won**`
  return {
    embeds: [
      halEmbed({
        title: `8s match #${m.number}: settled`,
        description: `${adminName} ${outcome}. Elo is recalculated to match.`,
        color: HAL_WIN,
        fields: [teamField(m, 'a'), teamField(m, 'b')],
      }),
    ],
    components: [],
  }
}

/** /8s leaderboard: ranked players by Elo (with win % and W–L), then who isn't ranked yet. */
export function leaderboardEmbed(rows: LeaderboardRow[]): MessagePayload {
  const medal = ['🥇', '🥈', '🥉']
  const ranked = rows.filter((r) => r.ranked).slice(0, BOARD_ROWS)
  const unranked = rows.filter((r) => !r.ranked)
  const lines = ranked.map(
    (r, i) => `${medal[i] ?? `**${i + 1}.**`} ${r.name} · **${r.rating} Elo** · ${r.winPct}% · ${r.wins}W ${r.losses}L`,
  )
  const shown = unranked.slice(0, 20).map((r) => `${r.name} (${r.played})`)
  const more = unranked.length > shown.length ? ` and ${unranked.length - shown.length} more` : ''
  const notYet = unranked.length ? `\n\n**Not ranked yet** (games played): ${shown.join(', ')}${more}` : ''
  return {
    embeds: [
      halEmbed({
        title: '8s leaderboard',
        description: rows.length
          ? `Ranked by Elo, then win %. You need ${MIN_GAMES} confirmed ${MIN_GAMES === 1 ? 'game' : 'games'} to be ranked.\n\n` +
            (lines.join('\n') || 'Nobody has played enough games yet.') +
            notYet
          : 'No confirmed 8s matches yet.',
      }),
    ],
    allowed_mentions: { parse: [] },
  }
}
