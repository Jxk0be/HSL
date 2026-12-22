import { mount } from '@vue/test-utils'
import { ref } from 'vue'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import MatchTimeCard from '../MatchTimeCard.vue'

vi.mock('@/composables/useMatchActions', () => ({
  loadSetTimes: vi.fn(async () => []),
  matchTimeActions: {},
  useMatchTimeProposals: () => ({ proposals: ref([]), loading: ref(false), reload: vi.fn() }),
}))

// Tuesday noon ET; the teams agree by Wednesday 5 PM and start by Sunday 7 PM.
const PLAY_BY = '2027-01-11T00:00:00.000Z'
const match = {
  id: 'm', status: 'scheduled', stage: 'regular', scheduledAt: PLAY_BY, defaultAt: PLAY_BY, timeTbd: true, playBy: PLAY_BY,
  scheduleBy: '2027-01-06T22:00:00.000Z' as string | null, timeSetByStaff: false,
  home: { id: 'a', tag: 'ALP', name: 'Alpha' }, away: { id: 'b', tag: 'BRV', name: 'Bravo' },
}
const text = (over: Partial<typeof match> = {}) => {
  const w = mount(MatchTimeCard, { props: { match: { ...match, ...over }, captainOf: 'a' }, global: { stubs: { RouterLink: true } } })
  return { all: w.text().replace(/\s+/g, ' '), button: w.findAll('button').some((b) => /Propose/.test(b.text())) }
}

describe('MatchTimeCard with an "agree by" deadline', () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: new Date('2027-01-05T17:00:00Z'), toFake: ['Date'] })
    return () => vi.useRealTimers()
  })
  it('asks the teams to agree, and never mentions a forfeit', () => {
    const t = text()
    expect(t.all).toMatch(/or Staff pick it for you/)
    expect(t.all).not.toMatch(/forfeit/i)
    expect(t.button).toBe(true)
  })
  it('is in the hands of Staff after the deadline', () => {
    vi.setSystemTime(new Date('2027-01-06T22:00:00Z'))
    expect(text()).toMatchObject({ all: expect.stringMatching(/Staff are setting it/), button: false })
    expect(text({ timeTbd: false, scheduledAt: '2027-01-09T01:00:00Z' })).toMatchObject({ all: expect.stringMatching(/Only Staff can move it now/), button: false })
  })
  it('locks a time that Staff set, even before the deadline', () => {
    expect(text({ timeTbd: false, scheduledAt: '2027-01-09T01:00:00Z', timeSetByStaff: true })).toMatchObject({ all: expect.stringMatching(/Only Staff can change it/), button: false })
  })
  it('keeps the older rules without one', () => {
    expect(text({ scheduleBy: null })).toMatchObject({ all: expect.stringMatching(/forfeits/), button: true })
  })
})
