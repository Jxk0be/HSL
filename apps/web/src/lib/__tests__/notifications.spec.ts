import { describe, expect, it } from 'vitest'
import { arrivals, badgeText, isPersonNotice, relativeTime, unreadCount, type Notice } from '../notifications'

const notice = (id: string, over: Partial<Notice> = {}): Notice => ({
  id,
  kind: 'comment_reply',
  title: 't',
  body: null,
  link: null,
  imageUrl: null,
  eventAt: null,
  createdAt: '2026-12-16T12:00:00Z',
  readAt: null,
  ...over,
})

describe('notifications', () => {
  it('counts unread and keeps the badge short', () => {
    expect(unreadCount([notice('a'), notice('b', { readAt: '2026-12-16T12:01:00Z' })])).toBe(1)
    expect(badgeText(3)).toBe('3')
    expect(badgeText(12)).toBe('9+')
  })
  it('says how long ago', () => {
    const now = Date.parse('2026-12-16T12:00:00Z')
    expect(relativeTime('2026-12-16T11:59:30Z', now)).toBe('just now')
    expect(relativeTime('2026-12-16T11:55:00Z', now)).toBe('5m ago')
    expect(relativeTime('2026-12-16T09:00:00Z', now)).toBe('3h ago')
    expect(relativeTime('2026-12-14T12:00:00Z', now)).toBe('2d ago')
    expect(relativeTime('2026-12-01T12:00:00Z', now)).toMatch(/Dec/)
  })
  it('finds new unread arrivals', () => {
    const before = [notice('a')]
    const after = [notice('c'), notice('b', { readAt: '2026-12-16T12:01:00Z' }), notice('a')]
    expect(arrivals(before, after).map((n) => n.id)).toEqual(['c'])
  })
  it('knows which notices are about a person', () => {
    expect(isPersonNotice('comment_mention')).toBe(true)
    expect(isPersonNotice('match_reminder')).toBe(false)
  })
})
