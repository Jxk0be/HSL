/** Site-wide config. League copy and links live here, not hard-coded in components. */
export const site = {
  name: 'Hell Sent League',
  shortName: 'HSL',
  /** The two lines of the logo lockup. */
  wordmark: ['Hell Sent', 'League'],
  tagline: 'Competitive Call of Duty for NA players, Gold to Iridescent.',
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
  /**
   * The running season's playoffs aren't decided (rule 5.8): show TBD instead of a format or who's in.
   * The bot's switch is PLAYOFFS_TBD (supabase/functions/_shared/playoffs_tbd.ts).
   */
  playoffsTbd: true as boolean,
  /** Paid before Staff approve the team (rule 1.5). Season 1 was free. */
  entryFee: '$25 per team',
  /** How a captain pays it (My Team). */
  entryPay: 'Pay Face, the league owner, on Discord.',
  /** Tournament entries and prizes are settled by hand; the site only shows the text Staff typed. */
  tournamentMoney: 'Face, the league owner, handles entries and prizes on Discord.',
  tournamentPay: 'Pay Face, the league owner, on Discord.',
  seriesFormat: 'Best of 5',
  seasonAbout: [
    'An invite-only Call of Duty league for North American players ranked Gold to Iridescent.',
    'Teams of four starters and up to three subs play two best-of-five series a week (Hardpoint, Search & Destroy and Hijack) under the CDL ruleset and our Gentlemen\'s Agreements. Both captains report every match.',
  ],
} as const

export type NavIcon =
  | 'home'
  | 'season'
  | 'matches'
  | 'teams'
  | 'leaderboard'
  | 'watch'
  | 'casters'
  | 'free-agents'
  | 'players'
  | 'maps'
  | 'rules'
  | 'guides'
  | 'audit'
  | 'standings'
  | 'eights'
  | 'pickem'
  | 'compare'
  | 'records'
  | 'awards'
  | 'transactions'
  | 'tournaments'

export interface NavLink {
  label: string
  to: string
  /** Only shown when signed in. */
  auth?: boolean
}

export interface NavItem {
  label: string
  /** Shorter label for the phone tiles. */
  short?: string
  /** One line under the label in the desktop menu. */
  hint: string
  to: string
  icon: NavIcon
  /** Other paths that count as this page. */
  also?: readonly string[]
}

export interface NavGroup {
  label: string
  items: readonly NavItem[]
}

/**
 * Navigation. The desktop header shows `headerLinks`, then one menu per `navGroups` entry; the phone
 * More sheet shows the same groups. Home is the logo; Dashboard and the staff pages are in the account
 * menu too. A new page goes in the group it belongs to.
 */
export const headerLinks: readonly NavLink[] = [
  { label: 'Dashboard', to: '/dashboard', auth: true },
  { label: 'Matches', to: '/matches' },
]

export const navGroups: readonly NavGroup[] = [
  {
    label: 'League',
    items: [
      { label: 'Season', hint: 'Dates, format and progress', to: '/season', icon: 'season' },
      { label: 'Standings', hint: 'Who is in front, by series win %', to: '/standings', icon: 'standings' },
      { label: 'Leaderboard', hint: 'Top players and teams', to: '/leaderboard', icon: 'leaderboard' },
      { label: 'Records', hint: 'The best games and runs in league history', to: '/records', icon: 'records' },
      { label: 'Awards', hint: 'The season awards, voted by the players', to: '/awards', icon: 'awards' },
      { label: 'Maps', hint: 'The map pool for each mode', to: '/maps', icon: 'maps' },
      { label: 'Rules', hint: 'The full rulebook', to: '/rules', icon: 'rules' },
      { label: 'Guides', hint: 'Short videos: teams, match times, scores', to: '/guides', icon: 'guides' },
      { label: 'Audit Log', hint: 'Every staff action, in public', to: '/audit-log', icon: 'audit' },
    ],
  },
  {
    label: 'Teams',
    items: [
      { label: 'Rosters', hint: 'Every team this season', to: '/teams', icon: 'teams' },
      { label: 'Transactions', hint: 'Signings, departures and captain changes', to: '/transactions', icon: 'transactions' },
      { label: 'Players', hint: 'Everyone in the league', to: '/players', icon: 'players' },
      { label: 'Compare', hint: 'Two players side by side', to: '/compare', icon: 'compare' },
      {
        label: 'Free Agents',
        hint: 'Players and teams looking for each other',
        to: '/free-agents',
        icon: 'free-agents',
        also: ['/teams-recruiting'],
      },
    ],
  },
  {
    label: 'Play',
    items: [
      { label: 'Tournaments', hint: 'Enter a team and play for the bracket', to: '/tournaments', icon: 'tournaments' },
      { label: '8s', hint: 'Casual 4v4 pick-ups with ranks', to: '/8s', icon: 'eights' },
      { label: "Pick'em", hint: 'Call the winners, free to enter', to: '/pickem', icon: 'pickem' },
    ],
  },
  {
    label: 'Watch',
    items: [
      { label: 'Streams & Replays', short: 'Streams', hint: 'Live now and past matches', to: '/watch', icon: 'watch' },
      { label: 'Casters', hint: 'The people behind the mic', to: '/casters', icon: 'casters' },
    ],
  },
]

/** Phone tab bar: Home, Matches, (raised "My match"), Rosters, then "More". */
export const tabBarNav: readonly { label: string; to: string; icon: NavIcon }[] = [
  { label: 'Home', to: '/', icon: 'home' },
  { label: 'Matches', to: '/matches', icon: 'matches' },
  { label: 'Rosters', to: '/teams', icon: 'teams' },
]
