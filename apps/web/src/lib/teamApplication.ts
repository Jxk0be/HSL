import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'

/**
 * Team applications (migration `team_applications`): the questions, what's still missing, and the signals
 * Staff see next to the answers. The database checks the same rules; the quiz answer key lives only there.
 */

export const ANSWER_MIN = 150
export const ANSWER_MAX = 800
export const MIN_PLAYERS = 4

export type QuestionKey = 'why' | 'no_reply' | 'conduct' | 'close_loss' | 'roster_loss' | 'wrong' | 'division'

export const QUESTIONS: Record<QuestionKey, { label: string; short: string }> = {
  why: { label: 'Why do you want to run a team in HSL, and how did this roster come together?', short: 'Why run a team' },
  no_reply: {
    label: "It's Tuesday, you have to agree on a match time by Wednesday at 5 PM ET, and the other captain hasn't answered you. What do you do?",
    short: 'The other captain is silent',
  },
  conduct: {
    label: "Your best player is trash talking in match chat and it's getting personal. How do you handle it?",
    short: 'Trash talk gets personal',
  },
  close_loss: {
    label: 'You lost a close map 3 and think the other team broke a rule. Walk us through your next hour.',
    short: 'A close loss',
  },
  roster_loss: { label: "Two of your starters quit in week 3. What's your plan?", short: 'Two starters quit' },
  wrong: {
    label: 'Tell us about a time you were wrong about something in a team or a game. What did you do after?',
    short: 'A time you were wrong',
  },
  division: {
    label: "Why does your team belong in this division? Tell us about your players' ranks and experience.",
    short: 'Why this division',
  },
}
export const isQuestion = (k: string): k is QuestionKey => k in QUESTIONS

export type QuizKey = 'checkin' | 'late' | 'forfeits'
export const QUIZ: { key: QuizKey; label: string; options: { value: string; label: string }[] }[] = [
  {
    key: 'checkin',
    label: 'Who checks in for a regular-season match?',
    options: [
      { value: 'captain', label: 'The captain, for the whole team' },
      { value: 'each_player', label: 'Every player, for themselves' },
      { value: 'nobody', label: 'Nobody, you just show up' },
    ],
  },
  {
    key: 'late',
    label: 'Your team is 30 minutes late to a match. What happens?',
    options: [
      { value: 'nothing', label: 'Nothing, the other team waits' },
      { value: 'map', label: 'You forfeit the first map' },
      { value: 'series', label: 'You forfeit the series' },
    ],
  },
  {
    key: 'forfeits',
    label: 'What happens to a team with 2 forfeits in a season?',
    options: [
      { value: 'warning', label: 'It gets a warning' },
      { value: 'removed', label: "It's removed from the season" },
      { value: 'points', label: 'It loses its place in the standings' },
    ],
  },
]

export type ProofKind = 'current_cod' | 'last_cod' | 'cmg' | 'console_kings'
/** In the order Staff want them: the current game first, then the fallbacks. */
export const PROOF_KINDS: { value: ProofKind; label: string; short: string; needsLink: boolean }[] = [
  { value: 'current_cod', label: 'Rank in the current CoD', short: 'Current CoD', needsLink: false },
  { value: 'last_cod', label: 'No current rank: their most recent CoD', short: 'Most recent CoD', needsLink: false },
  { value: 'cmg', label: 'Neither: their CMG record', short: 'CMG record', needsLink: true },
  { value: 'console_kings', label: 'Neither: their Console Kings account', short: 'Console Kings', needsLink: true },
]
export const proofKind = (k: string) => PROOF_KINDS.find((p) => p.value === k) ?? PROOF_KINDS[0]!

/** Why a proof can't be uploaded yet, or null. */
export function proofProblem(kind: ProofKind | '', url: string): string | null {
  if (!kind) return 'Pick what the screenshot shows.'
  const link = url.trim()
  if (proofKind(kind).needsLink && !link) return 'Add the link to their profile too.'
  if (link && (!/^https:\/\/\S+$/.test(link) || link.length > 300)) return 'The link has to start with https://'
  return null
}

export interface ApplicationPlayer {
  user_id: string
  name: string
  avatar_url: string | null
  role: string
  is_captain: boolean
  rank: CodRank | null
  confirmed_rank: CodRank | null
  needs_proof: boolean
  proof: { kind: ProofKind; url: string | null; path: string } | null
  /** Has proof on file but isn't a player on the team now (approved teams only). */
  former?: boolean
}

/** What the page noticed while the answers were typed. Hints for Staff, never a reason to refuse by itself. */
export interface Signals {
  /** Seconds spent with an answer box in focus. */
  seconds: number
  /** Blocked paste and drop attempts. */
  pastes: number
  /** Times a lot of text appeared in one go (an extension, an autofill or dictation). */
  bursts: number
  burst_chars: number
}
export const noSignals = (): Signals => ({ seconds: 0, pastes: 0, bursts: 0, burst_chars: 0 })
export function readSignals(v: unknown): Signals {
  const o = (v ?? {}) as Record<string, unknown>
  const n = (k: string) => (typeof o[k] === 'number' && Number.isFinite(o[k]) ? Math.max(0, Math.round(o[k] as number)) : 0)
  return { seconds: n('seconds'), pastes: n('pastes'), bursts: n('bursts'), burst_chars: n('burst_chars') }
}

/** One input that adds this much isn't a key press, a suggested word or a swiped one. */
export const BURST_CHARS = 40
/** Characters a second (over the whole form) faster than people type while thinking: about 100 words a minute. */
const FAST_TYPING = 8.5

