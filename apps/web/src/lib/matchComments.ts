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
}

export interface CommentNode extends MatchComment {
  replies: CommentNode[]
  depth: number
  /** The author of the comment this replies to, for replies drawn flatter than their real depth. */
  replyingTo: CommentAuthor | null
}

/** Rows (oldest first) → a tree. Top-level comments newest first; replies oldest first, like a conversation. */
export function buildThread(rows: readonly MatchComment[]): CommentNode[] {
  const nodes = new Map<string, CommentNode>()
  for (const r of rows) nodes.set(r.id, { ...r, replies: [], depth: 0, replyingTo: null })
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
  return roots.sort((a, b) => b.createdAt.localeCompare(a.createdAt))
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
