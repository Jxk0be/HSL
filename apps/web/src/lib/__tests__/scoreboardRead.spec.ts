import { beforeEach, describe, expect, it, vi } from 'vitest'
import { nextTick, ref } from 'vue'
import { emptySheet, type Sheet } from '../casterStats'
import type { Board } from '../scoreboard'

const readScoreboard = vi.fn()
const searchStatPlayers = vi.fn()
vi.mock('@/composables/useCaster', () => ({ readScoreboard, searchStatPlayers }))
const { useScoreboardRead } = await import('@/composables/useScoreboardRead')

const board: Board = {
  mode: 'Hardpoint',
  map: 'Sentry',
  teams: [
    { name: 'A', score: 89, players: [{ name: 'Oracle', kills: 18, deaths: 23 }, { name: 'Guest', kills: 9, deaths: 24 }] },
    { name: 'B', score: 250, players: [{ name: 'face', kills: 40, deaths: 13 }, { name: 'sanity', kills: 34, deaths: 7 }] },
  ],
}
const option = (key: string, name: string) => ({ key, name })

function setup() {
  const form = ref<Sheet | null>(emptySheet(2))
  const api = useScoreboardRead({
    matchId: ref('match'),
    form,
    result: ref([{ number: 1, mode: 'Hardpoint', map: 'Sentry', homeScore: 250, awayScore: 89 }]),
    teams: () => ({
      home: { tag: 'SNT', name: 'Saints', roster: [option('1', 'face#1'), option('2', 'Wilt#2')] },
      away: { tag: 'LJ', name: 'Lost Judgement', roster: [option('3', 'Oracle#3')] },
    }),
  })
  return { form, api }
}

beforeEach(() => {
  localStorage.clear()
  readScoreboard.mockReset().mockResolvedValue({ ok: true, value: board })
  searchStatPlayers.mockReset().mockImplementation(async (_m: string, q: string) => (q === 'Guest' ? [option('9', 'guest#99'), option('8', 'Guesty')] : []))
})

describe('useScoreboardRead', () => {
  it('fills the map, finds a guest by exact name, remembers a picked name and can undo', async () => {
    const { form, api } = setup()
    expect(await api.read(1, 'p')).toEqual({ ok: true })
    const m = form.value!.maps[0]!
    expect(m.home.map((l) => [l.key, l.kills, l.deaths])).toEqual([['1', 40, 13], ['', 34, 7], ['', null, null], ['', null, null]])
    expect(m.away[1]).toEqual({ key: '9', name: 'guest#99', kills: 9, deaths: 24 })
    expect(api.reads.value[1]!.items.map((i) => [i.board, i.kind])).toEqual([['sanity', 'pick'], ['Guest', 'check']])

    m.home = m.home.map((l, i) => (i === 1 ? { ...l, key: '2', name: 'Wilt#2' } : l))
    await nextTick()
    expect(api.reads.value[1]!.items.map((i) => i.board)).toEqual(['Guest'])

    // The next map knows both: sanity from what was remembered, Guest from map 1.
    await api.read(2, 'p')
    expect(form.value!.maps[1]!.home[1]!.key).toBe('2')
    expect(form.value!.maps[1]!.away[1]!.key).toBe('9')
    expect(api.reads.value[2]!.items).toEqual([])

    api.undo(1)
    expect(m.home.every((l) => !l.key && l.kills == null)).toBe(true)
    expect(api.reads.value[1]).toBeUndefined()
  })

  it('leaves the sheet alone when the screenshot can’t be read', async () => {
    readScoreboard.mockResolvedValue({ ok: false, message: 'No scoreboard' })
    const { form, api } = setup()
    expect(await api.read(1, 'p')).toEqual({ ok: false, message: 'No scoreboard' })
    expect(form.value).toEqual(emptySheet(2))
    expect(api.reading.value).toBeNull()
  })

  it('doesn’t remember the wrong player when rows move up', async () => {
    const { form, api } = setup()
    await api.read(1, 'p')
    const m = form.value!.maps[0]!
    m.home = [m.home[1]!, { key: '1', name: 'face#1', kills: 1, deaths: 1 }]
    await nextTick()
    expect(localStorage.getItem('hal:scoreboard-names')).toBeNull()
  })
})
