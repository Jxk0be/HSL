import { assert, assertEquals } from 'jsr:@std/assert@1'
import { directionLabel, flagMessage, integrityChannelOverwrites, outcomeMessage, rankChangeLine, rankChangeMessage, rankOutcomeMessage, rankText, type IntegrityFlag, type RankChange } from './integrity_feed.ts'

const SITE = 'https://hsl.example'
const flag: IntegrityFlag = {
  id: 'r1',
  direction: 'high',
  maps: 12,
  kills: 300,
  deaths: 150,
  map_wins: 9,
  kd_pct: 98.5,
  win_pct_pct: 90,
  score: 95.5,
  pool_size: 40,
  division: 'Contender',
  season: 'Season 2',
  player: {
    user_id: 'u1',
    discord_username: 'smurf_king',
    discord_id: '123',
    activision_id: 'Smurf#1234567',
    platform: 'xbox',
    cod_rank: 'top250',
    team: { name: 'Night Owls', tag: 'NO', division: 'Contender', captain: true },
  },
}

Deno.test('flag post pings the Integrity Director role only and lists contact and stats', () => {
  const m = flagMessage(flag, SITE, 'role1')
  assertEquals(m.content, '<@&role1> New player to review')
  assertEquals(m.allowed_mentions, { parse: [], roles: ['role1'] })
  const e = m.embeds![0]!
  assertEquals(e.url, `${SITE}/admin/integrity`)
  assert(e.description!.startsWith('Far above the Contender division in Season 2.'))
  const contact = e.fields!.find((f) => f.name === 'Contact')!.value
  assert(contact.includes('<@123> (smurf\\_king)'))
  assert(contact.includes('Rank on profile: Top 250'))
  assert(e.fields!.find((f) => f.name === 'Team')!.value.includes('captain'))
  assert(e.fields!.find((f) => f.name === 'Stats this season')!.value.includes('K/D 2.00'))
})

Deno.test('flag post without a role id pings nobody', () => {
  const m = flagMessage(flag, SITE, null)
  assertEquals(m.content, undefined)
  assertEquals(m.allowed_mentions, { parse: [] })
})

Deno.test('direction labels', () => {
  assertEquals(directionLabel('low', null), 'Far below their division')
  assertEquals(directionLabel('high', 'Premier'), 'Far above the Premier division')
})

Deno.test('outcome edits drop the ping', () => {
  const base = { id: 'r1', reviewed_by: 'dir', discord_channel_id: 'c', discord_message_id: 'm', activision_id: 'Smurf#1234567', discord_username: null }
  const valid = outcomeMessage({ ...base, status: 'valid' }, SITE)
  assertEquals(valid.content, '')
  assert(valid.embeds![0]!.title!.startsWith('Player is valid'))
  const restricted = outcomeMessage({ ...base, status: 'restricted' }, SITE)
  assert(restricted.embeds![0]!.title!.startsWith('Restricted from the season'))
})

Deno.test('the channel is private to the role, HSL Admin and the bot', () => {
  const o = integrityChannelOverwrites({ guildId: 'g', integrityRoleId: 'i', adminRoleId: 'a', botUserId: 'b' })
  assertEquals(o.map((x) => x.id), ['g', 'i', 'a', 'b'])
  assert(o[0]!.deny)
  assertEquals(o[3]!.type, 1)
})

Deno.test('rankText names Crimson tiers and Top 250', () => {
  assertEquals(rankText('crimson_2'), 'Crimson 2')
  assertEquals(rankText('crimson'), 'Crimson')
  assertEquals(rankText('top250'), 'Top 250')
  assertEquals(rankText(null), 'not set')
})

const change: RankChange = {
  id: 'c1',
  direction: 'drop',
  steps: -2,
  from_rank: 'crimson_3',
  to_rank: 'crimson_1',
  changed_at: '2026-12-16T12:00:00Z',
  other_changes: 1,
  team_then: null,
  player: flag.player,
}

Deno.test('rank drop pings the role and shows the change', () => {
  const m = rankChangeMessage(change, SITE, 'role1')
  assertEquals(m.content, '<@&role1> Rank drop to check')
  assertEquals(m.allowed_mentions, { parse: [], roles: ['role1'] })
  const e = m.embeds![0]!
  assert(e.title!.startsWith('Rank drop: Smurf#1234567'))
  assertEquals(e.url, `${SITE}/admin/integrity#rank-changes`)
  assertEquals(e.fields!.find((f) => f.name === 'Rank')!.value, 'Crimson 3 → Crimson 1 (down 2 steps)')
  assert(e.fields!.some((f) => f.name === 'Earlier rank changes'))
})

Deno.test('big rank jump is posted without a ping', () => {
  const m = rankChangeMessage({ ...change, direction: 'jump', steps: 3, from_rank: 'diamond', to_rank: 'crimson_3', other_changes: 0 }, SITE, 'role1')
  assertEquals(m.content, undefined)
  assertEquals(m.allowed_mentions, { parse: [] })
  assert(m.embeds![0]!.title!.startsWith('Big rank jump'))
  assertEquals(rankChangeLine({ from_rank: 'gold', to_rank: 'diamond', steps: 2 }), 'Gold → Diamond (up 2 steps)')
})

Deno.test('rank outcome edits', () => {
  const base = { id: 'c1', from_rank: 'crimson_3', to_rank: 'crimson_1', reviewed_by: 'dir', discord_channel_id: 'c', discord_message_id: 'm', activision_id: 'Smurf#1234567', discord_username: null }
  const ok = rankOutcomeMessage({ ...base, status: 'ok' }, SITE)
  assertEquals(ok.content, '')
  assert(ok.embeds![0]!.title!.startsWith('Rank checks out'))
  const back = rankOutcomeMessage({ ...base, status: 'reverted' }, SITE)
  assert(back.embeds![0]!.description!.includes('put Crimson 3 back'))
})
