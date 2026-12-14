import { describe, expect, it } from 'vitest'
import { replayUrl, reviewMatches } from '../vodReview'

// Wed Dec 16, 2026, noon ET. The league week runs Mon Dec 14 to Sun Dec 20.
const now = new Date('2026-12-16T17:00:00Z')
const match = (id: string, scheduledAt: string, over: { status?: string; timeTbd?: boolean } = {}) => ({
  id,
  scheduledAt,
  status: 'scheduled',
  timeTbd: false,
  ...over,
})
const ids = (list: { id: string }[]) => list.map((m) => m.id)

describe('reviewMatches', () => {
  it('lists every match still to play this league week, soonest first', () => {
    const list = [
      match('sun', '2026-12-21T00:00:00Z', { timeTbd: true }), // Sunday 7 PM ET
      match('next', '2026-12-22T01:00:00Z'),
      match('thu', '2026-12-18T01:00:00Z'),
    ]
    expect(ids(reviewMatches(list, now))).toEqual(['thu', 'sun'])
  })

  it('drops played and canceled matches', () => {
    const list = [
      match('done', '2026-12-18T01:00:00Z', { status: 'confirmed' }),
      match('off', '2026-12-18T01:00:00Z', { status: 'cancelled' }),
      match('unreported', '2026-12-15T01:00:00Z'),
      match('left', '2026-12-19T01:00:00Z', { status: 'checkin_open' }),
    ]
    expect(ids(reviewMatches(list, now))).toEqual(['left'])
  })

  it('moves on to the next week with matches', () => {
    const list = [match('a', '2026-12-29T01:00:00Z'), match('b', '2027-01-02T01:00:00Z'), match('c', '2027-01-05T01:00:00Z')]
    expect(ids(reviewMatches(list, now))).toEqual(['a', 'b'])
  })

  it('keeps an overdue match with no agreed time next to this week', () => {
    const list = [match('late', '2026-12-14T00:00:00Z', { timeTbd: true }), match('thu', '2026-12-18T01:00:00Z')]
    expect(ids(reviewMatches(list, now))).toEqual(['late', 'thu'])
  })

  it('is empty with nothing to play', () => {
    expect(reviewMatches([], now)).toEqual([])
  })
})

describe('replayUrl', () => {
  const vod = 'https://www.twitch.tv/videos/2956113819'
  const channel = 'https://www.twitch.tv/hellsentleague'

  it('prefers the replay link', () => {
    expect(replayUrl({ vodUrl: vod, broadcastUrl: channel, live: false })).toBe(vod)
  })
  it('uses a stream link only when it is one video', () => {
    expect(replayUrl({ vodUrl: null, broadcastUrl: vod, live: false })).toBe(vod)
    expect(replayUrl({ vodUrl: null, broadcastUrl: channel, live: false })).toBeNull()
  })
  it('has no replay while the match is live', () => {
    expect(replayUrl({ vodUrl: null, broadcastUrl: vod, live: true })).toBeNull()
  })
})
