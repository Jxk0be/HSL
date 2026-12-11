import { assert, assertEquals } from 'jsr:@std/assert@1'
import { disputeAlert, formatWinner, leaderboardEmbed, matchPost, methodWinner, settingText, pickTeam, planQueueBump, queueBoard, resolvedAlert, teamRating, type EightsMatch } from './eights.ts'
import { parseCustomId } from './interactions.ts'

const player = (n: number) => ({ userId: `u${n}`, name: `Player${n}`, discordId: `${1000 + n}` })
const match = (over: Partial<EightsMatch> = {}): EightsMatch => ({
  id: 'm1',
  number: 7,
  status: 'live',
  winner: null,
  mapName: 'Rooftops',
  modeName: 'Hardpoint',
  teamA: [1, 2, 3, 4].map(player),
  teamB: [5, 6, 7, 8].map(player),
  reports: [],
  ...over,
})
// deno-lint-ignore no-explicit-any
const buttons = (p: { components?: unknown[] }) => (p.components ?? []).flatMap((r: any) => r.components.map((b: any) => b.custom_id as string))

Deno.test('queue board lists players, shows the count and has join / leave / leaderboard', () => {
  const p = queueBoard([player(1), player(2)])
  assertEquals(p.embeds![0]!.title, '8s queue · 2/8')
  assert(p.embeds![0]!.fields![0]!.value.includes('<@1001>'))
  assertEquals(buttons(p), ['eights:join', 'eights:leave', 'eights:board'])
  assertEquals(p.allowed_mentions, { parse: [] })
  assertEquals(queueBoard([]).embeds![0]!.fields![0]!.value, 'Nobody yet. Be the first.')
})

Deno.test("queue board links the site's 8s page: a button, or a text link when buttons are refused", () => {
  // deno-lint-ignore no-explicit-any
  const link = (p: ReturnType<typeof queueBoard>) => (p.components as any[])[0].components.find((b: any) => b.style === 5)
  assertEquals(link(queueBoard([], 'https://hsl.gg/'))?.url, 'https://hsl.gg/8s')
  assertEquals(link(queueBoard([], 'http://localhost:5174'))?.url, 'http://localhost:5174/8s')
  assertEquals(link(queueBoard([], '')), undefined)
  const text = queueBoard([], 'http://localhost:5174', { linkButton: false })
  assertEquals(link(text), undefined)
  assert(text.embeds![0]!.description!.includes('[See 8s on the site](http://localhost:5174/8s)'))
  assert(!queueBoard([], 'https://hsl.gg').embeds![0]!.description!.includes('See 8s on the site'))
})

Deno.test('the queue post stays the newest message: keep it if it is, else repost and clear old copies', () => {
  const bot = 'bot'
  const board = (id: string) => ({ id, author: { id: bot }, embeds: [{ title: '8s queue · 3/8' }] })
  const chat = (id: string) => ({ id, author: { id: 'someone' }, embeds: [] })
  const matchMsg = (id: string) => ({ id, author: { id: bot }, embeds: [{ title: '8s match #4' }] })
  // Already at the bottom: keep it, nothing to delete.
  assertEquals(planQueueBump([board('9'), chat('8')], bot, '9'), { keepId: '9', deleteIds: [] })
  // Someone chatted: repost, delete the old one.
  assertEquals(planQueueBump([chat('10'), board('9')], bot, '9'), { keepId: null, deleteIds: ['9'] })
  // A match post went up: repost under it; the match post itself is never touched.
  assertEquals(planQueueBump([matchMsg('11'), board('9')], bot, '9'), { keepId: null, deleteIds: ['9'] })
  // Two updates at once left a stray copy: keep the newest, delete the other.
  assertEquals(planQueueBump([board('12'), chat('11'), board('10')], bot, '10'), { keepId: '12', deleteIds: ['10'] })
  // The stored post scrolled out of the last 10 messages: still deleted by id.
  assertEquals(planQueueBump([chat('20')], bot, '5'), { keepId: null, deleteIds: ['5'] })
  // Someone else's look-alike is never touched; an empty channel just gets a post.
  assertEquals(planQueueBump([{ id: '3', author: { id: 'x' }, embeds: [{ title: '8s queue' }] }], bot, null), { keepId: null, deleteIds: [] })
  assertEquals(planQueueBump([], bot, null), { keepId: null, deleteIds: [] })
})

