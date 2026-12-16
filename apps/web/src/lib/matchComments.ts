/**
 * Match comments: thread building and the posting rules, mirroring `post_match_comment()` and
 * `match_comment_body()` in the database (which has the final say).
 */
import { findBlockedTerm, type BlockedTerm } from './commentFilter'

export const COMMENT_MAX_LENGTH = 1000
export const COMMENT_MAX_LINE_BREAKS = 20
/** Top-level comments per person per match. Replies are unlimited. */
export const COMMENT_TOP_LEVEL_LIMIT = 3
/** Deeper replies are drawn at this depth (with "replying to …") so phones keep their width. */
export const COMMENT_MAX_INDENT = 3

export interface CommentAuthor {
  id: string
  activisionId: string | null
  discordUsername: string | null
  avatarUrl: string | null
  /** Has a player page (staff-only accounts don't). */
  isPlayer: boolean
  /** Their team's tag in the match's season, if any. */
  teamTag: string | null
  /** Highest staff role (owner/admin/integrity/caster), shown with roleLabel(). */
  staffRole: string | null
}

export interface MatchComment {
  id: string
  parentId: string | null
  /** Null once deleted. */
  author: CommentAuthor | null
  /** Null once deleted. */
  body: string | null
  createdAt: string
  editedAt: string | null
  deleted: boolean
  removedByStaff: boolean
  /** Shown to the author and to Staff. */
  removedReason: string | null
  /** The removed text, for Staff only. */
  removedBody: string | null
  mine: boolean
  /** People this comment @mentions (empty once deleted). */
  mentions: CommentMention[]
  likes: number
  dislikes: number
  /** The viewer's vote: 1 like, -1 dislike, 0 none. */
  myVote: Vote
}

export type Vote = 1 | -1 | 0

/** How many of the most liked top-level comments are listed first. */
export const TOP_COMMENTS = 3

export interface CommentNode extends MatchComment {
  replies: CommentNode[]
  depth: number
  /** The author of the comment this replies to, for replies drawn flatter than their real depth. */
  replyingTo: CommentAuthor | null
  /** One of the most liked top-level comments, listed first. */
  top: boolean
}

/** Rows (oldest first) → a tree. Top-level comments newest first; replies oldest first, like a conversation. */
export function buildThread(rows: readonly MatchComment[]): CommentNode[] {
  const nodes = new Map<string, CommentNode>()
  for (const r of rows) nodes.set(r.id, { ...r, replies: [], depth: 0, replyingTo: null, top: false })
  const roots: CommentNode[] = []
  for (const r of rows) {
    const node = nodes.get(r.id)!
    const parent = r.parentId ? nodes.get(r.parentId) : undefined
    if (parent) {
      node.replyingTo = parent.author
      parent.replies.push(node)
    } else if (!r.parentId) {
      roots.push(node)
    }
  }
  const setDepth = (n: CommentNode, d: number) => {
    n.depth = d
    n.replies.forEach((c) => setDepth(c, d + 1))
  }
  roots.forEach((n) => setDepth(n, 0))
  const newest = (a: CommentNode, b: CommentNode) => b.createdAt.localeCompare(a.createdAt)
  // The most liked (at least one like; ties: newer first), then everything else newest first.
  const top = roots.filter((n) => !n.deleted && n.likes > 0).sort((a, b) => b.likes - a.likes || newest(a, b)).slice(0, TOP_COMMENTS)
  for (const n of top) n.top = true
  return [...top, ...roots.filter((n) => !n.top).sort(newest)]
}

/** The counts after the viewer changes their vote (shown before the server answers). */
export function applyVote(c: Pick<MatchComment, 'likes' | 'dislikes' | 'myVote'>, next: Vote): Pick<MatchComment, 'likes' | 'dislikes' | 'myVote'> {
  const likes = c.likes - (c.myVote === 1 ? 1 : 0) + (next === 1 ? 1 : 0)
  const dislikes = c.dislikes - (c.myVote === -1 ? 1 : 0) + (next === -1 ? 1 : 0)
  return { likes, dislikes, myVote: next }
}

/** Comments that are not deleted. */
export function liveCount(rows: readonly MatchComment[]): number {
  return rows.filter((r) => !r.deleted).length
}

/** How many of the viewer's top-level comments count toward the limit (live, or removed by Staff). */
export function topLevelUsed(rows: readonly MatchComment[]): number {
  return rows.filter((r) => r.mine && !r.parentId && (!r.deleted || r.removedByStaff)).length
}

/** Why a comment can't be posted as typed, or null. */
export function commentProblem(body: string, terms: readonly BlockedTerm[]): string | null {
  const text = body.replace(/\r/g, '').trim()
  if (!text) return 'Write something first.'
  if (text.length > COMMENT_MAX_LENGTH) return `Keep comments under ${COMMENT_MAX_LENGTH} characters.`
  if ((text.match(/\n/g)?.length ?? 0) > COMMENT_MAX_LINE_BREAKS) return `Use fewer line breaks (${COMMENT_MAX_LINE_BREAKS} at most).`
  if (findBlockedTerm(text, terms)) return "Slurs and hate speech aren't allowed here (swearing is fine)."
  return null
}

