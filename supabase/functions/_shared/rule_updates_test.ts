import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { parseRuleFile, ruleUpdateMessage, runRuleUpdates, unlistedChangeMessage, type RuleChange } from './rule_updates.ts'

const SITE = 'https://hsl.example'
const change = (text: string, id = text): RuleChange => ({ id, date: 'Dec 23, 2026', text })

Deno.test('one post pings @everyone, lists every change and links the rules', () => {
  const m = ruleUpdateMessage([change('Matches are best of 5 (5.3, 8.2).'), change('Check in early (7.2–7.3).')], SITE)
  assertEquals(m.content, '@everyone')
  assertEquals(m.allowed_mentions, { parse: ['everyone'] })
  const e = m.embeds![0]!
  assertEquals(e.url, `${SITE}/rules`)
  for (const n of ['5.3', '8.2', '7.2', '7.3']) assertStringIncludes(e.description!, `[${n}](${SITE}/rules#${n})`)
  assertStringIncludes(e.description!, `[Read the full rulebook](${SITE}/rules)`)
})

Deno.test('a long list stays within the Discord limit', () => {
  const e = ruleUpdateMessage(Array.from({ length: 60 }, (_, i) => change(`${'x'.repeat(200)} ${i}`)), SITE).embeds![0]!
  assert(e.description!.length <= 4096)
  assertStringIncludes(e.description!, 'more on the site')
})

Deno.test('the Staff note never pings everyone', () => {
  assertEquals(unlistedChangeMessage('9', SITE).allowed_mentions, { parse: [], roles: ['9'] })
})

Deno.test('only the expected file shape is read', () => {
  assertEquals(parseRuleFile({ hash: 'h', changes: [change('a')] })?.changes.length, 1)
  assertEquals(parseRuleFile({ hash: 'h' }), null)
  assertEquals(parseRuleFile({ hash: 'h', changes: [{ id: 1 }] }), null)
  assertEquals(parseRuleFile(null), null)
})

/** Runs one pass against a fake site, database and Discord. */
async function pass(o: { claim?: unknown; html?: boolean; discordFails?: boolean; channel?: string | null; updates?: string }) {
  const sent: { url: string; body: string }[] = []
  const rpcs: string[] = []
  const real = globalThis.fetch
  Deno.env.set('DISCORD_BOT_TOKEN', 'test')
  globalThis.fetch = ((input: string | URL | Request, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input)
    if (url.startsWith(SITE)) {
      return Promise.resolve(
        o.html
          ? new Response('<!doctype html>', { headers: { 'content-type': 'text/html' } })
          : Response.json({ hash: 'h', changes: [change('New (5.3).', 'n'), change('Old (1.1).', 'o')] }),
      )
    }
    sent.push({ url, body: String(init?.body) })
    return Promise.resolve(o.discordFails ? Response.json({ message: 'Missing Access', code: 50001 }, { status: 403 }) : Response.json({ id: '1' }))
  }) as typeof fetch
  const db = {
    rpc: (name: string) => {
      rpcs.push(name)
      return Promise.resolve({ data: name === 'rule_updates_claim' ? o.claim : null, error: null })
    },
  } as unknown as SupabaseClient
  try {
    const n = await runRuleUpdates(db, { rule_updates: o.updates ?? null, announcements: o.channel === undefined ? 'news' : o.channel, admin: 'staff' }, '9', SITE)
    return { n, sent, rpcs, failed: false }
  } catch {
    return { n: 0, sent, rpcs, failed: true }
  } finally {
    globalThis.fetch = real
  }
}

Deno.test('posts only the new entries, in #announcements', async () => {
  const r = await pass({ claim: { new: ['n'], text_changed: true } })
  assertEquals([r.n, r.sent.length], [1, 1])
  assertStringIncludes(r.sent[0]!.url, '/channels/news/')
  assertStringIncludes(r.sent[0]!.body, 'New')
  assert(!r.sent[0]!.body.includes('Old'))
})

Deno.test('#rule-updates comes before #announcements when it is set', async () => {
  const r = await pass({ claim: { new: ['n'], text_changed: true }, updates: 'updates' })
  assertEquals(r.sent.length, 1)
  assertStringIncludes(r.sent[0]!.url, '/channels/updates/')
})

Deno.test('nothing new posts nothing; rule text without an entry only tells Staff', async () => {
  assertEquals((await pass({ claim: { new: [], text_changed: false } })).sent, [])
  const r = await pass({ claim: { new: [], text_changed: true } })
  assertEquals(r.sent.length, 1)
  assertStringIncludes(r.sent[0]!.url, '/channels/staff/')
  assert(!r.sent[0]!.body.includes('"everyone"'))
})

Deno.test('a refused post is put back for the next pass', async () => {
  const r = await pass({ claim: { new: ['n'], text_changed: true }, discordFails: true })
  assertEquals([r.failed, r.rpcs], [true, ['rule_updates_claim', 'rule_updates_release']])
})

Deno.test('no channel, or a site build without the file, claims nothing', async () => {
  assertEquals((await pass({ channel: null })).rpcs, [])
  assertEquals((await pass({ html: true })).rpcs, [])
})