export type Answers = Partial<Record<QuestionKey, string>>
export const answerLength = (s: string | undefined) => (s ?? '').trim().length

/** "42 minutes writing · 2 paste attempts · …" plus what's worth a second look. */
export function signalSummary(s: Signals, answers: Answers): { time: string; flags: string[] } {
  const chars = Object.values(answers).reduce((n, a) => n + answerLength(a), 0)
  const minutes = Math.round(s.seconds / 60)
  const time = minutes < 1 ? 'Under a minute writing' : `${minutes} ${minutes === 1 ? 'minute' : 'minutes'} writing`
  const flags: string[] = []
  if (s.pastes) flags.push(`Tried to paste ${s.pastes === 1 ? 'once' : `${s.pastes} times`} (blocked)`)
  if (s.bursts) {
    flags.push(`${s.burst_chars} characters appeared all at once${s.bursts > 1 ? ` in ${s.bursts} goes` : ''} (a tool or dictation)`)
  }
  if (chars > 0 && chars / Math.max(s.seconds, 1) > FAST_TYPING) flags.push('Written faster than most people type')
  return { time, flags }
}

export interface DraftState {
  questions: readonly QuestionKey[]
  answers: Answers
  quiz: Partial<Record<QuizKey, string>>
  players: readonly ApplicationPlayer[]
  playersNeeded: number
  ranksConfirmed: boolean
}

export interface ChecklistItem {
  key: 'players' | 'answers' | 'quiz' | 'proofs' | 'ranks'
  label: string
  done: boolean
}

/** What's left before it can be submitted, in page order. */
export function checklist(d: DraftState): ChecklistItem[] {
  const answered = d.questions.filter((q) => {
    const n = answerLength(d.answers[q])
    return n >= ANSWER_MIN && n <= ANSWER_MAX
  }).length
  const need = d.players.filter((p) => p.needs_proof)
  const proven = need.filter((p) => p.proof).length
  const items: ChecklistItem[] = []
  if (d.playersNeeded > 0) items.push({ key: 'players', label: `${d.playersNeeded} more ${d.playersNeeded === 1 ? 'player' : 'players'}`, done: false })
  if (need.length) items.push({ key: 'proofs', label: `Proof of rank: ${proven} of ${need.length}`, done: proven === need.length })
  items.push(
    { key: 'ranks', label: 'Ranks confirmed', done: d.ranksConfirmed },
    { key: 'answers', label: `Questions: ${answered} of ${d.questions.length}`, done: answered === d.questions.length },
    { key: 'quiz', label: 'Rules check', done: QUIZ.every((q) => d.quiz[q.key]) },
  )
  return items
}
export const canSubmit = (d: DraftState) => checklist(d).every((i) => i.done)

/** "Diamond (was Platinum when confirmed)": a rank edited after the application came in. */
export function rankNote(p: Pick<ApplicationPlayer, 'rank' | 'confirmed_rank'>): string {
  const now = p.rank ? RANK_LABELS[p.rank] : 'No rank'
  return p.confirmed_rank && p.confirmed_rank !== p.rank ? `${now} (was ${RANK_LABELS[p.confirmed_rank]} when confirmed)` : now
}

export type ApplicationStatus = 'none' | 'draft' | 'submitted' | 'changes'

export interface MyApplication {
  team_id: string
  team_name: string
  tag: string
  season: string
  players_needed: number
  status: ApplicationStatus
  writer: string | null
  mine: boolean
  questions: QuestionKey[]
  division: string | null
  submitted_at: string | null
  review_note: string | null
  answers: Answers
  quiz: Partial<Record<QuizKey, string>>
  signals: unknown
  players: ApplicationPlayer[]
}

/** What My Team, the Dashboard and the page itself say about it. `todo` = it waits on the viewer. */
export function applicationState(a: Pick<MyApplication, 'status' | 'mine' | 'writer' | 'players_needed' | 'team_name'>): {
  title: string
  text: string
  action: string | null
  todo: boolean
} {
  if (a.status === 'submitted') {
    return {
      title: 'Application sent',
      text: 'League Staff are reading it. They usually answer within 24 to 48 hours. Your team’s entry fee has to be paid before they can approve it.',
      action: 'View status',
      todo: false,
    }
  }
  if (a.status !== 'none' && !a.mine) {
    return {
      title: `${a.writer ?? 'Someone'} is filling out the team application`,
      text: 'One person fills it out for the team. You can take it over if they can’t finish it.',
      action: 'Open',
      todo: false,
    }
  }
  if (a.status === 'changes') {
    return { title: 'Staff need more on your application', text: 'Read their note, add to your answers and send it again.', action: 'Continue', todo: true }
  }
  if (a.status === 'draft') {
    return { title: 'Finish your team application', text: 'Staff can’t approve the team until you send it.', action: 'Continue', todo: true }
  }
  if (a.players_needed > 0) {
    return {
      title: 'Next: your team application',
      text: `It opens once the team has ${MIN_PLAYERS} players (${a.players_needed} to go; a manager doesn’t count).`,
      action: null,
      todo: false,
    }
  }
  return {
    title: 'Fill out your team application',
    text: 'You have 4 players. Staff can’t approve the team until the captain or the manager sends it.',
    action: 'Start',
    todo: true,
  }
}

/** One pending team on Team approvals (admin_team_applications). */
export interface ApplicationReview {
  team_id: string
  status: ApplicationStatus
  recused: boolean
  writer?: string | null
  writer_role?: 'captain' | 'manager' | null
  started_at?: string | null
  submitted_at?: string | null
  review_note?: string | null
  answers?: Answers | null
  signals?: unknown
  quiz_score?: number | null
  players?: ApplicationPlayer[]
}
