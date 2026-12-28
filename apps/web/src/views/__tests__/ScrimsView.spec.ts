import { flushPromises, mount } from '@vue/test-utils'
import { ref } from 'vue'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { Scrim, ScrimBoard } from '@/lib/scrims'
import ScrimsView from '../ScrimsView.vue'

const { api, auth, board } = vi.hoisted(() => ({
  api: { accept: vi.fn(async () => ({ ok: true })), cancel: vi.fn(async () => ({ ok: true })), remove: vi.fn(async () => ({ ok: true })), post: vi.fn(), reload: vi.fn() },
  auth: { isAdmin: false, isOwner: false, isSignedIn: true, team: null as { id: string } | null },
  board: { value: null as ScrimBoard | null },
}))
vi.mock('@/composables/useScrims', () => ({
  useScrims: () => ({ board: ref(board.value), loading: ref(false), error: ref(null), busy: ref(false), now: ref(Date.parse('2027-01-04T18:00:00Z')), ...api }),
}))
vi.mock('@/lib/supabase', () => ({ supabase: {} }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => auth }))

vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} })
HTMLDialogElement.prototype.showModal = function () { this.open = true }
HTMLDialogElement.prototype.close = function () { this.open = false }

const team = (id: string) => ({ id, name: `Team ${id}`, tag: id, logo_url: null, division_id: null, division: null })
const scrim = (o: Partial<Scrim>): Scrim => ({ id: 's', status: 'open', starts_at: '2027-01-05T01:00:00Z', best_of: 5, note: null, team: team('b'), opponent: null, problem: null, channel_id: null, ...o })
const open = async (b: Partial<ScrimBoard>) => {
  board.value = { team_id: 'a', can_manage: true, scrims: [], ...b }
  const w = mount(ScrimsView, { global: { stubs: { RouterLink: true } } })
  await flushPromises()
  const press = async (label: string, where = 'main') => {
    const root = where === 'dialog' ? w.findAll('dialog').find((d) => (d.element as HTMLDialogElement).open)! : w
    await root.findAll('button').find((x) => x.text().startsWith(label))!.trigger('click')
    await flushPromises()
  }
  const labels = () => w.findAll('article button').map((x) => x.text())
  return { w, press, labels }
}

describe('/scrims', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    Object.assign(auth, { isAdmin: false, isOwner: false, team: { id: 'a' } })
  })

  it('accepts only after asking', async () => {
    const { press } = await open({ scrims: [scrim({})] })
    await press('Accept')
    expect(api.accept).not.toHaveBeenCalled()
    await press('Accept', 'dialog')
    expect(api.accept).toHaveBeenCalledExactlyOnceWith('s')
  })

  it('says why a scrim can’t be accepted instead of offering it', async () => {
    const { w, labels } = await open({ scrims: [scrim({ problem: 'Your team has a league match within 2 hours of that time.' })] })
    expect(labels()).toEqual([])
    expect(w.text()).toContain('league match within 2 hours')
  })

  it('players see the list without buttons', async () => {
    const { w, labels } = await open({ can_manage: false, scrims: [scrim({}), scrim({ id: 'm', team: team('a') })] })
    expect(labels()).toEqual([])
    expect(w.findAll('button').some((b) => b.text() === 'Post a scrim')).toBe(false)
  })

  it('Staff take one down with a reason, but not their own team’s', async () => {
    Object.assign(auth, { isAdmin: true })
    const { w, press, labels } = await open({ can_manage: false, scrims: [scrim({}), scrim({ id: 'x', team: team('c'), opponent: team('a'), status: 'set' })] })
    expect(labels()).toHaveLength(1)
    await press('Take down')
    const yes = () => w.findAll('dialog').find((d) => (d.element as HTMLDialogElement).open)!.findAll('button').find((b) => b.text() === 'Take down')!
    expect(yes().attributes('disabled')).toBeDefined()
    await w.findAll('dialog').find((d) => (d.element as HTMLDialogElement).open)!.find('input').setValue('Bad note')
    await yes().trigger('click')
    expect(api.remove).toHaveBeenCalledExactlyOnceWith('s', 'Bad note')
  })

  it('stops at 3 open posts', async () => {
    const { w } = await open({ scrims: ['1', '2', '3'].map((id) => scrim({ id, team: team('a') })) })
    expect(w.text()).toContain('3 open posts')
    expect(w.findAll('button').find((b) => b.text() === 'Post a scrim')!.attributes('disabled')).toBeDefined()
  })
})
