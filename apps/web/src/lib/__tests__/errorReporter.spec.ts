import { beforeEach, describe, expect, it, vi } from 'vitest'

// The real client throws without VITE_SUPABASE_* env vars (as in CI).
vi.mock('../supabase', () => ({ supabase: { rpc: vi.fn() } }))

import { claimReload, describeError, isStaleChunk } from '../errorReporter'

describe('describeError', () => {
  it('names errors, keeps strings and serializes the rest', () => {
    expect(describeError(new TypeError('x is undefined')).message).toBe('TypeError: x is undefined')
    expect(describeError('boom')).toEqual({ message: 'boom', stack: null })
    expect(describeError({ code: 42 }).message).toBe('{"code":42}')
  })
})

describe('isStaleChunk', () => {
  it.each([
    // The first two are from client_errors: iPhone Safari and Chrome on the live site.
    "'text/html' is not a valid JavaScript MIME type for module script 'https://x.test/assets/RulesView-CtDa4ykp.js'.",
    'Failed to fetch dynamically imported module: https://x.test/assets/MatchesView-GRvRGFhz.js',
    'Importing a module script failed.',
    'error loading dynamically imported module: https://x.test/assets/A.js',
    'Unable to preload CSS for /assets/A.css',
  ])('knows "%s"', (message) => {
    expect(isStaleChunk(new TypeError(message))).toBe(true)
  })
  it('leaves real bugs alone', () => {
    expect(isStaleChunk(new TypeError("Cannot read properties of null (reading 'id')"))).toBe(false)
  })
})

describe('claimReload', () => {
  const store = new Map<string, string>()
  beforeEach(() => {
    store.clear()
    vi.stubGlobal('sessionStorage', {
      getItem: (k: string) => store.get(k) ?? null,
      setItem: (k: string, v: string) => void store.set(k, v),
    })
  })
  it('allows one reload per site version, so a second deploy works too', () => {
    expect(claimReload('aaa')).toBe(true)
    expect(claimReload('aaa')).toBe(false)
    expect(claimReload('bbb')).toBe(true)
    expect(claimReload('bbb')).toBe(false)
  })
  it('never reloads when storage is blocked', () => {
    vi.stubGlobal('sessionStorage', {
      getItem: () => {
        throw new Error('blocked')
      },
    })
    expect(claimReload('aaa')).toBe(false)
  })
})
