import assert from 'node:assert/strict'
import { test } from 'node:test'
import { imagePath, matchStatusLine, ordinal, previewFor, previewForImage, seriesScore, type OgMatch } from './data.ts'
import { shortHash } from './hash.ts'
import { rewriteHead } from './meta.ts'

const A = '11111111-1111-4111-8111-111111111111'
const B = '22222222-2222-4222-8222-222222222222'

test('previewFor knows the pages with their own preview', () => {
  assert.deepEqual(previewFor(`/matches/${A}`), { kind: 'match', id: A })
  assert.deepEqual(previewFor(`/teams/${A}/`), { kind: 'team', id: A })
  assert.deepEqual(previewFor(`/players/${A}`), { kind: 'player', id: A })
  assert.deepEqual(previewFor(`/recap/${A}/player/${B}`), { kind: 'player-recap', seasonId: A, id: B })
  assert.deepEqual(previewFor(`/recap/${A}/team/${B}`), { kind: 'team-recap', seasonId: A, id: B })
  assert.equal(previewFor(`/players/${A}/achievements`), null)
  assert.equal(previewFor('/teams'), null)
  assert.equal(previewFor('/matches/not-an-id'), null)
})

test('image paths round-trip', () => {
  for (const p of [previewFor(`/matches/${A}`), previewFor(`/recap/${A}/team/${B}`), previewFor(`/players/${B}`)]) {
    assert.ok(p)
    assert.deepEqual(previewForImage(imagePath(p)), p)
  }
  assert.equal(previewForImage(`/og/match/${A}/${B}.png`), null)
  assert.equal(previewForImage(`/og/team-recap/${B}.png`), null)
  assert.equal(previewForImage('/og/../etc.png'), null)
})

const match = (over: Partial<OgMatch>): OgMatch => ({
  id: A,
  stage: 'regular',
  week: 2,
  bracketSlot: null,
  status: 'scheduled',
  scheduledAt: '2026-12-20T01:00:00Z',
  timeTbd: false,
  homeSeries: null,
  awaySeries: null,
  winnerTeamId: null,
  forfeitTeamId: null,
  doubleForfeit: false,
  bestOf: 3,
  home: { id: 'h', name: 'Home', tag: 'HOM', logoUrl: null },
  away: { id: 'a', name: 'Away', tag: 'AWY', logoUrl: null },
  ...over,
})

test('series score and status words', () => {
  assert.equal(seriesScore(match({})), null)
  assert.deepEqual(seriesScore(match({ status: 'confirmed', homeSeries: 2, awaySeries: 1 })), [2, 1])
  assert.deepEqual(seriesScore(match({ status: 'forfeit', forfeitTeamId: 'h', bestOf: 5 })), [0, 3])
  assert.equal(matchStatusLine(match({ status: 'forfeit', forfeitTeamId: 'a' })), 'AWY forfeited')
  assert.equal(matchStatusLine(match({})), 'Sat, Dec 19, 8:00 PM ET')
  assert.match(matchStatusLine(match({ timeTbd: true })), /^Time TBD/)
  assert.equal(ordinal(1), '1st')
  assert.equal(ordinal(12), '12th')
  assert.equal(ordinal(23), '23rd')
})

test('rewriteHead swaps the site-wide tags and escapes text', () => {
  const html = `<html><head>
    <title>Hell Sent League</title>
    <meta
      name="description"
      content="Old
      text"
    />
    <meta property="og:title" content="Hell Sent League" />
    <meta property="og:image" content="https://x/og.png" />
    <meta name="twitter:image" content="https://x/og.png" />
  </head><body></body></html>`
  const out = rewriteHead(html, { title: 'A "B" <C>', description: 'D & E', alt: 'F' }, 'https://x/matches/1', 'https://x/og/match/1.png?v=1')
  assert.match(out, /<title>A &quot;B&quot; &lt;C&gt; · HSL<\/title>/)
  assert.match(out, /<meta name="description" content="D &amp; E" \/>/)
  assert.match(out, /<meta property="og:image" content="https:\/\/x\/og\/match\/1.png\?v=1" \/>/)
  assert.match(out, /<meta name="twitter:image" content="https:\/\/x\/og\/match\/1.png\?v=1" \/>/)
  assert.match(out, /<meta property="og:url" content="https:\/\/x\/matches\/1" \/>/)
  assert.match(out, /<meta name="twitter:title" content="A &quot;B&quot; &lt;C&gt;" \/>/)
  assert.doesNotMatch(out, /Old/)
})

test('shortHash is stable and changes with the text', () => {
  assert.equal(shortHash('abc'), shortHash('abc'))
  assert.notEqual(shortHash('ECL 2–1 CRA'), shortHash('ECL 2–0 CRA'))
})
