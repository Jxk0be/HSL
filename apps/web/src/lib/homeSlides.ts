/** The home page's rotating hero: what each slide says. Pure, so it's tested without the page. */
import type { SeasonStatus } from './seasonPhase'

export type HeroArt = 'squad' | 'scout' | 'smoke' | 'duel'

export interface HeroSlide {
  key: 'season' | 'agents' | 'champions' | 'eights'
  /** On the tab under the picture. */
  tab: string
  /** The headline's two lines: bone, then ash. */
  title: [string, string]
  body: string
  art: HeroArt
  /** What a signed-in member presses instead of "Join with Discord". */
  member: { label: string; to: string }
  /** The quieter button next to it, for everyone. */
  more: { label: string; to: string }
  /** The season on the trophy's plate, when the slide shows the trophy. */
  trophy?: string
}

export interface HeroFacts {
  season: { name: string; status: SeasonStatus | string } | null
  champion: { season_name: string; team_name: string; opponent_name: string; champion_series: number; opponent_series: number } | null
  freeAgents: number
  recruiting: number
  /** On a team, or an account that doesn't play. */
  settled: boolean
}

/** "HSL: Season 2" → "Season 2": the league's name is already on the page. */
export const shortSeason = (name: string) => name.replace(/^HSL:\s*/i, '')

const count = (n: number, one: string, many: string) => `${n.toLocaleString('en-US')} ${n === 1 ? one : many}`

function seasonSlide({ season, settled }: HeroFacts): HeroSlide {
  const base = {
    key: 'season',
    art: 'squad',
    member: settled ? { label: 'Your dashboard', to: '/dashboard' } : { label: 'Find a team', to: '/free-agents' },
  } as const
  if (!season) {
    return {
      ...base,
      tab: 'Next season',
      title: ['The next season', 'is coming'],
      body: '4v4 Modern Warfare 4 for North American players ranked Gold to Iridescent. Sign up now and be ready when it opens.',
      more: { label: 'How it works', to: '/guides/start-here' },
    }
  }
  const name = shortSeason(season.name)
  if (season.status === 'signups') {
    return {
      ...base,
      tab: `${name} signups`,
      title: [name, 'signups are open'],
      body: '4v4 Modern Warfare 4 for North American players ranked Gold to Iridescent. Sign up alone or bring your squad.',
      more: { label: 'How it works', to: '/guides/start-here' },
    }
  }
  return {
    ...base,
    tab: `${name} is live`,
    title: [name, 'is being played'],
    body: '4v4 Modern Warfare 4 for North American players ranked Gold to Iridescent. Sign up as a free agent and a team can still pick you up.',
    more: { label: 'Season hub', to: '/season' },
  }
}

export function heroSlides(f: HeroFacts): HeroSlide[] {
  const agents = f.freeAgents > 0 ? `${count(f.freeAgents, 'player is', 'players are')} on the free agent list` : ''
  const teams = f.recruiting > 0 ? `${count(f.recruiting, 'team is', 'teams are')} recruiting right now` : ''
  const facts = [agents, teams].filter(Boolean).join(' and ')
  const slides: HeroSlide[] = [
    seasonSlide(f),
    {
      key: 'agents',
      tab: 'Free agents',
      title: ["Don't have a team?", 'Captains are looking'],
      body: `${facts ? `${facts}. ` : ''}Say what you play and when you're on, and captains can invite you.`,
      art: 'scout',
      member: { label: 'Free agents', to: '/free-agents' },
      more: { label: 'Teams recruiting', to: '/teams-recruiting' },
    },
  ]
  if (f.champion) {
    const c = f.champion
    slides.push({
      key: 'champions',
      tab: `${shortSeason(c.season_name)} champions`,
      title: [c.team_name, `won ${shortSeason(c.season_name)}`],
      body: `They beat ${c.opponent_name} ${c.champion_series}–${c.opponent_series} in the final, and this trophy is on their player pages for good. The next one is up for grabs.`,
      art: 'smoke',
      member: { label: 'Hall of Champions', to: '/leaderboard#champions' },
      more: { label: 'League records', to: '/records' },
      trophy: shortSeason(c.season_name),
    })
  }
  slides.push({
    key: 'eights',
    tab: '8s pick-ups',
    title: ['Play 8s', 'no team needed'],
    body: 'Casual 4v4 pick-ups from our Discord. Join the queue, the bot makes the teams at eight, and every game moves your Elo. Any rank can play.',
    art: 'duel',
    member: { label: 'Open 8s', to: '/8s' },
    more: { label: 'How 8s work', to: '/8s' },
  })
  return slides
}
