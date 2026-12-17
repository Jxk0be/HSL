import { kd, loadMatch, loadPlayer, loadTeam, matchLabel, matchStatusLine, ordinal, seriesScore, type Env, type PreviewKind } from './data.ts'

export interface PageMeta {
  title: string
  description: string
  /** Alt text for the preview image. */
  alt: string
}

const SITE = 'Hell Sent League'

/** Title and description for a page's link preview, or null when the record doesn't exist. */
export async function metaFor(env: Env, p: PreviewKind): Promise<PageMeta | null> {
  if (p.kind === 'match') {
    const m = await loadMatch(env, p.id)
    if (!m) return null
    const score = seriesScore(m)
    const title = score ? `${m.home.tag} ${score[0]}–${score[1]} ${m.away.tag}` : `${m.home.name} vs ${m.away.name}`
    return {
      title: `${title} · ${matchLabel(m)}`,
      description: `${m.home.name} vs ${m.away.name}. ${matchStatusLine(m)}. Best of ${m.bestOf}, ${SITE}.`,
      alt: `${m.home.name} vs ${m.away.name}`,
    }
  }
  if (p.kind === 'team' || p.kind === 'team-recap') {
    const t = await loadTeam(env, p.id)
    if (!t) return null
    const s = t.standing
    const record = s ? `${t.champion ? 'Champions' : `${ordinal(s.rank)} of ${s.teams}`} · ${s.wins}–${s.losses} in series` : 'No results yet'
    return {
      title: p.kind === 'team-recap' ? `${t.team.name}: ${t.seasonName ?? 'Season'} recap` : `${t.team.name} [${t.team.tag}]`,
      description: `${record}${t.seasonName ? ` · ${t.seasonName}` : ''}. Roster, matches and stats on ${SITE}.`,
      alt: `${t.team.name} team card`,
    }
  }
  const pl = await loadPlayer(env, p.id, p.kind === 'player-recap' ? p.seasonId : undefined)
  if (!pl) return null
  const l = pl.line
  const stats = l ? `${kd(l.kills, l.deaths)} K/D, ${l.kills} kills over ${l.maps} maps in ${l.seasonName}` : 'No league stats yet'
  return {
    title: p.kind === 'player-recap' ? `${pl.name}: ${l?.seasonName ?? 'Season'} recap` : `${pl.name}${pl.team ? ` [${pl.team.tag}]` : ''}`,
    description: `${stats}. ${SITE}.`,
    alt: `${pl.name} player card`,
  }
}

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

/** Swaps the site-wide tags in index.html for this page's title, description, url and image. */
export function rewriteHead(html: string, meta: PageMeta, url: string, image: string): string {
  const set = (attr: 'property' | 'name', key: string, value: string) => {
    const re = new RegExp(`<meta\\s+${attr}="${key.replace(/[.:]/g, '\\$&')}"\\s+content="[^"]*"\\s*/?>`, 'i')
    const tag = `<meta ${attr}="${key}" content="${esc(value)}" />`
    html = re.test(html) ? html.replace(re, tag) : html.replace('</head>', `    ${tag}\n  </head>`)
  }
  set('property', 'og:title', meta.title)
  set('property', 'og:description', meta.description)
  set('property', 'og:url', url)
  set('property', 'og:image', image)
  set('property', 'og:image:alt', meta.alt)
  set('name', 'twitter:title', meta.title)
  set('name', 'twitter:description', meta.description)
  set('name', 'twitter:image', image)
  // The multi-line description tag in index.html.
  html = html.replace(/<meta\s+name="description"\s+content="[^"]*"\s*\/?>/is, `<meta name="description" content="${esc(meta.description)}" />`)
  html = html.replace(/<title>[^<]*<\/title>/i, `<title>${esc(meta.title)} · HSL</title>`)
  return html
}
