import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { runRulesSummary, summaryMessage } from './rules_summary.ts'

const SITE = 'https://hsl.example'

Deno.test('rule numbers in parentheses are links, settings are not, nobody is pinged', () => {
  const m = summaryMessage({ title: 'T', body: 'See {site}/maps (6.1–6.3). Respawn Delay 2.5 sec (8.10)' }, SITE)
  assertEquals(m.allowed_mentions, { parse: [] })
  const d = m.embeds![0]!.description!
  assertEquals(d, `See ${SITE}/maps ([6.1](${SITE}/rules#6.1)–[6.3](${SITE}/rules#6.3)). Respawn Delay 2.5 sec ([8.10](${SITE}/rules#8.10))`)
})

Deno.test('links are left out when they would not fit', () => {
  const body = '• a rule (6.1)\n'.repeat(120)
  assertEquals(summaryMessage({ title: 'T', body }, SITE).embeds![0]!.description, body)
})

/** One pass against a fake site, discord_boards and Discord. */
async function pass(rows: Record<string, unknown>[], summary: unknown, channel: string | null = 'rules-ch') {
  const calls: string[] = []
  const real = globalThis.fetch
  Deno.env.set('DISCORD_BOT_TOKEN', 'test')
  globalThis.fetch = ((input: string | URL | Request, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input)
    if (url.startsWith(SITE)) return Promise.resolve(Response.json({ hash: 'h', changes: [], summary }))
    calls.push(`${init?.method} ${url.split('/channels/')[1]}`)
    return Promise.resolve(init?.method === 'DELETE' ? new Response(null, { status: 204 }) : Response.json({ id: `m${calls.length}` }))
  }) as typeof fetch
  const db = {
    from: () => ({
      select: () => ({ like: () => Promise.resolve({ data: rows }) }),
      upsert: (r: Record<string, unknown>) => {
        const i = rows.findIndex((x) => x.key === r.key)
        if (i >= 0) rows[i] = r
        else rows.push(r)
        return Promise.resolve({ error: null })
      },
      delete: () => ({ eq: (_: string, key: string) => (rows.splice(rows.findIndex((x) => x.key === key), 1), Promise.resolve({ error: null })) }),
    }),
  } as unknown as SupabaseClient
  try {
    await runRulesSummary(db, channel, SITE)
    return calls
  } finally {
    globalThis.fetch = real
  }
}

Deno.test('posts in order, edits only what changed, and never takes the rules down', async () => {
  const rows: Record<string, unknown>[] = []
  const one = { title: 'One', body: 'a' }
  assertEquals(await pass(rows, [one, { title: 'Two', body: 'b' }], null), [])
  assertEquals((await pass(rows, [one, { title: 'Two', body: 'b' }])).length, 2)
  assertEquals(rows.map((r) => r.key), ['rules:1', 'rules:2'])
  assertEquals(await pass(rows, [one, { title: 'Two', body: 'b' }]), [])
  const edit = await pass(rows, [one, { title: 'Two', body: 'changed' }])
  assertEquals(edit.length, 1)
  assertStringIncludes(edit[0]!, 'PATCH rules-ch/messages/m2')
  assertEquals(await pass(rows, undefined), [])
  assertEquals(await pass(rows, []), [])
  assert((await pass(rows, [one]))[0]!.startsWith('DELETE'))
})
