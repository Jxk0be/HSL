import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { casterKind, casterNotice, claimPost, claimsChannelOverwrites, isListed, shouldTellTeams, type CastMatch } from './caster_messages.ts'
import { syncCaster } from './caster_flow.ts'
import { perms, PERMISSIONS } from './discord.ts'

const SITE = 'https://hsl.example'
const NOW = Date.parse('2027-01-20T18:00:00Z')
const at = (min: number) => new Date(NOW + min * 60_000).toISOString()
const jo = { id: 'c1', discordId: '900', name: 'Jo', streamUrl: null }
const match = (o: Partial<CastMatch> = {}): CastMatch => ({
  id: 'm1', week: 2, stage: 'regular', status: 'scheduled', slot: null, round: null, bestOf: 5, scheduledAt: at(600), timeTbd: false, live: false, division: null, caster: null,
  home: { id: 'h', name: 'Alpha', tag: 'ALP' }, away: { id: 'a', name: 'Bravo', tag: 'BRV' }, ...o,
})
const button = (m: CastMatch) => JSON.stringify(claimPost(m, SITE).components)

Deno.test('only unplayed matches with an agreed time are listed', () => {
  assert(isListed(match(), NOW))
  assert(!isListed(match({ timeTbd: true }), NOW))
  assert(!isListed(match({ status: 'confirmed' }), NOW))
  assert(!isListed(match({ scheduledAt: at(15 * 24 * 60) }), NOW))
  assert(isListed(match({ scheduledAt: at(-30) }), NOW))
  assert(!isListed(match({ scheduledAt: at(-61) }), NOW))
})

Deno.test('the teams are told before the start; later playoff rounds start when they are made', () => {
  assert(shouldTellTeams(match(), NOW))
  assert(!shouldTellTeams(match({ scheduledAt: at(-5) }), NOW))
  assert(shouldTellTeams(match({ scheduledAt: at(-5), stage: 'playoff' }), NOW))
  assert(!shouldTellTeams(match({ live: true }), NOW))
})

Deno.test('the post offers a claim, then a drop, and nothing while live', () => {
  assertStringIncludes(button(match()), 'cast:claim:m1')
  assertStringIncludes(button(match({ caster: jo })), 'cast:drop:m1')
  assertEquals(button(match({ caster: jo, live: true })), '[]')
  assertStringIncludes(claimPost(match({ caster: jo }), SITE).embeds![0]!.description!, '<@900>')
  assertStringIncludes(claimPost(match({ stage: 'playoff', slot: 'SF1', division: 'HSL Genesis' }), SITE).embeds![0]!.description!, 'Semifinal 1** · HSL Genesis')
})

Deno.test('the code is due 10 minutes before the start, or right away when that has passed', () => {
  const text = (m: CastMatch) => casterNotice(m, jo, SITE, NOW).embeds![0]!.description!
  assertStringIncludes(text(match()), `<t:${(NOW + 590 * 60_000) / 1000}:t>`)
  assertStringIncludes(text(match({ scheduledAt: at(8) })), 'as soon as the lobby is open')
})

Deno.test('only casters, Staff and the bot see the channel, and only the bot writes', () => {
  const o = claimsChannelOverwrites({ guildId: 'g', roleIds: ['caster', 'staff', null], botUserId: 'bot' })
  assertEquals(o.map((x) => x.id), ['g', 'caster', 'staff', 'bot'])
  assertEquals(o[0]!.deny, perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.SEND_MESSAGES))
  assertEquals(BigInt(o[1]!.allow!) & PERMISSIONS.SEND_MESSAGES, 0n)
})

