import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { perms, PERMISSIONS } from './discord.ts'
import { syncScrim } from './scrim_flow.ts'
import { dayChoices, parseDayInput, roomCanceled, roomIntro, roomName, scrimList, scrimModal, scrimPlan, scrimPost, scrimsChannelOverwrites, scrimsIntro, type BotScrim } from './scrim_messages.ts'

const SITE = 'https://hsl.example'
const NOW = Date.parse('2026-12-30T23:00:00Z') // Wed 6 PM ET
const at = (min: number) => new Date(NOW + min * 60_000).toISOString()
const alp = { id: 'a', name: 'Alpha', tag: 'ALP', roleId: '1' }
const brv = { id: 'b', name: 'Bra*vo', tag: 'BRV', roleId: '2' }
const scrim = (o: Partial<BotScrim> = {}): BotScrim => ({
  id: 's1', status: 'open', startsAt: at(300), bestOf: 5, note: null, acceptedAt: null, canceledAt: null, canceledTeamId: null, canceledReason: null,
  team: alp, opponent: null, division: null, postChannelId: null, postMessageId: null, postHash: null, roomChannelId: null, roomToldAt: null, remindedAt: null, cancelToldAt: null, ...o,
})
const set = (o: Partial<BotScrim> = {}) => scrim({ status: 'set', opponent: brv, acceptedAt: at(-60), ...o })

Deno.test('an open scrim has a post until it starts, and never a channel', () => {
  const p = scrimPlan(scrim(), NOW)
  assert(p.post && !p.makeRoom && !p.done)
  const over = scrimPlan(scrim({ startsAt: at(-1) }), NOW)
  assert(!over.post && !over.makeRoom)
  assert(scrimPlan(scrim({ startsAt: at(-6 * 60 - 1) }), NOW).done)
})

Deno.test('a set scrim gets a channel, a reminder an hour before, and cleanup 6 hours after the start', () => {
  assert(scrimPlan(set(), NOW).makeRoom)
  assert(!scrimPlan(set({ roomChannelId: '9' }), NOW).makeRoom)
  assert(!scrimPlan(set({ startsAt: at(-61) }), NOW).makeRoom)
  assert(!scrimPlan(set({ roomChannelId: '9' }), NOW).remind)
  assert(scrimPlan(set({ roomChannelId: '9', startsAt: at(59), acceptedAt: at(-60) }), NOW).remind)
  assert(!scrimPlan(set({ roomChannelId: '9', startsAt: at(59), acceptedAt: at(-60), remindedAt: at(-1) }), NOW).remind)
  assert(!scrimPlan(set({ roomChannelId: '9', startsAt: at(40), acceptedAt: at(-2) }), NOW).remind)
  assert(!scrimPlan(set({ roomChannelId: '9', startsAt: at(-359) }), NOW).dropRoom)
  const over = scrimPlan(set({ roomChannelId: '9', startsAt: at(-361) }), NOW)
  assert(over.dropRoom && over.done)
})

Deno.test('a called-off scrim tells its channel once, then the channel goes', () => {
  const off = set({ status: 'canceled', roomChannelId: '9', canceledAt: at(-5) })
  const p = scrimPlan(off, NOW)
  assert(!p.post && p.tellCanceled && !p.dropRoom && !p.done)
  assert(!scrimPlan({ ...off, cancelToldAt: at(-4) }, NOW).tellCanceled)
  assert(scrimPlan({ ...off, canceledAt: at(-61) }, NOW).dropRoom)
  assert(scrimPlan(scrim({ status: 'canceled', canceledAt: at(-1) }), NOW).done)
})

Deno.test('posts: Accept only while open, and names are escaped', () => {
  assertStringIncludes(JSON.stringify(scrimPost(scrim({ note: 'no *snipers*' }), SITE)), 'scrim:accept:s1')
  assertStringIncludes(scrimPost(scrim({ note: 'no *snipers*' }), SITE).embeds![0]!.description!, 'no \\*snipers\\*')
  const taken = scrimPost(set(), SITE)
  assertEquals(taken.components, [])
  assertStringIncludes(taken.embeds![0]!.description!, 'Bra\\*vo')
  assertEquals(scrimPost(scrim({ team: null }), SITE).embeds![0]!.title, 'A team [A team] want a scrim')
})

Deno.test('nothing pings by itself, and the text fits Discord limits', () => {
  const long = { ...alp, name: 'x'.repeat(300) }
  for (const p of [scrimsIntro(SITE), scrimPost(scrim({ team: long }), SITE), roomIntro(set({ note: '@everyone' }), SITE), roomCanceled(set({ canceledTeamId: 'b' }), SITE)]) {
    assertEquals(p.allowed_mentions, { parse: [] })
    assert(p.embeds![0]!.title!.length <= 256)
  }
  assertStringIncludes(roomCanceled(set({ canceledTeamId: 'b' }), SITE).embeds![0]!.description!, 'BRV')
  assertStringIncludes(roomCanceled(set({ canceledReason: 'League Staff: spam' }), SITE).embeds![0]!.description!, 'League Staff: spam')
  assertEquals(scrimModal('2026-12-30').components.length, 4)
  for (const c of scrimModal('2026-12-30').components) assert(c.components[0]!.label.length <= 45 && c.components[0]!.placeholder.length <= 100)
  assertStringIncludes(scrimList(Array.from({ length: 17 }, () => scrim()), SITE).embeds![0]!.description!, 'and 2 more')
})

Deno.test('#scrims is readable by everyone and written only by the bot', () => {
  const [everyone, bot] = scrimsChannelOverwrites({ guildId: 'g', botUserId: 'bot' })
  assertEquals(everyone!.deny, perms(PERMISSIONS.SEND_MESSAGES))
  assert(BigInt(bot!.allow!) & PERMISSIONS.SEND_MESSAGES)
})

