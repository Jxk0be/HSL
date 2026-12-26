import { assertEquals } from 'jsr:@std/assert@1'
import { interestNotice, recruitPostMessage, type RecruitPost } from './recruit_messages.ts'

const post: RecruitPost = {
  id: 'p1',
  teamId: 't1',
  teamName: 'Night Owls',
  teamTag: 'NO',
  logoUrl: 'https://cdn.example/logo.png',
  flyerUrl: null,
  lookingFor: 'sub',
  roles: ['SMG'],
  availability: 'Weeknights after 8 PM ET',
  note: 'Chill comms, want to win.',
  division: null,
  open: 2,
  startersOpen: 0,
  subsOpen: 2,
}

Deno.test('recruiting card names the team, never pings and has the interest button', () => {
  const msg = recruitPostMessage(post, 'https://hsl.example')
  assertEquals(msg.allowed_mentions, { parse: [] })
  assertEquals(msg.content, '**Night Owls** [NO] is looking for a sub')
  const e = msg.embeds![0]!
  assertEquals(e.url, 'https://hsl.example/teams/t1')
  assertEquals(e.thumbnail, { url: 'https://cdn.example/logo.png' })
  assertEquals(e.fields![0], { name: 'Looking for', value: 'Sub', inline: true })
  assertEquals(e.fields![2], { name: 'Open spots', value: '2 sub', inline: true })
  assertEquals(e.fields![3]!.name, 'When they play')
  // deno-lint-ignore no-explicit-any
  assertEquals((msg.components![0] as any).components[0].custom_id, 'recruit:interest:p1')
})

Deno.test('the division comes first when there are several', () => {
  assertEquals(recruitPostMessage({ ...post, division: 'Genesis' }, 'https://x').embeds![0]!.fields![0], { name: 'Division', value: 'Genesis', inline: true })
})

Deno.test('a flyer is the card\'s large image, and only when there is one', () => {
  assertEquals(recruitPostMessage(post, 'https://x').embeds![0]!.image, undefined)
  assertEquals(recruitPostMessage({ ...post, flyerUrl: 'https://cdn.example/flyer.webp' }, 'https://x').embeds![0]!.image, { url: 'https://cdn.example/flyer.webp' })
})

Deno.test('recruiting card without optional bits', () => {
  const msg = recruitPostMessage({ ...post, lookingFor: 'any', roles: [], availability: null, note: null, logoUrl: null, startersOpen: 1, subsOpen: 1 }, 'https://x')
  assertEquals(msg.content, '**Night Owls** [NO] is looking for a starter or sub')
  assertEquals(msg.embeds![0]!.fields!.length, 3)
  assertEquals(msg.embeds![0]!.fields![1]!.value, 'Any')
  assertEquals(msg.embeds![0]!.fields![2]!.value, '1 starter, 1 sub')
  assertEquals(msg.embeds![0]!.thumbnail, undefined)
})

Deno.test('recruiting card lists several roles', () => {
  const msg = recruitPostMessage({ ...post, roles: ['AR', 'SMG'] }, 'https://x')
  assertEquals(msg.embeds![0]!.fields![1], { name: 'Roles', value: 'AR, SMG', inline: true })
})

Deno.test('interest notice pings only the captains', () => {
  const msg = interestNotice({ id: 'u1', name: 'kairo', discordId: '42', role: 'AR' }, ['7', '8'], 'https://x')
  assertEquals(msg.content, '<@7> <@8>')
  assertEquals(msg.allowed_mentions, { parse: [], users: ['7', '8'] })
  assertEquals(msg.embeds![0]!.title, 'kairo is interested in joining')
  assertEquals(msg.embeds![0]!.description!.includes('(plays AR)'), true)
})
