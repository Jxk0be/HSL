import { flushPromises, mount } from '@vue/test-utils'
import { ref } from 'vue'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import TeamsRecruitingView from '../TeamsRecruitingView.vue'

const { remove, removeFlyer } = vi.hoisted(() => ({ remove: vi.fn(async () => ({ ok: true })), removeFlyer: vi.fn(async () => ({ ok: true })) }))
const post = {
  postId: 'p', teamId: 't', teamName: 'Grave Shift', teamTag: 'GRV', logoUrl: null, flyerUrl: 'https://x.test/flyer.webp', bannerUrl: null, division: null, aboveDivision: false, pending: false,
  lookingFor: 'any', roles: [], availability: null, note: null, spots: { open: 1, startersOpen: 1, subsOpen: 0 }, updatedAt: '2027-01-04T00:00:00Z',
}
vi.mock('@/composables/useRecruiting', () => ({
  removeRecruitPost: remove,
  removeFlyer,
  useRecruitBoard: () => ({ posts: ref([post]), loading: ref(false), error: ref(null), reload: vi.fn() }),
  useMyRecruitInterest: () => ({ postIds: ref(new Set()), loading: ref(false), busy: ref(null), interested: vi.fn() }),
}))
vi.mock('@/lib/supabase', () => ({ supabase: {} }))
vi.mock('@/stores/auth', () => ({ useAuthStore: () => ({ isAdmin: true, isSignedIn: true, isOnboarded: true, canPlay: false, team: null, user: { id: 'u' } }) }))

// jsdom has no dialogs or resize observers.
vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} })
HTMLDialogElement.prototype.showModal = function () { this.open = true }
HTMLDialogElement.prototype.close = function () { this.open = false }

const open = async () => {
  const w = mount(TeamsRecruitingView, { global: { stubs: { RouterLink: true, RecruitingTabs: true } } })
  await flushPromises()
  const mine = () => w.findAll('dialog').find((d) => d.text().includes('Take this post down?'))!
  const button = (label: string, inDialog = true) => (inDialog ? mine().findAll('button') : w.findAll('li button')).find((b) => b.text().startsWith(label))!
  await button('Take down', false).trigger('click')
  return { w, button, dialog: () => mine().element as HTMLDialogElement, text: () => mine().text() }
}

describe('Staff taking down a recruiting post', () => {
  beforeEach(() => remove.mockClear())

  it('asks first, naming the team', async () => {
    const { text, dialog } = await open()
    expect(dialog().open).toBe(true)
    expect(text()).toContain("Grave Shift's post")
    expect(remove).not.toHaveBeenCalled()
  })

  it('leaves the post alone on Keep it', async () => {
    const { button, dialog } = await open()
    await button('Keep it').trigger('click')
    expect(dialog().open).toBe(false)
    expect(remove).not.toHaveBeenCalled()
  })

  it('takes it down once confirmed', async () => {
    const { button, dialog } = await open()
    await button('Take down').trigger('click')
    await flushPromises()
    expect(remove).toHaveBeenCalledExactlyOnceWith('p')
    expect(dialog().open).toBe(false)
  })
})

describe('Staff removing a flyer', () => {
  it('asks first and leaves the post up', async () => {
    remove.mockClear()
    const w = mount(TeamsRecruitingView, { global: { stubs: { RouterLink: true, RecruitingTabs: true } } })
    await flushPromises()
    await w.find('button[aria-label="Open Grave Shift\'s flyer"]').trigger('click')
    const press = (dialogText: string) =>
      w.findAll('dialog').find((d) => d.text().includes(dialogText))!.findAll('button').find((b) => b.text() === 'Remove flyer')!.trigger('click')
    await press('Grave Shift')
    expect(removeFlyer).not.toHaveBeenCalled()
    await press('Remove this flyer?')
    await flushPromises()
    expect(removeFlyer).toHaveBeenCalledExactlyOnceWith('p')
    expect(remove).not.toHaveBeenCalled()
  })
})
