import { describe, expect, it } from 'vitest'
import {
  buildThread,
  canReply,
  commentProblem,
  indentOf,
  liveCount,
  topLevelUsed,
  bodySegments,
  insertMention,
  mentionHandle,
  mentionOptions,
  draftSegments,
  applyVote,
  mentionQueryAt,
  mentionTokens,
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
  mentions: [],
  likes: 0,
  dislikes: 0,
  myVote: 0,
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

describe('mentions', () => {
  it('reads handles like the database (lower case, no trailing dot, no repeats)', () => {
    expect(mentionTokens('hey @Cowboy27, @cowboy27 and @p0pz#3455232. email a@b')).toEqual(['cowboy27', 'p0pz#3455232', 'b'])
    expect(mentionTokens('no mentions here')).toEqual([])
    expect(mentionTokens('@zed.')).toEqual(['zed'])
  })
  it('turns resolved handles into links and leaves the rest as text', () => {
    const m = { id: 'u1', handle: 'cowboy27', kind: 'player' as const, isPlayer: true }
    expect(bodySegments('gg @Cowboy27! and @nobody', [m])).toEqual([
      { text: 'gg ' },
      { text: '@Cowboy27', mention: m },
      { text: '! and @nobody' },
    ])
    expect(bodySegments('plain', [])).toEqual([{ text: 'plain' }])
  })
  it('finds the @query before the caret', () => {
    expect(mentionQueryAt('hi @cow', 7)).toEqual({ start: 3, query: 'cow' })
    expect(mentionQueryAt('@', 1)).toEqual({ start: 0, query: '' })
    expect(mentionQueryAt('mail a@b', 8)).toBeNull()
    expect(mentionQueryAt('hi @cow there', 13)).toBeNull()
  })
  it('uses the short name unless someone else shares it', () => {
    expect(mentionHandle('cowboy27#8440967', ['cowboy27#8440967', 'other#1'])).toBe('cowboy27')
    expect(mentionHandle('twin#1', ['twin#1', 'Twin#2'])).toBe('twin#1')
    // A team tag means the team, so a player named like it gets the full ID.
    expect(mentionHandle('snt#9', ['snt#9'], ['SNT'])).toBe('snt#9')
  })
  it('marks known handles in the text being typed', () => {
    const known = new Set(['zvas', 'popz'])
    expect(draftSegments('gg @zVaS and @nobody, @PoPz.', (h) => known.has(h))).toEqual([
      { text: 'gg ', mention: false },
      { text: '@zVaS', mention: true },
      { text: ' and @nobody, ', mention: false },
      { text: '@PoPz', mention: true },
      { text: '.', mention: false },
    ])
  })
  it('keeps the best five, teams first', () => {
    const o = (kind: 'team' | 'player', id: string, score: number) => ({ kind, id, name: id, handle: id, imageUrl: null, score })
    const picked = mentionOptions([o('player', 'p1', 90), o('team', 't1', 50), o('player', 'p2', 80), o('player', 'p3', 70), o('player', 'p4', 60), o('player', 'p5', 40), o('team', 't2', 10)])
    expect(picked.map((x) => x.id)).toEqual(['t1', 'p1', 'p2', 'p3', 'p4'])
  })
  it('inserts the handle with one space after it', () => {
    expect(insertMention('hi @co there', 3, 3, 'cowboy27')).toEqual({ text: 'hi @cowboy27 there', caret: 13 })
    expect(insertMention('@c', 0, 2, 'cowboy27')).toEqual({ text: '@cowboy27 ', caret: 10 })
  })
})

describe('votes', () => {
  it('lists the 3 most liked top-level comments first, then newest first', () => {
    const rows = [
      comment('a', { createdAt: '2026-12-16T10:00:00Z', likes: 5 }),
      comment('b', { createdAt: '2026-12-16T11:00:00Z', likes: 1 }),
      comment('c', { createdAt: '2026-12-16T12:00:00Z', likes: 5 }),
      comment('d', { createdAt: '2026-12-16T13:00:00Z', likes: 0 }),
      comment('e', { createdAt: '2026-12-16T14:00:00Z', likes: 2 }),
      comment('f', { createdAt: '2026-12-16T15:00:00Z', likes: 9, deleted: true }),
      comment('r', { parentId: 'd', createdAt: '2026-12-16T16:00:00Z', likes: 50 }),
    ]
    const t = buildThread(rows)
    expect(t.map((n) => n.id)).toEqual(['c', 'a', 'e', 'f', 'd', 'b'])
    expect(t.filter((n) => n.top).map((n) => n.id)).toEqual(['c', 'a', 'e'])
  })
  it('moves the counts with the viewer vote', () => {
    expect(applyVote({ likes: 2, dislikes: 1, myVote: 0 }, 1)).toEqual({ likes: 3, dislikes: 1, myVote: 1 })
    expect(applyVote({ likes: 3, dislikes: 1, myVote: 1 }, -1)).toEqual({ likes: 2, dislikes: 2, myVote: -1 })
    expect(applyVote({ likes: 2, dislikes: 2, myVote: -1 }, 0)).toEqual({ likes: 2, dislikes: 1, myVote: 0 })
  })
})
