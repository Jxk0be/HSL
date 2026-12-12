import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { groupUnlocks, unlockMessage, type UnlockedMedal } from './unlock_messages.ts'

const SITE = 'https://hsl.example'
const medal = (name: string, rarity = 'epic', imageUrl: string | null = null): UnlockedMedal => ({ name, description: 'Win 8 matches', rarity, imageUrl })
const row = (id: number, user_id: string, achievement_ids: string[], level: number | null = null) => ({ id, attempts: 0, payload: { user_id, achievement_ids, level } })
const player = { id: 'p1', name: 'Kai_ro#1234567' }

Deno.test('everything queued for a player becomes one group', () => {
  assertEquals(groupUnlocks([row(1, 'a', ['x']), row(2, 'b', [], 10), row(3, 'a', ['y', 'x'], 20), row(4, 'a', [], 10)]), [
    { userId: 'a', rowIds: [1, 3, 4], achievementIds: ['x', 'y'], level: 20 },
    { userId: 'b', rowIds: [2], achievementIds: [], level: 10 },
  ])
})

Deno.test('one unlock: name, challenge, rarity, link, no pings', () => {
  const m = unlockMessage(player, [medal('Untouchable', 'legendary', 'https://x/art.webp')], null, SITE)!
  const e = m.embeds![0]!
  assertEquals(m.allowed_mentions, { parse: [] })
  assertEquals(m.content, undefined)
  assertEquals(e.title, 'Kai\\_ro\\#1234567 unlocked Untouchable')
  assertStringIncludes(e.description!, '**Untouchable** · Legendary\nWin 8 matches')
  assertStringIncludes(e.description!, `${SITE}/players/p1/achievements`)
  assertEquals(e.thumbnail, { url: 'https://x/art.webp' })
})

Deno.test('several unlocks and a level share one post, rarest first', () => {
  const e = unlockMessage(player, [medal('Hill King'), medal('Dynasty', 'legendary')], 10, SITE)!.embeds![0]!
  assertStringIncludes(e.title!, 'unlocked 2 achievements')
  assertEquals(e.description!.indexOf('Dynasty') < e.description!.indexOf('Hill King'), true)
  assertStringIncludes(e.description!, 'Also reached **level 10**.')
})

Deno.test('a level alone, nothing left, and a huge list', () => {
  assertStringIncludes(unlockMessage(player, [], 20, SITE)!.embeds![0]!.title!, 'reached level 20')
  assertEquals(unlockMessage(player, [], null, SITE), null)
  const many = Array.from({ length: 40 }, (_, i) => ({ ...medal(`M${i}`.padEnd(40, 'x')), description: '*'.repeat(200) }))
  const e = unlockMessage(player, many, 50, SITE)!.embeds![0]!
  assertStringIncludes(e.description!, 'And 32 more.')
  assertEquals(e.description!.length <= 4096, true)
})
