import { describe, expect, it } from 'vitest'
import { unlockNotices, type UnlockNews } from '../unlockNews'

const medal = (name: string, rarity: 'common' | 'epic', xp: number) => ({ name, rarity, icon: 'flame', image_url: null, xp })
const news = (over: Partial<UnlockNews>): UnlockNews => ({ achievements: [], level: null, from_level: null, ...over })

describe('unlockNotices', () => {
  it('says nothing when there is no news', () => {
    expect(unlockNotices(news({}), [], 'u')).toEqual([])
  })
  it('names a single achievement with its XP', () => {
    const [n] = unlockNotices(news({ achievements: [medal('Hill King', 'epic', 500)] }), [], 'u')
    expect(n).toMatchObject({ title: 'Hill King', detail: '+500 XP', to: '/players/u/achievements', medal: { rarity: 'epic' } })
  })
  it('puts several in one notice with the rarest medal', () => {
    const list = unlockNotices(news({ achievements: [medal('A', 'common', 1000), medal('B', 'epic', 500), medal('C', 'common', 100)] }), [], 'u')
    expect(list).toHaveLength(1)
    expect(list[0]).toMatchObject({ title: '3 achievements unlocked', detail: '+1,600 XP', medal: { rarity: 'epic' } })
  })
  it('shows a level-up and the calling cards it opened', () => {
    expect(unlockNotices(news({ level: 10, from_level: 8 }), ['Tokyo', 'Cosmic', 'Moth'], 'u')).toMatchObject([
      { title: 'Level 10', detail: 'Calling cards unlocked: Tokyo, Cosmic and 1 more', to: '/calling-cards', level: 10 },
    ])
    expect(unlockNotices(news({ level: 5, from_level: 4 }), [], 'u')[0]).toMatchObject({ detail: '', to: '/players/u/achievements' })
  })
})
