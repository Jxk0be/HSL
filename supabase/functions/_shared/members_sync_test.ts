import { assertEquals } from 'jsr:@std/assert@1'
import { memberRows, membersSyncDue } from './members_sync.ts'

Deno.test('member rows skip bots and prefer the server nickname', () => {
  const rows = memberRows([
    { user: { id: '111111', username: 'jake', global_name: 'Jake' }, nick: 'Jake | HSL' },
    { user: { id: '222222', username: 'sam', global_name: null } },
    { user: { id: '333333', username: 'hslbot', bot: true } },
  ])
  assertEquals(rows.map((r) => [r.id, r.display_name]), [
    ['111111', 'Jake | HSL'],
    ['222222', 'sam'],
  ])
})

Deno.test('the member sync runs at most once an hour', () => {
  const now = Date.parse('2026-12-04T12:00:00Z')
  assertEquals(membersSyncDue(null, now), true)
  assertEquals(membersSyncDue('2026-12-04T11:30:00Z', now), false)
  assertEquals(membersSyncDue('2026-12-04T10:59:00Z', now), true)
})
