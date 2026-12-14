/** Site-wide config. League copy and links live here, not hard-coded in components. */
export const site = {
  name: 'Hell Sent League',
  shortName: 'HSL',
  /** The two lines of the logo lockup. */
  wordmark: ['Hell Sent', 'League'],
  tagline: 'Competitive Call of Duty for NA players, Gold to Crimson.',
  discordInviteUrl: import.meta.env.VITE_DISCORD_INVITE_URL,
  /** #lf-8s channel link for the /8s page (falls back to the invite). */
  discordEightsUrl: import.meta.env.VITE_DISCORD_EIGHTS_URL || import.meta.env.VITE_DISCORD_INVITE_URL,
  /** HSL Discord server id (optional): channel links are https://discord.com/channels/<guild>/<channel>. */
  discordGuildId: import.meta.env.VITE_DISCORD_GUILD_ID || '',
  leagueTimezone: 'America/New_York',
  /** Season hub copy and the fixed format facts (the rest comes from season settings). */
  game: 'Call of Duty: Modern Warfare 4',
  gameShort: 'MW4',
  teamSize: '4v4',
  seriesFormat: 'Best of 3',
  seasonAbout: [
    'An invite-only Call of Duty league for North American players ranked Gold to Crimson. Entry is free.',
    'Teams of four starters and up to three subs play two best-of-three series a week (Hardpoint, Hijack, then Search & Destroy) under the CDL ruleset and our Gentlemen\'s Agreements. Both captains report every match, and the top teams go to the playoffs.',
  ],
} as const

/** Navigation. `header` items sit in the desktop header nav; the rest go in its "More" menu. */
export type NavIcon =
  | 'home'
  | 'season'
  | 'matches'
  | 'teams'
  | 'leaderboard'
  | 'watch'
  | 'casters'
  | 'caster'
  | 'free-agents'
  | 'players'
  | 'maps'
  | 'rules'
  | 'audit'
  | 'standings'
  | 'eights'
  | 'pickem'
  | 'admin'
  | 'dashboard'

export interface NavItem {
  label: string
  /** Shorter label where space is tight. */
  short?: string
  to: string
  icon: NavIcon
  header: boolean
  /** Only shown when signed in / to staff. */
  auth?: boolean
  staff?: boolean
}

export const mainNav: readonly NavItem[] = [
  { label: 'Home', to: '/', icon: 'home', header: true },
  { label: 'Dashboard', short: 'Me', to: '/dashboard', icon: 'dashboard', header: true, auth: true },
  { label: 'Matches', to: '/matches', icon: 'matches', header: true },
  { label: 'Rosters', to: '/teams', icon: 'teams', header: true },
  { label: 'Standings', to: '/standings', icon: 'standings', header: true },
  { label: 'Leaderboard', short: 'Ranks', to: '/leaderboard', icon: 'leaderboard', header: true },
  { label: 'Watch', to: '/watch', icon: 'watch', header: true },
  { label: "Pick'em", to: '/pickem', icon: 'pickem', header: false },
  { label: 'Season', to: '/season', icon: 'season', header: false },
  { label: 'Free Agents', short: 'FAs', to: '/free-agents', icon: 'free-agents', header: false },
  { label: 'Players', to: '/players', icon: 'players', header: false },
  { label: '8s', to: '/8s', icon: 'eights', header: false },
  { label: 'Maps', to: '/maps', icon: 'maps', header: false },
  { label: 'Rules', to: '/rules', icon: 'rules', header: false },
  { label: 'Casters', to: '/casters', icon: 'casters', header: false },
  { label: 'Audit Log', to: '/audit-log', icon: 'audit', header: false },
  { label: 'Caster section', short: 'Caster', to: '/caster', icon: 'caster', header: false, staff: true },
  { label: 'Control center', to: '/admin', icon: 'admin', header: false, staff: true },
]

/** Phone tab bar: Home, Matches, (raised "My match"), Rosters (/teams), then "More". */
export const tabBarNav = ['/', '/matches', '/teams'] as const
