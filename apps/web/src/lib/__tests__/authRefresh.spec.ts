import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const db = vi.hoisted(() => ({
  session: null as null | { user: { id: string } },
  profile: null as null | Record<string, unknown>,
  /** The rank rules answer only when this is called. */
  answerRules: () => {},
}))

vi.mock('@/lib/supabase', () => {
  const rows = (data: unknown) => {
    const q: Record<string, unknown> = { then: (ok: (r: unknown) => unknown) => Promise.resolve({ data, error: null }).then(ok) }
    for (const m of ['select', 'eq', 'is', 'order', 'maybeSingle']) q[m] = () => q
    return q
  }
  const rules = new Promise<void>((r) => (db.answerRules = r))
  return {
    supabase: {
      auth: { getSession: async () => ({ data: { session: db.session } }), onAuthStateChange: () => undefined },
      from: (table: string) => rows(table === 'profiles' ? db.profile : []),
      rpc: (fn: string) =>
        fn === 'iridescent_exception_required' || fn === 'crimson_tier_required'
          ? rules.then(() => ({ data: false, error: null }))
          : Promise.resolve({ data: null, error: null }),
    },
  }
})

const settle = () => new Promise((r) => setTimeout(r, 20))
async function start() {
  const { useAuthStore } = await import('@/stores/auth')
  const auth = useAuthStore()
  void auth.init()
  await settle()
  return auth
}

describe('what the first page waits for', () => {
  beforeEach(() => {
    vi.resetModules()
    setActivePinia(createPinia())
    db.session = { user: { id: 'me' } }
  })

  it('signed out: never the rank rules', async () => {
    db.session = null
    expect((await start()).ready).toBe(true)
  })

  it('most players: never the rank rules', async () => {
    db.profile = { cod_rank: 'gold', activision_id: 'Ace#1234567', platform: 'pc', is_player: true }
    const auth = await start()
    expect(auth.ready).toBe(true)
    expect(auth.canPlay).toBe(true)
  })

  it('an Iridescent player waits, so they never see a wrong "needs an exception" notice', async () => {
    db.profile = { cod_rank: 'iridescent', activision_id: 'Ace#1234567', platform: 'pc', is_player: true }
    const auth = await start()
    expect(auth.ready).toBe(false)
    db.answerRules()
    await settle()
    expect(auth.ready).toBe(true)
    expect(auth.canPlay).toBe(true)
  })
})