/** A tiny in-memory stand-in for the tables syncCaster reads and writes, plus Discord. */
async function world() {
  // deno-lint-ignore no-explicit-any
  type Row = Record<string, any>
  let ids = 10
  const tables: Record<string, Row[]> = {
    matches: [{
      id: 'm1', season_id: 's', division_id: null, week: 2, stage: 'regular', status: 'scheduled', bracket_slot: null, playoff_round: null, best_of: 5, scheduled_at: at(600), time_tbd: false,
      broadcast_live: false, caster: null, home: match().home, away: match().away, discord_match_channel_id: 'chan', discord_match_channel_closed_at: null,
    }],
    team_members: [{ team_id: 'h', left_at: null, is_emergency: false, profile: { discord_id: '1' } }, { team_id: 'a', left_at: null, is_emergency: false, profile: { discord_id: '2' } }],
    discord_boards: [{ key: 'claims:m1', channel_id: 'claims', message_id: 'post', content_hash: 'old' }],
    divisions: [], preseason_pairings: [], bot_events: [],
  }
  const from = (name: string) => {
    let rows = tables[name]!
    let patch: Row | null = null
    let del = false
    const finish = () => {
      if (patch) rows.forEach((r) => Object.assign(r, patch))
      if (del) tables[name] = tables[name]!.filter((r) => !rows.includes(r))
      return { data: rows.map((r) => ({ ...r })), error: null }
    }
    // deno-lint-ignore no-explicit-any
    const q: any = {
      select: () => q,
      eq: (k: string, v: unknown) => ((rows = rows.filter((r) => r[k] === v)), q),
      is: (k: string, v: unknown) => ((rows = rows.filter((r) => (r[k] ?? null) === v)), q),
      in: (k: string, v: unknown[]) => ((rows = rows.filter((r) => v.includes(r[k]))), q),
      like: (k: string, v: string) => ((rows = rows.filter((r) => r[k].startsWith(v.replace('%', '')))), q),
      update: (p: Row) => ((patch = p), q),
      delete: () => ((del = true), q),
      insert: (r: Row) => {
        const row = { id: ids++, discord_message_id: null, discord_channel_id: null, ...r }
        tables[name]!.push(row)
        rows = [row]
        return q
      },
      maybeSingle: () => Promise.resolve({ data: finish().data[0] ?? null, error: null }),
      single: () => Promise.resolve({ data: finish().data[0], error: null }),
      then: (ok: (v: unknown) => unknown) => Promise.resolve(finish()).then(ok),
    }
    return q
  }
  const db = { from } as unknown as SupabaseClient
  let calls: string[] = []
  const run = async () => {
    calls = []
    const real = globalThis.fetch
    Deno.env.set('DISCORD_BOT_TOKEN', 'test')
    globalThis.fetch = ((url: string | URL | Request, init?: RequestInit) => {
      const body = init?.body ? JSON.parse(String(init.body)) : null
      calls.push(`${init?.method} ${String(url).split('/channels/')[1]} ${body?.content ?? ''}|${body?.embeds?.[0]?.title ?? ''}`)
      return Promise.resolve(init?.method === 'DELETE' ? new Response(null, { status: 204 }) : Response.json({ id: `msg${ids++}` }))
    }) as typeof fetch
    try {
      await syncCaster(db, 'm1', SITE, NOW)
    } finally {
      globalThis.fetch = real
    }
    return calls
  }
  return { run, m: tables.matches![0]!, events: () => tables.bot_events! }
}
const joRow = { id: 'c1', discord_id: '900', activision_id: 'Jo#1', discord_username: 'jo', stream_url: null }
const alRow = { id: 'c2', discord_id: '901', activision_id: 'Al#1', discord_username: 'al', stream_url: null }

Deno.test('a claim redraws the post and pings both teams and the caster once', async () => {
  const w = await world()
  w.m.caster = joRow
  const c = await w.run()
  assertEquals(c.length, 2)
  assertStringIncludes(c[0]!, 'PATCH claims/messages/post')
  assertStringIncludes(c[1]!, 'POST chan/messages <@1> <@2> <@900>|Your caster is Jo')
  assertEquals(w.events()[0]!.kind, casterKind('c1', at(600)))
  assertEquals(await w.run(), [])
})

Deno.test('a new time edits the post, a new caster replaces it, a drop tells the channel', async () => {
  const w = await world()
  w.m.caster = joRow
  await w.run()
  w.m.scheduled_at = at(700)
  assertStringIncludes((await w.run()).at(-1)!, 'PATCH chan/messages/')
  assertEquals(w.events().map((e) => e.kind), [casterKind('c1', at(700))])
  w.m.caster = alRow
  let c = await w.run()
  assertEquals(c.slice(1).map((x) => x.split(' ')[0]), ['DELETE', 'POST'])
  assertStringIncludes(c.at(-1)!, 'Your caster is Al')
  w.m.caster = null
  c = await w.run()
  assertEquals(c.slice(1).map((x) => x.split(' ')[0]), ['DELETE', 'POST'])
  assertStringIncludes(c.at(-1)!, '|Your caster can\'t make it')
  assertEquals(await w.run(), [])
})

Deno.test('a claim before the match channel opens is told once it does, and again in a new channel', async () => {
  const w = await world()
  w.m.caster = joRow
  w.m.discord_match_channel_id = null
  assertEquals((await w.run()).filter((x) => x.startsWith('POST')), [])
  w.m.discord_match_channel_id = 'chan'
  assertStringIncludes((await w.run()).at(-1)!, 'POST chan/')
  w.m.discord_match_channel_id = 'chan2'
  assertStringIncludes((await w.run()).at(-1)!, 'POST chan2/')
})
