import { assertEquals } from 'jsr:@std/assert@1'
import { auditFeedMessages, auditLine, escapeMarkdown, type AuditRow } from './audit_feed.ts'

const SITE = 'https://hsl.example'
const row = (id: number, summary: string | null = `Admin jake changed match ${id}`): AuditRow => ({
  id,
  created_at: '2026-12-06T07:00:00Z',
  actor_role: 'owner',
  action: 'update',
  table_name: 'matches',
  summary,
})

Deno.test('a line is a Discord timestamp plus the summary, with markdown and mentions defused', () => {
  assertEquals(auditLine(row(1)), '<t:1796540400:f> Admin jake changed match 1')
  assertEquals(escapeMarkdown('Staff _x_ **y** @everyone'), 'Staff \\_x\\_ \\*\\*y\\*\\* @​everyone')
  assertEquals(auditLine(row(2, null)), '<t:1796540400:f> update on matches')
})

Deno.test('messages are oldest first, never ping, link the audit log and carry the newest id', () => {
  const msgs = auditFeedMessages([row(9), row(7), row(8)], SITE)
  assertEquals(msgs.length, 1)
  assertEquals(msgs[0]!.lastId, 9)
  const p = msgs[0]!.payload
  assertEquals(p.allowed_mentions, { parse: [] })
  assertEquals(p.embeds![0]!.url, `${SITE}/audit-log`)
  assertEquals(p.embeds![0]!.description!.split('\n').map((l) => l.slice(-1)), ['7', '8', '9'])
})

Deno.test('long batches split under the embed limit and nothing is lost', () => {
  const rows = Array.from({ length: 50 }, (_, i) => row(i + 1, 'x'.repeat(500)))
  const msgs = auditFeedMessages(rows, SITE)
  assertEquals(msgs.length > 1, true)
  for (const m of msgs) assertEquals(m.payload.embeds![0]!.description!.length <= 4096, true)
  assertEquals(msgs.at(-1)!.lastId, 50)
  assertEquals(msgs.reduce((n, m) => n + m.payload.embeds![0]!.description!.split('\n').length, 0), 50)
  assertEquals(auditFeedMessages([], SITE), [])
})