Deno.test('days people type', () => {
  const now = new Date(NOW)
  const cases: Record<string, string | null> = {
    today: '2026-12-30', Tonight: '2026-12-30', tmrw: '2026-12-31', wed: '2026-12-30', Friday: '2027-01-01', tues: '2027-01-05',
    '1/2': '2027-01-02', '12/31': '2026-12-31', 'Jan 9th': '2027-01-09', 'January 9': '2027-01-09', '2027-01-03': '2027-01-03',
    '2/30': null, '13/1': null, soon: null, th: null, '': null, 'foo 3': null,
  }
  for (const [typed, date] of Object.entries(cases)) assertEquals(parseDayInput(typed, now), date, typed)
  // 11:30 PM Eastern is already the next day in UTC.
  assertEquals(parseDayInput('today', new Date('2026-12-31T04:30:00Z')), '2026-12-30')
  assertEquals(dayChoices('', now).length, 14)
  assertEquals(dayChoices('tomorrow', now).map((c) => c.value), ['2026-12-31'])
})

// ---- The flow, against a fake database row and fake Discord ------------------------------------
function world(row: Record<string, unknown>) {
  const calls: string[] = []
  const team = (id: string, tag: string, role: string) => ({ id, name: tag, tag, season_id: 'se', division_id: null, discord_role_id: role })
  const r: Record<string, unknown> = {
    id: 's1', status: 'open', starts_at: at(300), best_of: 5, note: null, accepted_at: null, canceled_at: null, canceled_team_id: null, canceled_reason: null,
    post_channel_id: null, post_message_id: null, post_hash: null, post_claimed_at: null, room_channel_id: null, room_claimed_at: null, room_told_at: null,
    reminded_at: null, cancel_told_at: null, discord_done_at: null, team: team('a', 'ALP', '1'), opponent: null, ...row,
  }
  const db = {
    from(table: string) {
      let patch: Record<string, unknown> | null = null
      let hit = true
      // deno-lint-ignore no-explicit-any
      const q: any = new Proxy({}, {
        get(_t, prop: string) {
          if (prop === 'then') {
            return (resolve: (v: unknown) => void) => {
              if (table !== 'scrims') return resolve({ data: table === 'team_members' ? [{ profile: { discord_id: '77' } }] : [], error: null })
              if (patch && hit) Object.assign(r, patch)
              resolve({ data: hit ? [{ ...r }] : [], error: null })
            }
          }
          return (...args: unknown[]) => {
            if (prop === 'update') patch = args[0] as Record<string, unknown>
            if (prop === 'is' && patch && table === 'scrims' && r[args[0] as string] !== args[1]) hit = false
            if (prop === 'or' && r[String(args[0]).split('.')[0]!]) hit = false
            if (prop === 'maybeSingle') return Promise.resolve({ data: null, error: null })
            return q
          }
        },
      })
      return q
    },
  } as unknown as SupabaseClient
  let n = 100
  const realFetch = globalThis.fetch
  globalThis.fetch = ((url: string | URL, init?: RequestInit) => {
    const path = String(url).replace(/.*\/api\/v10/, '')
    calls.push(`${init?.method} ${path}`)
    const body = path.endsWith('/channels') && init?.method === 'GET' ? [] : { id: String(++n) }
    return Promise.resolve(new Response(init?.method === 'DELETE' ? null : JSON.stringify(body), { status: init?.method === 'DELETE' ? 204 : 200, headers: { 'Content-Type': 'application/json' } }))
  }) as typeof fetch
  Deno.env.set('DISCORD_GUILD_ID', 'g')
  Deno.env.set('DISCORD_APP_ID', 'bot')
  Deno.env.set('DISCORD_BOT_TOKEN', 'test')
  const sync = () => syncScrim(db, 's1', { scrims: 'c', recruiting: null, lfg: null }, SITE, NOW)
  return { r, calls, sync, restore: () => (globalThis.fetch = realFetch) }
}

Deno.test('syncScrim: posts once, then makes one channel, then cleans up', async () => {
  const w = world({})
  try {
    await w.sync()
    assertEquals(w.calls, ['POST /channels/c/messages'])
    await w.sync()
    assertEquals(w.calls.length, 1)

    Object.assign(w.r, { status: 'set', accepted_at: at(0), opponent: { id: 'b', name: 'BRV', tag: 'BRV', season_id: 'se', division_id: null, discord_role_id: '2' } })
    w.calls.length = 0
    await w.sync()
    // Post edited; category, channel and its first message made.
    assertEquals(w.calls, ['PATCH /channels/c/messages/101', 'GET /guilds/g/channels', 'POST /guilds/g/channels', 'POST /guilds/g/channels', 'POST /channels/104/messages'])
    w.calls.length = 0
    await w.sync()
    assertEquals(w.calls, [])

    Object.assign(w.r, { status: 'canceled', canceled_at: at(-1), canceled_team_id: 'b' })
    await w.sync()
    assertEquals(w.calls, ['DELETE /channels/c/messages/101', 'POST /channels/104/messages'])
    w.calls.length = 0
    w.r.canceled_at = at(-61)
    await w.sync()
    assertEquals(w.calls, ['DELETE /channels/104'])
    assert(w.r.discord_done_at)
  } finally {
    w.restore()
  }
})

Deno.test('syncScrim: another run that already claimed the post is left to it', async () => {
  const w = world({ post_claimed_at: at(-1) })
  try {
    await w.sync()
    assertEquals(w.calls, [])
  } finally {
    w.restore()
  }
})

Deno.test('room names keep the tags readable', () => {
  assert(roomName(set()).startsWith('scrim-') && roomName(set()).includes('-vs-'))
})