Deno.test('a live match pings exactly its 8 players and offers both report buttons', () => {
  const p = matchPost(match({ reports: [{ userId: 'u1', team: 'a', winner: 'a' }] }))
  assertEquals(p.allowed_mentions!.users!.length, 8)
  assert(p.content!.includes('<@1001>') && p.content!.includes('<@1008>'))
  assert(p.embeds![0]!.description!.includes('Hardpoint** on **Rooftops'))
  assert(p.embeds![0]!.description!.includes('Team A 1/2 · Team B 0/2'))
  assertEquals(buttons(p), ['eights:won:m1:a', 'eights:won:m1:b', 'eights:cancel:m1'])
  // custom_id round-trips through the router's parser
  assertEquals(parseCustomId('eights:won:m1:a'), { feature: 'eights', action: 'won', id: 'm1:a' })
})

Deno.test('a settled match offers Queue again and shows the winner', () => {
  const p = matchPost(match({ status: 'confirmed', winner: 'b' }))
  assertEquals(buttons(p), ['eights:join'])
  assert(p.embeds![0]!.description!.includes('Team B won'))
  assert(p.embeds![0]!.fields![1]!.name.startsWith('🏆'))
  assertEquals(buttons(matchPost(match({ status: 'disputed' }))), ['eights:join'])
})

Deno.test('while voting the post has one button per mode, the tally and the closing time; no report buttons', () => {
  const p = matchPost(
    match({
      status: 'voting',
      mapName: null,
      modeName: null,
      vote: {
        endsAt: '2026-11-25T20:02:00Z',
        options: [
          { modeId: 'hp', name: 'Hardpoint', votes: 3 },
          { modeId: 'snd', name: 'Search & Destroy', votes: 1 },
          { modeId: 'hj', name: 'Hijack', votes: 0 },
        ],
      },
    }),
  )
  assertEquals(buttons(p), [
    'eights:team:m1:balanced',
    'eights:team:m1:random',
    'eights:team:m1:captains',
    'eights:vote:m1:hp',
    'eights:vote:m1:snd',
    'eights:vote:m1:hj',
    'eights:cancel:m1',
  ])
  const d = p.embeds![0]!.description!
  assert(d.includes('Teams and mode: voting now'))
  assert(d.includes('<t:1795636920:R>'))
  assert(d.includes('Mode (4/8): Hardpoint **3** · Search & Destroy **1** · Hijack **0**'))
  assert(d.includes('Teams (0/8): Balanced **0** · Random **0** · Captains **0**'))
})

Deno.test('dispute alert shows who said what and has settle buttons; resolved alert drops them', () => {
  const m = match({
    status: 'disputed',
    reports: [
      { userId: 'u1', team: 'a', winner: 'a' },
      { userId: 'u5', team: 'b', winner: 'b' },
    ],
  })
  const a = disputeAlert(m)
  assert(a.embeds![0]!.description!.includes('**Player1** <@1001> (Team A) says **Team A won**'))
  assertEquals(buttons(a), ['eights:fix:m1:a', 'eights:fix:m1:b', 'eights:fix:m1:cancel'])
  const r = resolvedAlert({ ...m, status: 'cancelled' }, 'jake')
  assertEquals(buttons(r), [])
  assert(r.embeds![0]!.description!.includes('canceled the match'))
})

