import { assert, assertEquals } from 'jsr:@std/assert@1'
import { applicationAnswers, applicationNudge, applicationOutcome, applicationOverview, divisionAdvice, QUESTION_TEXT, type ApplicationPost } from './application_messages.ts'

const SITE = 'https://hsl.example'
const player = (name: string, rank: string | null, extra = {}) => ({
  user_id: name,
  name,
  role: 'starter',
  is_captain: false,
  rank,
  needs_proof: false,
  proof: null,
  ...extra,
})
const post: ApplicationPost = {
  team_id: 't1',
  name: 'Night Owls',
  tag: 'OWL',
  team_status: 'pending',
  season: 'Season 2',
  division_asked: 'Genesis',
  divisions: [
    { name: 'Ascension', tier: 1, min_rank: 'crimson_2', max_rank: 'iridescent' },
    { name: 'Genesis', tier: 2, min_rank: 'gold', max_rank: 'crimson_1' },
  ],
  status: 'submitted',
  writer: 'jake',
  writer_role: 'manager',
  answers: Object.fromEntries(QUESTION_TEXT.map(([k]) => [k, 'a'.repeat(800)])),
  signals: { seconds: 1260, pastes: 2, bursts: 1, burst_chars: 300 },
  quiz_score: 2,
  submitted_at: '2027-01-02T00:00:00Z',
  reviewer: null,
  players: [
    player('Ace', 'gold', { is_captain: true }),
    player('Bo', 'diamond', { needs_proof: true, proof: { kind: 'cmg', url: 'https://x.y/z' } }),
    player('Cy', 'gold', { role: 'sub', needs_proof: true }),
  ],
  discord_channel_id: null,
  discord_message_id: null,
  discord_answers_message_id: null,
}
// deno-lint-ignore no-explicit-any
const size = (e: any) =>
  (e.title?.length ?? 0) + (e.description?.length ?? 0) + (e.footer?.text?.length ?? 0) +
  // deno-lint-ignore no-explicit-any
  (e.fields ?? []).reduce((n: number, f: any) => n + f.name.length + f.value.length, 0)

Deno.test('the overview shows who answered, the roster with proof, and the signals', () => {
  const e = applicationOverview(post, SITE).embeds![0]!
  assertEquals(e.title, 'Team application: Night Owls [OWL]')
  assert(e.description!.includes('**jake** (Manager)'))
  const text = JSON.stringify(e.fields)
  for (const s of ['Ace (captain): **Gold**, has league stats', 'proof: CMG', 'Cy (sub): **Gold**, no proof', '2 of 3 right', '21 minutes writing', 'Tried to paste 2 times']) {
    assert(text.includes(s), s)
  }
  // Proof links and screenshots stay on the site.
  assert(!text.includes('https://x.y/z'))
})

Deno.test('division advice: fits, plays up, or has someone too high', () => {
  assertEquals(divisionAdvice(post), { suggested: 'Genesis', warning: null })
  assertEquals(divisionAdvice({ ...post, division_asked: 'Ascension' }).warning, 'Playing up: the highest rank here is Diamond, and Ascension starts at Crimson 2.')
  assertEquals(divisionAdvice({ ...post, players: [player('Zed', 'crimson_3')] }), { suggested: 'Ascension', warning: 'Someone here is Crimson 3, above Genesis.' })
  assertEquals(divisionAdvice({ ...post, divisions: post.divisions.slice(0, 1) }), { suggested: null, warning: null })
  assert(!JSON.stringify(applicationOverview({ ...post, divisions: [] }, SITE)).includes('"Division"'))
})

Deno.test("seven full answers fit Discord's limits, and nobody is pinged by what they wrote", () => {
  const msgs = applicationAnswers({ ...post, answers: { ...post.answers, why: '@everyone ' + '*'.repeat(790) } })
  assert(msgs.length >= 2)
  assertEquals(msgs.flatMap((m) => m.embeds![0]!.fields!).length, 7)
  for (const m of msgs) {
    assertEquals(m.allowed_mentions, { parse: [] })
    assert(size(m.embeds![0]) <= 6000)
    for (const f of m.embeds![0]!.fields!) assert(f.value.length <= 1024 && f.name.length <= 256)
  }
})

Deno.test('outcomes', () => {
  assertEquals(applicationOutcome(post), null)
  assertEquals(applicationOutcome({ ...post, team_status: 'approved', reviewer: 'sam' })!.text, 'Approved by sam')
  assertEquals(applicationOutcome({ ...post, team_status: 'removed' })!.text, 'Denied')
  assertEquals(applicationOutcome({ ...post, status: 'changes', reviewer: 'sam' })!.text, 'Sent back for more by sam')
  assertEquals(applicationOverview({ ...post, team_status: 'approved', reviewer: 'sam' }, SITE).embeds![0]!.title, 'Approved by sam: Night Owls [OWL]')
})

Deno.test('the reminder says how long it has waited', () => {
  assert(applicationNudge({ name: 'Night Owls', tag: 'OWL', hours: 48 }, SITE).embeds![0]!.description!.includes('48 hours ago'))
})
