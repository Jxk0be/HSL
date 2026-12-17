import { assertEquals } from 'jsr:@std/assert@1'
import { transactionEmbed, transactionMessages, type TransactionRow } from './transactions_feed.ts'

const SITE = 'https://hsl.example'
const row = (o: Partial<TransactionRow> = {}): TransactionRow => ({
  id: 1,
  kind: 'joined',
  created_at: '2026-12-10T18:00:00Z',
  season_name: 'Season 2',
  team_id: 't1',
  team_name: 'Saints',
  team_tag: 'SNT',
  team_logo_url: 'https://cdn.example/logo.webp',
  user_id: 'u1',
  user_name: 'Ace',
  user_discord_id: '111',
  prev_user_name: null,
  prev_discord_id: null,
  role: 'starter',
  by_staff: false,
  roster: null,
  ...o,
})

Deno.test('each kind reads as a sentence and links the team', () => {
  const e = transactionEmbed(row(), SITE)
  assertEquals(e.title, 'Signing · SNT')
  assertEquals(e.url, `${SITE}/teams/t1`)
  assertEquals(e.description, '**Ace** (<@111>) joined **Saints [SNT]** as a starter.')
  assertEquals(e.thumbnail, { url: 'https://cdn.example/logo.webp' })
  assertEquals(transactionEmbed(row({ kind: 'released' }), SITE).description, '**Saints [SNT]** released **Ace** (<@111>).')
  assertEquals(transactionEmbed(row({ kind: 'released', by_staff: true }), SITE).description, 'League Staff took **Ace** (<@111>) off **Saints [SNT]**.')
  assertEquals(transactionEmbed(row({ kind: 'left', user_discord_id: null }), SITE).description, '**Ace** left **Saints [SNT]**.')
  assertEquals(
    transactionEmbed(row({ kind: 'captain', prev_user_name: 'Old', prev_discord_id: '222' }), SITE).description,
    '**Ace** (<@111>) is the new captain of **Saints [SNT]** (was **Old** (<@222>)).',
  )
})

Deno.test('an approval lists the roster, captain first', () => {
  const e = transactionEmbed(
    row({
      kind: 'approved',
      roster: [
        { name: 'Sub', discord_id: null, role: 'sub', captain: false },
        { name: 'Cap', discord_id: '9', role: 'starter', captain: true },
        { name: 'Mgr', discord_id: null, role: 'manager', captain: false },
      ],
    }),
    SITE,
  )
  assertEquals(e.description, '**Saints [SNT]** is approved for Season 2.')
  assertEquals(e.fields?.[0]?.value, '**Cap** (<@9>) · Captain\n**Sub** · Sub\n**Mgr** · Manager')
})

Deno.test('messages hold 10 embeds, oldest first, and never ping', () => {
  const rows = Array.from({ length: 12 }, (_, i) => row({ id: 12 - i }))
  const msgs = transactionMessages(rows, SITE)
  assertEquals(msgs.map((m) => m.ids.length), [10, 2])
  assertEquals(msgs[0]!.ids[0], 1)
  assertEquals(msgs[0]!.payload.allowed_mentions, { parse: [] })
})

Deno.test('non-https logos are left off', () => {
  assertEquals(transactionEmbed(row({ team_logo_url: 'http://x/logo.png' }), SITE).thumbnail, undefined)
})