Deno.test('leaderboard ranks by Elo with win % and W–L, and lists who is not ranked yet', () => {
  const p = leaderboardEmbed([
    { name: 'A', discordId: null, wins: 5, losses: 1, played: 6, winPct: 83.3, rating: 1064, ranked: true },
    { name: 'B', discordId: null, wins: 3, losses: 2, played: 5, winPct: 60, rating: 1012, ranked: true },
    { name: 'C', discordId: null, wins: 2, losses: 0, played: 2, winPct: 100, rating: 1040, ranked: false },
  ])
  const d = p.embeds![0]!.description!
  assert(d.includes('🥇 A · **1064 Elo** · 83.3% · 5W 1L'))
  assert(d.includes('🥈 B · **1012 Elo** · 60%'))
  assert(d.includes('**Not ranked yet** (games played): C (2)'))
  assert(!d.includes('🥉'))
  assertEquals(leaderboardEmbed([]).embeds![0]!.description, 'No confirmed 8s matches yet.')
  const none = leaderboardEmbed([{ name: 'C', discordId: null, wins: 1, losses: 0, played: 1, winPct: 100, rating: 1024, ranked: false }])
  assert(none.embeds![0]!.description!.includes('Nobody has played enough games yet.'))
})

Deno.test('team method vote: a single top method wins, ties and no votes are Balanced', () => {
  assertEquals(methodWinner([{ method: 'balanced', votes: 0 }, { method: 'random', votes: 0 }, { method: 'captains', votes: 0 }]), 'balanced')
  assertEquals(methodWinner([{ method: 'balanced', votes: 2 }, { method: 'random', votes: 3 }, { method: 'captains', votes: 3 }]), 'balanced')
  assertEquals(methodWinner([{ method: 'balanced', votes: 1 }, { method: 'random', votes: 3 }, { method: 'captains', votes: 4 }]), 'captains')
  assertEquals([0, 1, 2, 3, 4, 5].map(pickTeam).join(''), 'abbaab')
})

Deno.test('the draft shows whose pick it is, one button per player left and the team Elo', () => {
  const pool = [5, 6, 7, 8, 9, 10].map((n) => ({ ...player(n), rating: 1100 - n * 10 }))
  const p = matchPost(
    match({
      status: 'drafting',
      teamMethod: 'captains',
      teamA: [{ ...player(2), rating: 1050 }],
      teamB: [{ ...player(1), rating: 1080 }],
      pool,
      draft: { picking: 'a', captainA: 'u2', captainB: 'u1', endsAt: '2026-11-25T20:02:30Z' },
    }),
  )
  const d = p.embeds![0]!.description!
  assert(d.includes('Teams: Captains'))
  assert(d.includes('**Now picking: Team A** · **Player2** <@1002>, closes <t:1795636950:R>'))
  assertEquals(buttons(p), [...pool.map((x) => `eights:pick:m1:${x.userId}`), 'eights:cancel:m1'])
  // 6 players: a row of 5, a row of 1, then the cancel row.
  // deno-lint-ignore no-explicit-any
  assertEquals((p.components as any[]).map((r) => r.components.length), [5, 1, 1])
  assert(p.embeds![0]!.fields![0]!.name.endsWith('Elo 1050'))
  assert(p.embeds![0]!.fields![0]!.value.startsWith('🧢 '))
  assertEquals(p.embeds![0]!.fields![2]!.name, 'Still to pick · Elo')
  // Pings everyone, pool included.
  assertEquals(p.allowed_mentions!.users!.length, 8)
})

Deno.test("a confirmed match shows each player's Elo change and the team averages", () => {
  const p = matchPost(
    match({
      status: 'confirmed',
      winner: 'a',
      teamMethod: 'balanced',
      teamA: [1, 2, 3, 4].map((n) => ({ ...player(n), rating: 1000, ratingChange: 24 })),
      teamB: [5, 6, 7, 8].map((n) => ({ ...player(n), rating: 1000, ratingChange: -24 })),
    }),
  )
  const d = p.embeds![0]!.description!
  assert(d.includes('Elo: Team A +24 · Team B −24'))
  assert(p.embeds![0]!.fields![1]!.value.includes('**Player5** <@1005> · 1000 (−24)'))
  assertEquals(teamRating([{ ...player(1), rating: 1000 }, { ...player(2), rating: 1011 }]), 1006)
})

