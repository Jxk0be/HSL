import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1'
import { dayMessage, pollMessage, type PollState } from './availability_messages.ts'

const ID = '11111111-1111-1111-1111-111111111111'
const m = { id: ID, home: { tag: 'ALP' }, away: { tag: 'BRV' } }
// Mon Jan 11 to Sun Jan 17, 2027, noon to 11 PM Eastern (UTC-5)
const slots = Array.from({ length: 7 }, (_, d) =>
  Array.from({ length: 12 }, (_, h) => ({ day: `2027-01-${11 + d}`, at: new Date(Date.UTC(2027, 0, 11 + d, 17 + h)).toISOString().replace('.000Z', '+00:00'), home: 0, away: 0 }))).flat()
const state = (over: Partial<PollState> = {}): PollState => ({ open: true, slots, best: [], players: { home: 7, away: 6 }, answered: { home: 0, away: 0 }, people: [], ...over })
// deno-lint-ignore no-explicit-any
const parts = (p: any) => (p.components as any[]).flatMap((r) => r.components)

Deno.test('a new poll: a button per day, no best times yet, no pings', () => {
  const p = pollMessage(m, state(), 's')
  assertEquals(parts(p).length, 7)
  assertEquals(parts(p)[0].custom_id, `avail:day:${ID}:2027-01-11`)
  assertEquals(p.embeds![0]!.fields, [])
  assertEquals(p.allowed_mentions, { parse: [] })
})

Deno.test('no overlap says so; best times can be proposed', () => {
  assertStringIncludes(pollMessage(m, state({ answered: { home: 1, away: 0 } }), 's').embeds![0]!.fields![0]!.value, 'No time works for 4 on each team yet')
  const full = slots.map((s) => ({ ...s, home: 7, away: 6 }))
  const p = pollMessage(m, state({ slots: full, answered: { home: 7, away: 6 }, best: [slots[8]!.at, slots[9]!.at, slots[10]!.at] }), 'https://thehellsentleague.netlify.app')
  const b = parts(p).filter((c) => c.custom_id.startsWith('avail:propose'))
  assertEquals(b[0].label, 'Propose Mon, Jan 11, 8:00 PM ET')
  assertEquals(b[0].custom_id, `avail:propose:${ID}:${Date.UTC(2027, 0, 12, 1) / 1000}`)
  // The fullest poll possible still fits Discord's limits.
  const e = p.embeds![0]!
  assertEquals(e.fields!.every((f) => f.value.length <= 1024), true)
  assertEquals(JSON.stringify(e).length < 6000, true)
  assertEquals(p.components!.length <= 5 && parts(p).every((c) => c.label.length <= 80 && c.custom_id.length <= 100), true)
})

Deno.test('a day: earlier answers are ticked, and clearing it is allowed', () => {
  const s = state({ people: [{ id: 'u', slots: [slots[7]!.at.replace('+00:00', 'Z')] }] })
  const [select, ...dayButtons] = parts(dayMessage(ID, s, 'u', '2027-01-11'))
  assertEquals([select.options.length, select.min_values, select.max_values], [12, 0, 12])
  // deno-lint-ignore no-explicit-any
  assertEquals(select.options.filter((o: any) => o.default).map((o: any) => o.label), ['7:00 PM ET'])
  assertEquals(dayButtons[0].custom_id, `avail:go:${ID}:2027-01-11`)
  assertStringIncludes(dayMessage(ID, s, 'u', '2027-01-11', true).embeds![0]!.description!, 'Saved **Mon, Jan 11**: 7 PM.')
})
