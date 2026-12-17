/**
 * Link preview cards (1200×630), as satori element trees in the site's "Bone & Ash" look: ink
 * background, bone text, one gold accent. Pure: images arrive as data URIs (or null).
 */
import { kd, leagueTime, matchLabel, matchStatusLine, ordinal, seriesScore, type OgMatch, type OgPlayerCard, type OgTeamCard } from './data.ts'

export const WIDTH = 1200
export const HEIGHT = 630

const INK = '#0A0A0B'
const SURFACE = '#121214'
const LINE = '#2A2A2F'
const BONE = '#ECE7DE'
const ASH = '#A29D95'
const FAINT = '#8D8983'
const GOLD = '#D5A945'

export interface El {
  type: string
  props: { style?: Record<string, unknown>; children?: unknown; src?: string; width?: number; height?: number }
}
type Child = El | string | null | false | undefined
const h = (type: string, style: Record<string, unknown>, ...children: Child[]): El => {
  const kids = children.filter((c): c is El | string => Boolean(c))
  return { type, props: { style: { display: 'flex', ...style }, children: kids.length === 1 ? kids[0] : kids } }
}
const img = (src: string, size: number, style: Record<string, unknown> = {}): El => ({
  type: 'img',
  props: { src, width: size, height: size, style: { width: size, height: size, flexShrink: 0, objectFit: 'contain', ...style } },
})

export interface Assets {
  emblem: string
}
/** Images for one card, already fetched (null when missing or in a format we can't draw). */
export type Images = Record<string, string | null>

/** The frame every card shares: a gold top line, the HSL mark and an eyebrow, the body, a footer. */
function frame(a: Assets, eyebrow: string, body: El, footer: string): El {
  return h(
    'div',
    { width: WIDTH, height: HEIGHT, flexDirection: 'column', background: INK, color: BONE, fontFamily: 'Display', position: 'relative' },
    h('div', { position: 'absolute', top: 0, left: 0, right: 0, height: 6, background: GOLD }),
    h(
      'div',
      { alignItems: 'center', gap: 18, padding: '44px 64px 0' },
      img(a.emblem, 56),
      h('div', { fontSize: 30, letterSpacing: 4, color: GOLD, textTransform: 'uppercase' }, eyebrow),
    ),
    h('div', { flex: 1, padding: '0 64px', alignItems: 'center' }, body),
    h(
      'div',
      { justifyContent: 'space-between', alignItems: 'center', padding: '22px 64px', borderTop: `2px solid ${LINE}`, background: SURFACE, fontSize: 28, color: ASH, letterSpacing: 2, textTransform: 'uppercase' },
      h('div', {}, footer),
      h('div', { color: BONE }, 'Hell Sent League'),
    ),
  )
}

function logo(team: { tag: string; logoUrl: string | null }, image: string | null | undefined, size: number): El {
  if (image) return img(image, size)
  return h(
    'div',
    { width: size, height: size, alignItems: 'center', justifyContent: 'center', border: `3px solid ${LINE}`, background: SURFACE, fontSize: size / 3, color: BONE },
    team.tag,
  )
}

const truncate = (s: string, n: number) => (s.length > n ? `${s.slice(0, n - 1)}…` : s)
/** Smaller type for long names so they stay on one line. */
const nameSize = (s: string, big: number, max: number) => Math.max(big * 0.55, Math.min(big, Math.floor((big * max) / Math.max(s.length, 1))))

export function matchCard(m: OgMatch, a: Assets, images: Images): El {
  const score = seriesScore(m)
  const side = (t: OgMatch['home'], won: boolean | null) =>
    h(
      'div',
      { flexDirection: 'column', alignItems: 'center', gap: 20, width: 380, opacity: won === false ? 0.55 : 1 },
      logo(t, images[t.id], 210),
      h('div', { fontSize: nameSize(t.name, 54, 13), textAlign: 'center', textTransform: 'uppercase', lineHeight: 1 }, truncate(t.name, 24)),
    )
  const homeWon = score ? m.winnerTeamId === m.home.id : null
  const awayWon = score ? m.winnerTeamId === m.away.id : null
  const middle = score
    ? h(
        'div',
        { flexDirection: 'column', alignItems: 'center', gap: 6 },
        h(
          'div',
          { fontFamily: 'Mono', fontSize: 150, alignItems: 'center', gap: 24, lineHeight: 1 },
          h('div', { color: homeWon ? BONE : FAINT }, String(score[0])),
          h('div', { color: FAINT, fontSize: 90 }, '–'),
          h('div', { color: awayWon ? BONE : FAINT }, String(score[1])),
        ),
        h('div', { fontSize: 32, color: GOLD, letterSpacing: 4, textTransform: 'uppercase' }, matchStatusLine(m)),
      )
    : h('div', { flexDirection: 'column', alignItems: 'center', gap: 8 }, h('div', { fontSize: 150, color: FAINT, lineHeight: 1 }, 'VS'))
  const footer = score || m.status === 'cancelled' ? `${matchLabel(m)} · best of ${m.bestOf}` : `${matchStatusLine(m)} · best of ${m.bestOf}`
  return frame(a, matchLabel(m), h('div', { width: '100%', justifyContent: 'space-between', alignItems: 'center' }, side(m.home, homeWon), middle, side(m.away, awayWon)), footer)
}

