import { assertEquals, assertRejects } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { missingEightsRole, runEightsRole } from './eights_role.ts'

const member = (id: string, ...roles: string[]) => ({ user: { id }, roles })

Deno.test('only server members who played and lack the role get it', () => {
  const members = [member('1'), member('2', 'r8'), member('3', 'other'), member('4')]
  assertEquals(missingEightsRole(members, new Set(['1', '2', '3', '99']), 'r8'), ['1', '3'])
})

/** A stub database: `recent` and `all` are the Discord ids of players in the last hour and ever. */
function fakeDb(saved: string | null, recent: string[], all: string[]) {
  const saves: unknown[] = []
  const db = {
    from(table: string) {
      if (table === 'app_settings') {
        return {
          select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: saved ? { value: { role_id: saved } } : null, error: null }) }) }),
          upsert: (row: unknown) => (saves.push(row), Promise.resolve({ error: null })),
        }
      }
      let ids = all
      const query = {
        select: () => query,
        eq: () => query,
        order: () => query,
        gte: () => ((ids = recent), query),
        range: () => Promise.resolve({ data: ids.map((id) => ({ profile: { discord_id: id } })), error: null }),
      }
      return query
    },
  }
  return { db: db as unknown as SupabaseClient, saves }
}

/** Runs `work` against a stub Discord and returns every call as "METHOD path". */
async function withDiscord(roles: { id: string; name: string }[], members: unknown[], work: () => Promise<void>, failAdd = false) {
  const calls: string[] = []
  const real = globalThis.fetch
  Deno.env.set('DISCORD_BOT_TOKEN', 'test')
  globalThis.fetch = ((url: string, init: RequestInit) => {
    const path = String(url).replace(/^.*\/guilds\/g/, '')
    calls.push(`${init.method} ${path}`)
    const reply = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }))
    if (init.method === 'PUT') return failAdd ? reply({ code: 50013, message: 'Missing Permissions' }, 403) : Promise.resolve(new Response(null, { status: 204 }))
    if (init.method === 'POST') {
      const role = { id: '800', name: JSON.parse(String(init.body)).name }
      roles.push(role)
      return reply(role)
    }
    return reply(path === '/roles' ? roles : members)
  }) as typeof fetch
  try {
    await work()
  } finally {
    globalThis.fetch = real
  }
  return calls
}
const adds = (calls: string[]) => calls.filter((c) => c.startsWith('PUT'))

Deno.test('first run makes the role, gives it to everyone who ever played, then saves it', async () => {
  const { db, saves } = fakeDb(null, [], ['1', '2'])
  const calls = await withDiscord([], [member('1'), member('2'), member('3')], async () => assertEquals(await runEightsRole(db, 'g'), 2))
  assertEquals(adds(calls), ['PUT /members/1/roles/800', 'PUT /members/2/roles/800'])
  assertEquals(saves, [{ key: 'discord_eights_role', value: { role_id: '800' } }])
})

Deno.test('a role already named HSL 8s is used instead of making another', async () => {
  const { db, saves } = fakeDb(null, [], ['1'])
  const calls = await withDiscord([{ id: '700', name: 'hsl 8s' }], [member('1')], async () => void (await runEightsRole(db, 'g')))
  assertEquals(calls.filter((c) => c.startsWith('POST')), [])
  assertEquals(saves, [{ key: 'discord_eights_role', value: { role_id: '700' } }])
})

Deno.test('a normal pass only covers recent players and never removes the role', async () => {
  const { db, saves } = fakeDb('800', ['1'], ['1', '2'])
  // 2 played before and had the role taken off; 3 never played and was given it by hand.
  const members = [member('1'), member('2'), member('3', '800')]
  const calls = await withDiscord([{ id: '800', name: 'HSL 8s' }], members, async () => void (await runEightsRole(db, 'g')))
  assertEquals(adds(calls), ['PUT /members/1/roles/800'])
  assertEquals(calls.filter((c) => c.startsWith('DELETE')), [])
  assertEquals(saves, [])
})

Deno.test('a full resync covers everyone; a quiet pass never calls Discord', async () => {
  const { db } = fakeDb('800', [], ['1', '2'])
  const roles = [{ id: '800', name: 'HSL 8s' }]
  assertEquals(await withDiscord(roles, [member('1')], async () => void (await runEightsRole(db, 'g'))), [])
  const calls = await withDiscord(roles, [member('1'), member('2', '800')], async () => void (await runEightsRole(db, 'g', { everyone: true })))
  assertEquals(adds(calls), ['PUT /members/1/roles/800'])
})

Deno.test('a first run that fails part way is not saved, so the next pass carries on', async () => {
  const { db, saves } = fakeDb(null, [], ['1'])
  await withDiscord([], [member('1')], async () => void (await assertRejects(() => runEightsRole(db, 'g'))), true)
  assertEquals(saves, [])
})