Deno.test('cancel requests show on the post and the button; a vote cancel says so and offers Queue again', () => {
  const live = matchPost(match({ cancelRequests: 3 }))
  assert(live.embeds![0]!.description!.includes('Cancel requests: **3/5**'))
  // deno-lint-ignore no-explicit-any
  const cancel = (live.components as any[])[0].components[2]
  assertEquals(cancel.label, 'Request cancel (3/5)')
  assertEquals(cancel.style, 4)
  assert(!matchPost(match()).embeds![0]!.description!.includes('Cancel requests'))

  const byVote = matchPost(match({ status: 'cancelled', cancelledByVote: true, cancelRequests: 5 }))
  assert(byVote.embeds![0]!.description!.includes('5 players asked to cancel'))
  assertEquals(buttons(byVote), ['eights:join'])
  assert(matchPost(match({ status: 'cancelled' })).embeds![0]!.description!.includes('Canceled by an admin'))
})

Deno.test('format stage: Best of 1 / 3 and team buttons, the tally and the Bo3 order; no mode buttons', () => {
  const p = matchPost(
    match({
      status: 'voting',
      mapName: null,
      modeName: null,
      vote: {
        endsAt: '2026-11-25T20:02:00Z',
        stage: 'format',
        options: [],
        formats: [
          { bestOf: 1, votes: 2 },
          { bestOf: 3, votes: 5 },
        ],
        bo3Modes: ['Hardpoint', 'Search & Destroy', 'Hijack'],
      },
    }),
  )
  assertEquals(buttons(p), [
    'eights:team:m1:balanced',
    'eights:team:m1:random',
    'eights:team:m1:captains',
    'eights:format:m1:1',
    'eights:format:m1:3',
    'eights:cancel:m1',
  ])
  const d = p.embeds![0]!.description!
  assert(d.includes('Best of 1 or 3 and teams: voting now'))
  assert(d.includes('Best of 3: Hardpoint → Search & Destroy → Hijack, first to 2 maps'))
  assert(d.includes('Format (7/8): Bo1 **2** · Bo3 **5**'))
  assert(d.includes('Teams (0/8)'))
  for (const id of buttons(p)) assert(parseCustomId(id).feature === 'eights')
})

Deno.test('Best of 1 won: the mode stage shows mode buttons and says so', () => {
  const p = matchPost(
    match({
      status: 'voting',
      bestOf: 1,
      mapName: null,
      modeName: null,
      vote: { endsAt: '2026-11-25T20:02:00Z', stage: 'mode', options: [{ modeId: 'hp', name: 'Hardpoint', votes: 1 }] },
    }),
  )
  assertEquals(buttons(p).filter((b) => b.startsWith('eights:vote:')), ['eights:vote:m1:hp'])
  const d = p.embeds![0]!.description!
  assert(d.includes('Best of 1 · Mode and teams: voting now'))
  assert(d.includes('Best of 1 it is: vote on the mode'))
  assert(d.includes('Mode (1/8): Hardpoint **1**'))
})

Deno.test('a Best of 3 match lists its 3 maps in order and asks who won the series', () => {
  const maps = [
    { number: 1, mode: 'Hardpoint', map: 'Sentry' },
    { number: 2, mode: 'Search & Destroy', map: 'Coal' },
    { number: 3, mode: 'Hijack', map: 'Lotus' },
  ]
  const m = match({ bestOf: 3, maps, mapName: null, modeName: null, teamMethod: 'random' })
  const d = matchPost(m).embeds![0]!.description!
  assert(d.includes('**Best of 3** (first to 2): 1. Hardpoint on **Sentry** · 2. Search & Destroy on **Coal** · 3. Hijack on **Lotus** · Teams: Random'))
  assert(d.includes('press who won the series'))
  assertEquals(settingText(match()), '**Hardpoint** on **Rooftops**')
  assertEquals(settingText(match({ mapName: null, modeName: null })), 'Map and mode: your call')
})

Deno.test('format vote: a single top choice wins, ties and no votes are Best of 1', () => {
  assertEquals(formatWinner([{ bestOf: 1, votes: 0 }, { bestOf: 3, votes: 0 }]), 1)
  assertEquals(formatWinner([{ bestOf: 1, votes: 4 }, { bestOf: 3, votes: 4 }]), 1)
  assertEquals(formatWinner([{ bestOf: 1, votes: 3 }, { bestOf: 3, votes: 5 }]), 3)
  assertEquals(formatWinner([{ bestOf: 1, votes: 5 }, { bestOf: 3, votes: 3 }]), 1)
})
