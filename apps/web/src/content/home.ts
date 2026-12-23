import { site } from '@/config/site'

/** Home page copy. Keep league facts in step with CLAUDE.md and rules/rulebook.md. */
export const homeContent = {
  eyebrow: 'Call of Duty · NA · Gold to Iridescent',
  headline: 'One league. Every map matters.',
  intro: 'Follow the standings, match results, and player performances as the HSL season unfolds.',
  /** Between seasons (the season's own name and status show while there's one). */
  status: 'Next season · Signups open soon',
  facts: [
    { label: 'Entry', value: site.entryFee },
    { label: 'Ranks', value: 'Gold – Iridescent' },
    { label: 'Format', value: 'Best of 5' },
    { label: 'Match times', value: 'You pick · by Sun 7 PM ET' },
  ],
  /** Logged-out landing hero. */
  hero: {
    eyebrow: `Invite-only · NA · ${site.entryFee}`,
    headline: ['One league.', 'Every map matters.'],
    intro: 'Follow the standings, match results, and player performances as the HSL season unfolds.',
  },
  /** "How the league works" grid; `to` is a site path, `discord` links to the invite. */
  features: [
    { icon: 'season', title: 'Season format', body: 'Preseason, a regular season of two best-of-5 series a week, then a one-night, top-8 single-elimination playoff in each division.', to: '/season' },
    { icon: 'teams', title: 'Teams & free agents', body: 'Build a squad of four starters and three subs, or get scouted off the free agent board.', to: '/teams' },
    { icon: 'matches', title: 'Your schedule', body: 'Each week you get a channel with your opponent and agree on a time by Wednesday. Play by Sunday night, and check in before the match.', to: '/rules#6' },
    { icon: 'leaderboard', title: 'Verified results', body: 'Both captains report every map. Results count when the two reports agree, and casters record the player stats.', to: '/leaderboard' },
    { icon: 'watch', title: 'Broadcasts', body: 'Casters stream the biggest matches live, with replays on the Watch page.', to: '/watch' },
    { icon: 'eights', title: '8s pick-ups', body: 'Queue for casual 4v4s between league matches. Eight players, a Bo1 or Bo3 vote, and a leaderboard.', to: '/8s' },
    { icon: 'discord', title: 'Discord bot', body: 'Reminders, check-in, results and team channels run straight from the league Discord.', discord: true },
  ],
  cta: {
    title: 'Gold to Iridescent. Prove it.',
    body: 'A real season, and every map on the record. Entry is $25 per team, paid by the captain once the team is approved. Sign in with Discord to get started.',
  },
  pillars: [
    {
      title: 'Real season structure',
      body: 'Two preseason weeks, a regular season with two matches a week, then a one-night, top-8 single-elimination playoff in each division.',
    },
    {
      title: 'Verified results',
      body: 'Both captains report every map, results count when the reports agree, and casters record the player stats.',
    },
    {
      title: 'Staff in the open',
      body: 'Every staff action lands in a public audit log, and staff can never rule on their own team.',
    },
  ],
} as const