/** The viewer may reply: signed in, not banned, someone else's live comment. */
export function canReply(c: MatchComment, viewer: { signedIn: boolean; banned: boolean }): boolean {
  return viewer.signedIn && !viewer.banned && !c.deleted && !c.mine && c.author !== null
}

/** Visual indentation for a node (capped). */
export function indentOf(depth: number): number {
  return Math.min(depth, COMMENT_MAX_INDENT)
}

// ---------------------------------------------------------------------------------------------
// @mentions (resolved by `comment_mentions()` in the database; these draw and suggest them)
// ---------------------------------------------------------------------------------------------
export interface CommentMention {
  /** A profile id, or a team id when kind is 'team'. */
  id: string
  /** As typed, lower case: "cowboy27", "cowboy27#8440967" or a team tag ("snt"). */
  handle: string
  kind: 'player' | 'team'
  isPlayer: boolean
}

/** Same characters as the database: anything up to a space or punctuation, minus a trailing . or -. */
const MENTION_RE = /@([^\s@,;:!?()<>"'[\]{}]+)/g
const trimHandle = (s: string) => s.replace(/[.-]+$/, '')

/** The @handles in a text, lower case, first use first, no repeats. Mirrors `comment_mentions()`. */
export function mentionTokens(body: string): string[] {
  const seen = new Set<string>()
  for (const m of body.matchAll(MENTION_RE)) {
    const t = trimHandle(m[1] ?? '').toLowerCase()
    if (t) seen.add(t)
  }
  return [...seen]
}

export type BodySegment = { text: string } | { text: string; mention: CommentMention }

/** A comment's text cut into plain runs and mention links (only handles the server resolved). */
export function bodySegments(body: string, mentions: readonly CommentMention[]): BodySegment[] {
  if (!mentions.length) return [{ text: body }]
  const byHandle = new Map(mentions.map((m) => [m.handle.toLowerCase(), m]))
  const out: BodySegment[] = []
  let last = 0
  for (const m of body.matchAll(MENTION_RE)) {
    const handle = trimHandle(m[1] ?? '')
    const mention = byHandle.get(handle.toLowerCase())
    if (!mention || m.index === undefined) continue
    if (m.index > last) out.push({ text: body.slice(last, m.index) })
    out.push({ text: '@' + handle, mention })
    last = m.index + 1 + handle.length
  }
  if (last < body.length) out.push({ text: body.slice(last) })
  return out
}

/**
 * The text being typed, cut so known @handles can be drawn as mentions (the comment box's
 * highlight). `isKnown` gets the handle in lower case.
 */
export function draftSegments(text: string, isKnown: (handle: string) => boolean): { text: string; mention: boolean }[] {
  const out: { text: string; mention: boolean }[] = []
  let last = 0
  for (const m of text.matchAll(MENTION_RE)) {
    const handle = trimHandle(m[1] ?? '')
    if (!handle || m.index === undefined || !isKnown(handle.toLowerCase())) continue
    if (m.index > last) out.push({ text: text.slice(last, m.index), mention: false })
    out.push({ text: '@' + handle, mention: true })
    last = m.index + 1 + handle.length
  }
  if (last < text.length) out.push({ text: text.slice(last), mention: false })
  return out
}

/** The "@query" being typed just before the caret, or null. */
export function mentionQueryAt(text: string, caret: number): { start: number; query: string } | null {
  const before = text.slice(0, caret)
  const m = /(^|\s)@([^\s@,;:!?()<>"'[\]{}]*)$/.exec(before)
  if (!m) return null
  return { start: caret - m[2]!.length - 1, query: m[2]! }
}

/**
 * The handle to insert for a player: the short name when nobody else has it and no team of the
 * season uses it as a tag (a tag means the team), else the full ID.
 */
export function mentionHandle(activisionId: string, allIds: readonly (string | null)[], tags: readonly string[] = []): string {
  const short = activisionId.replace(/#\d+$/, '')
  const low = short.toLowerCase()
  const same = allIds.filter((id) => id && id.replace(/#\d+$/, '').toLowerCase() === low).length
  return same > 1 || tags.some((t) => t.toLowerCase() === low) ? activisionId : short
}

/** Most suggestions shown at once after "@". */
export const MENTION_SUGGESTIONS = 5

export interface MentionOption {
  kind: 'team' | 'player'
  id: string
  /** Team name, or the player's shown name. */
  name: string
  /** What goes after "@". */
  handle: string
  imageUrl: string | null
  score: number
}

/**
 * The suggestions to show: the best-scoring teams and players together, at most five, teams first
 * (like a member list with its sections).
 */
export function mentionOptions(options: readonly MentionOption[], max = MENTION_SUGGESTIONS): MentionOption[] {
  const top = [...options].sort((a, b) => b.score - a.score || a.name.localeCompare(b.name)).slice(0, max)
  return [...top.filter((o) => o.kind === 'team'), ...top.filter((o) => o.kind === 'player')]
}

/** Text with "@query" (from `start`, `length` long) replaced by "@handle ". Returns the new text and caret. */
export function insertMention(text: string, start: number, length: number, handle: string): { text: string; caret: number } {
  const insert = `@${handle} `
  const next = text.slice(0, start) + insert + text.slice(start + length).replace(/^ /, '')
  return { text: next, caret: start + insert.length }
}
