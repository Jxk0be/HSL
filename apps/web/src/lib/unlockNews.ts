/** What a player unlocked since we last told them, worded as toasts. Pure; the data comes from take_unlock_news(). */
import { RARITIES, type Rarity } from '@/lib/achievements'
import { nameList } from '@/lib/callingCardLevels'

export interface UnlockNews {
  achievements: { name: string; rarity: Rarity; icon: string; image_url: string | null; xp: number }[]
  /** The new level, or null when it didn't go up. */
  level: number | null
  from_level: number | null
}

export interface UnlockNotice {
  eyebrow: string
  title: string
  detail: string
  to: string
  medal?: { rarity: Rarity; icon: string; imageUrl: string | null }
  level?: number
}

/** At most one notice for achievements and one for the level, however much there is. `cards` = calling cards the level opened. */
export function unlockNotices(news: UnlockNews, cards: readonly string[], userId: string): UnlockNotice[] {
  const out: UnlockNotice[] = []
  const page = `/players/${userId}/achievements`
  const best = [...news.achievements].sort((a, b) => RARITIES.indexOf(b.rarity) - RARITIES.indexOf(a.rarity))[0]
  if (best) {
    const n = news.achievements.length
    const xp = news.achievements.reduce((sum, a) => sum + a.xp, 0)
    out.push({
      eyebrow: n === 1 ? 'Achievement unlocked' : 'New on your profile',
      title: n === 1 ? best.name : `${n} achievements unlocked`,
      detail: xp ? `+${xp.toLocaleString('en-US')} XP` : '',
      to: page,
      medal: { rarity: best.rarity, icon: best.icon, imageUrl: best.image_url },
    })
  }
  if (news.level) {
    out.push({
      eyebrow: 'Level up',
      title: `Level ${news.level}`,
      detail: cards.length ? `Calling ${cards.length === 1 ? 'card' : 'cards'} unlocked: ${nameList(cards)}` : '',
      to: cards.length ? '/calling-cards' : page,
      level: news.level,
    })
  }
  return out
}
