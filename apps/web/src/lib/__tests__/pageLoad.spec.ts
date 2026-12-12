import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ARRIVE_MS, HANDOVER_MS, MAX_COVER_MS, MIN_COVER_MS, createPageLoad } from '../pageLoad'

beforeEach(() => void vi.useFakeTimers())
afterEach(() => void vi.useRealTimers())

describe('pageLoad', () => {
  it('covers while a new page loads, and through a handover to its panels', () => {
    const p = createPageLoad()
    p.begin()
    expect(p.covered.value).toBe(false)
    const page = p.enter('Loading teams…')
    expect(p.covered.value).toBe(true)
    expect(p.label.value).toBe('Loading teams…')
    vi.advanceTimersByTime(2000)
    page()
    const panel = p.enter('Loading…')
    vi.advanceTimersByTime(HANDOVER_MS * 3)
    expect(p.covered.value).toBe(true)
    panel()
    vi.advanceTimersByTime(HANDOVER_MS)
    expect(p.covered.value).toBe(false)
  })

  it('leaves later loading on the same page in place', () => {
    const p = createPageLoad()
    p.begin()
    vi.advanceTimersByTime(ARRIVE_MS)
    p.enter('Loading…')
    expect(p.covered.value).toBe(false)
  })

  it('covers the first visit at once, and uncovers a page with nothing to load', () => {
    const p = createPageLoad()
    p.begin({ cover: true })
    expect(p.covered.value).toBe(true)
    vi.advanceTimersByTime(MIN_COVER_MS - 1)
    expect(p.covered.value).toBe(true)
    vi.advanceTimersByTime(1)
    expect(p.covered.value).toBe(false)
  })

  it('plays for the minimum time on a fast load, and adds nothing to a slow one', () => {
    const p = createPageLoad()
    p.begin()
    const fast = p.enter('a')
    vi.advanceTimersByTime(100)
    fast()
    vi.advanceTimersByTime(MIN_COVER_MS - 101)
    expect(p.covered.value).toBe(true)
    vi.advanceTimersByTime(1)
    expect(p.covered.value).toBe(false)

    p.begin()
    const slow = p.enter('b')
    vi.advanceTimersByTime(MIN_COVER_MS * 2)
    slow()
    vi.advanceTimersByTime(HANDOVER_MS)
    expect(p.covered.value).toBe(false)
  })

  it('stays covered when leaving a page that is still loading', () => {
    const p = createPageLoad()
    p.begin()
    const first = p.enter('a')
    p.begin()
    first()
    p.enter('b')
    vi.advanceTimersByTime(1000)
    expect(p.covered.value).toBe(true)
  })

  it('never covers for longer than the limit', () => {
    const p = createPageLoad()
    p.begin()
    const leave = p.enter('a')
    vi.advanceTimersByTime(MAX_COVER_MS)
    expect(p.covered.value).toBe(false)
    leave()
    p.begin()
    p.enter('b')
    expect(p.covered.value).toBe(true)
  })
})