function statStrip(stats: { label: string; value: string }[]): El {
  return h(
    'div',
    { gap: 14, marginTop: 34, width: '100%' },
    ...stats.map((s) =>
      h(
        'div',
        { flexDirection: 'column', gap: 6, padding: '14px 20px', border: `2px solid ${LINE}`, background: SURFACE, flex: 1, minWidth: 0 },
        h('div', { fontSize: 24, color: ASH, letterSpacing: 3, textTransform: 'uppercase' }, s.label),
        h('div', { fontFamily: 'Mono', fontSize: 50, lineHeight: 1 }, s.value),
      ),
    ),
  )
}

export function teamCard(t: OgTeamCard, a: Assets, images: Images, recap = false): El {
  const s = t.standing
  const stats = s
    ? [
        { label: t.champion ? 'Champions' : 'Standing', value: t.champion ? '1st' : ordinal(s.rank) },
        { label: 'Series', value: `${s.wins}–${s.losses}` },
        { label: 'Map diff', value: s.mapDiff > 0 ? `+${s.mapDiff}` : String(s.mapDiff) },
      ]
    : []
  const eyebrow = recap ? `${t.seasonName ?? 'Season'} recap` : (t.seasonName ?? 'Team')
  return frame(
    a,
    eyebrow,
    h(
      'div',
      { alignItems: 'center', gap: 56, width: '100%' },
      logo(t.team, images[t.team.id], 300),
      h(
        'div',
        { flexDirection: 'column', flex: 1, minWidth: 0 },
        h('div', { fontSize: 40, color: ASH, letterSpacing: 4 }, t.team.tag),
        h('div', { fontSize: nameSize(t.team.name, 120, 11), textTransform: 'uppercase', lineHeight: 0.95 }, truncate(t.team.name, 26)),
        stats.length ? statStrip(stats) : h('div', { fontSize: 34, color: ASH, marginTop: 30 }, 'No results yet'),
      ),
    ),
    t.champion ? 'Season champions' : s ? `${ordinal(s.rank)} of ${s.teams} teams` : 'Rosters, matches and stats',
  )
}

export function playerCard(p: OgPlayerCard, a: Assets, images: Images, recap = false): El {
  const l = p.line
  const stats = l
    ? [
        { label: 'K/D', value: kd(l.kills, l.deaths) },
        { label: 'Kills', value: String(l.kills) },
        { label: 'Maps', value: String(l.maps) },
        { label: 'Map wins', value: `${l.maps ? Math.round((l.mapWins / l.maps) * 100) : 0}%` },
      ]
    : []
  const avatar = images[p.id]
  const teamTag = (recap ? l?.teamTag : null) ?? p.team?.tag
  return frame(
    a,
    recap ? `${l?.seasonName ?? 'Season'} recap` : 'Player',
    h(
      'div',
      { alignItems: 'center', gap: 48, width: '100%' },
      avatar
        ? img(avatar, 230, { objectFit: 'cover', border: `4px solid ${LINE}` })
        : h('div', { width: 230, height: 230, flexShrink: 0, alignItems: 'center', justifyContent: 'center', background: SURFACE, border: `4px solid ${LINE}`, fontSize: 120 }, p.name.slice(0, 1).toUpperCase()),
      h(
        'div',
        { flexDirection: 'column', flex: 1, minWidth: 0 },
        teamTag ? h('div', { fontSize: 40, color: ASH, letterSpacing: 4 }, teamTag) : null,
        h('div', { fontSize: nameSize(p.name, 120, 11), textTransform: 'uppercase', lineHeight: 0.95 }, truncate(p.name, 24)),
        stats.length ? statStrip(stats) : h('div', { fontSize: 34, color: ASH, marginTop: 30 }, 'No league stats yet'),
      ),
    ),
    l ? `${l.seasonName} · regular season` : 'Profile, team and stats',
  )
}

export { leagueTime }
