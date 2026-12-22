import { assertEquals, assertRejects } from 'jsr:@std/assert@1'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { handleInviteEvent } from './invite_flow.ts'

/** Just enough of the client: one pending invite, and bot_events with its unique kind. */
function fakeDb() {
  const events: Record<string, unknown>[] = []
  let nextId = 1
  const invite = {
    id: 'i1', role: null, status: 'pending', expires_at: '2026-12-29T00:00:00Z',
    team: { id: 't1', name: 'Evap', tag: 'EVAP', discord_channel_id: null },
    player: { discord_id: 'd1', activision_id: 'P#1234567' }, captain: { activision_id: 'C#1234567' },
  }
  const db = {
    from: (table: string) => table === 'team_invites'
      ? { select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: invite, error: null }) }) }) }
      : {
        insert: (row: { kind: string }) => ({
          select: () => ({
            single: () => {
              if (events.some((e) => e.kind === row.kind)) return Promise.resolve({ data: null, error: { code: '23505', message: 'duplicate' } })
              events.push({ id: nextId, ...row })
              return Promise.resolve({ data: { id: nextId++ }, error: null })
            },
          }),
        }),
        update: (patch: object) => ({
          eq: (_: string, id: number) => Promise.resolve(Object.assign(events.find((e) => e.id === id)!, patch)),
        }),
        delete: () => ({
          eq: (_: string, id: number) => Promise.resolve(events.splice(events.findIndex((e) => e.id === id), 1)),
        }),
      },
  }
  return { db: db as unknown as SupabaseClient, events }
}

async function withDiscord(status: number, body: unknown, run: (sent: () => number) => Promise<void>) {
  const real = globalThis.fetch
  let sent = 0
  Deno.env.set('DISCORD_BOT_TOKEN', 'test')
  globalThis.fetch = ((url: string) => {
    if (!String(url).endsWith('/messages')) return Promise.resolve(Response.json({ id: 'dm1' }))
    sent++
    return Promise.resolve(Response.json(body, { status }))
  }) as typeof fetch
  try {
    await run(() => sent)
  } finally {
    globalThis.fetch = real
  }
}

const send = (db: SupabaseClient) => handleInviteEvent(db, 'team_invite_sent', 'i1', 'https://site.test')

Deno.test('an invite DM goes out once when discord-sync and the scheduler overlap', async () => {
  await withDiscord(200, { id: 'm1' }, async (sent) => {
    const { db, events } = fakeDb()
    await Promise.all([send(db), send(db)])
    await send(db)
    assertEquals(sent(), 1)
    assertEquals(events.map((e) => e.discord_message_id), ['m1'])
  })
})

Deno.test('a failed invite DM gives its claim back so the scheduler can retry', async () => {
  await withDiscord(500, { message: 'down' }, async () => {
    const { db, events } = fakeDb()
    await assertRejects(() => send(db))
    assertEquals(events.length, 0)
  })
})

Deno.test('closed DMs are skipped without an error', async () => {
  await withDiscord(403, { code: 50007 }, async () => {
    const { db, events } = fakeDb()
    await send(db)
    assertEquals(events.length, 0)
  })
})
