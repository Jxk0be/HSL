import { assertEquals } from 'jsr:@std/assert@1'
import { profileFields } from './discord_profile.ts'

Deno.test('profile fields use the display name and the avatar URL Discord login would give', () => {
  assertEquals(profileFields({ id: '100000000016777216', username: 'jake', global_name: 'Jake', avatar: '0123456789abcdef0123456789abcdef' }), {
    discord_username: 'Jake',
    avatar_url: 'https://cdn.discordapp.com/avatars/100000000016777216/0123456789abcdef0123456789abcdef.png',
  })
})

Deno.test('animated avatars are gifs; no display name falls back to the username', () => {
  const f = profileFields({ id: '1', username: 'kairo', global_name: null, avatar: 'a_abc' })
  assertEquals(f.discord_username, 'kairo')
  assertEquals(f.avatar_url, 'https://cdn.discordapp.com/avatars/1/a_abc.gif')
})

Deno.test('no avatar uses the default avatar for that account', () => {
  // (100000000016777216 >> 22) % 6 = 4
  assertEquals(profileFields({ id: '100000000016777216', username: 'x', avatar: null }).avatar_url, 'https://cdn.discordapp.com/embed/avatars/4.png')
})
