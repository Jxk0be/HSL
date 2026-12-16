import { describe, expect, it } from 'vitest'
import {
  buildThread,
  canReply,
  commentProblem,
  indentOf,
  liveCount,
  topLevelUsed,
  COMMENT_MAX_INDENT,
  type MatchComment,
} from '../matchComments'

const author = (id: string) => ({ id, activisionId: `${id}#1`, discordUsername: null, avatarUrl: null, isPlayer: true, teamTag: null, staffRole: null })
const comment = (id: string, over: Partial<MatchComment> = {}): MatchComment => ({
  id,
  parentId: null,
  author: author('u-' + id),
  body: 'text ' + id,
  createdAt: '2026-12-16T10:00:00Z',
  editedAt: null,
  deleted: false,
  removedByStaff: false,
  removedReason: null,
  removedBody: null,
  mine: false,
  ...over,
})

describe('buildThread', () => {
  it('nests replies, newest top-level first, replies oldest first', () => {
    const rows = [
      comment('a', { createdAt: '2026-12-16T10:00:00Z' }),
      comment('b', { createdAt: '2026-12-16T11:00:00Z' }),
      comment('a1', { parentId: 'a', createdAt: '2026-12-16T12:00:00Z' }),
      comment('a2', { parentId: 'a', createdAt: '2026-12-16T13:00:00Z' }),
      comment('a1x', { parentId: 'a1', createdAt: '2026-12-16T14:00:00Z' }),
    ]
    const t = buildThread(rows)
    expect(t.map((n) => n.id)).toEqual(['b', 'a'])
    const a = t[1]!
    expect(a.replies.map((n) => n.id)).toEqual(['a1', 'a2'])
    expect(a.replies[0]!.replies[0]!.depth).toBe(2)
    expect(a.replies[0]!.replies[0]!.replyingTo?.id).toBe('u-a1')
  })
  it('drops replies whose parent is missing', () => {
    expect(buildThread([comment('x', { parentId: 'gone' })])).toEqual([])
  })
})

describe('counts and rules', () => {
  it('counts live comments and the viewer’s top-level ones (Staff removals count)', () => {
    const rows = [
      comment('a', { mine: true }),
      comment('b', { mine: true, deleted: true, removedByStaff: true }),
      comment('c', { mine: true, deleted: true }),
      comment('d', { mine: true, parentId: 'x' }),
      comment('e'),
    ]
    expect(liveCount(rows)).toBe(3)
    expect(topLevelUsed(rows)).toBe(2)
  })
  it('only replies to other people’s live comments', () => {
    const viewer = { signedIn: true, banned: false }
    expect(canReply(comment('a'), viewer)).toBe(true)
    expect(canReply(comment('a', { mine: true }), viewer)).toBe(false)
    expect(canReply(comment('a', { deleted: true, author: null }), viewer)).toBe(false)
    expect(canReply(comment('a'), { signedIn: true, banned: true })).toBe(false)
    expect(canReply(comment('a'), { signedIn: false, banned: false })).toBe(false)
  })
  it('explains what is wrong with a draft', () => {
    const terms = [{ term: 'spic', wholeWord: true }]
    expect(commentProblem('   ', terms)).toMatch(/Write something/)
    expect(commentProblem('a'.repeat(1001), terms)).toMatch(/1000/)
    expect(commentProblem('a\n'.repeat(22), terms)).toMatch(/line breaks/)
    expect(commentProblem('$pic', terms)).toMatch(/hate speech/)
    expect(commentProblem('this is fucking great', terms)).toBeNull()
  })
  it('caps the indentation', () => {
    expect(indentOf(1)).toBe(1)
    expect(indentOf(9)).toBe(COMMENT_MAX_INDENT)
  })
})
