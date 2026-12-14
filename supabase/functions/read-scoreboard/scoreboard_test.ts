import { assertEquals } from 'jsr:@std/assert@1'
import { isCasterShot, parseReply } from './scoreboard.ts'

const reply = (data: unknown) => ({ candidates: [{ content: { parts: [{ text: 'hmm', thought: true }, { text: JSON.stringify(data) }] } }] })

Deno.test('parseReply keeps good rows and drops impossible numbers', () => {
  const b = parseReply(
    reply({
      mode: 'Hardpoint',
      map: ' Sentry ',
      teams: [
        { name: 'NIGHTHOWL', score: 250, players: [{ name: 'glare', kills: 22, deaths: 19 }, { name: 'x', kills: 3000, deaths: 1.5 }, { name: ' ', kills: null, deaths: null }] },
        { name: null, score: null, players: [{ name: 'Øki', kills: 24, deaths: null }] },
      ],
    }),
  )
  assertEquals(b?.map, 'Sentry')
  assertEquals(b?.teams[0]?.players, [{ name: 'glare', kills: 22, deaths: 19 }, { name: 'x', kills: null, deaths: null }])
  assertEquals(b?.teams[1], { name: null, score: null, players: [{ name: 'Øki', kills: 24, deaths: null }] })
})

Deno.test('parseReply: no scoreboard, blocked or broken answers are null', () => {
  assertEquals(parseReply(reply({ mode: null, map: 'Lotus', teams: [] })), null)
  assertEquals(parseReply(reply('nope')), null)
  assertEquals(parseReply({ candidates: [{ content: { parts: [{ text: '{"teams": [' }] } }] }), null)
  assertEquals(parseReply({ promptFeedback: { blockReason: 'OTHER' } }), null)
  assertEquals(parseReply(null), null)
})

Deno.test('isCasterShot: only this match’s caster folder', () => {
  const m = '819f2715-f408-4577-822d-6f2b962d1423'
  assertEquals(isCasterShot(`casters/${m}/map1-abc0.webp`, m), true)
  assertEquals(isCasterShot(`matches/${m}/t/map1-abc0.webp`, m), false)
  assertEquals(isCasterShot(`casters/${m}/../../matches/x.webp`, m), false)
  assertEquals(isCasterShot(`casters/${m}/a.webp`, 'bcf21541-dfb6-4966-a92c-f4328d986206'), false)
  assertEquals(isCasterShot('casters//a.webp', ''), false)
})
