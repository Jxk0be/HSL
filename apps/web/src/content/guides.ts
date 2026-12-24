/**
 * The guides on /guides. The videos are made by scripts/guide-videos (same slugs) and live in
 * public/guides as <slug>.mp4 with a <slug>.webp preview picture. When a rule or a page changes, change
 * the steps here and record the video again.
 */
import lengths from './guideLengths.json'

export interface GuideStep {
  title: string
  text: string
}

export interface Guide {
  slug: string
  title: string
  /** Who it's for. */
  audience: string
  summary: string
  steps: readonly GuideStep[]
  /** Where to do it. */
  action: { label: string; to: string }
  /** Rulebook sections or rules it follows. */
  rules: readonly string[]
}

export const guideGroups: readonly { label: string; guides: readonly Guide[] }[] = [
  {
    label: 'Get started',
    guides: [
      {
        slug: 'create-a-team',
        title: 'Create a team',
        audience: 'Captains',
        summary: 'From picking a division to getting approved by Staff.',
        steps: [
          { title: 'Open My Team', text: 'Sign in with Discord, then open My Team from the account menu. Teams can be made while signups are open.' },
          { title: 'Pick your division', text: 'Your highest-ranked player decides which one. Staff check it when they approve the team.' },
          { title: 'Add a name, tag and logo', text: 'The logo is optional, and you can change all of it later.' },
          { title: 'Invite at least 3 players', text: 'They accept on the website or in their Discord DMs. Invites last 7 days.' },
          { title: 'Send your team application', text: 'It opens once you have 4 players. Answer in your own words, and add proof of rank for players with no HSL stats.' },
          { title: 'Wait for Staff', text: 'Your team’s entry fee has to be paid before they can approve it. You usually hear back within 24 to 48 hours. Did you captain a team last season? My Team offers to bring it back.' },
        ],
        action: { label: 'Go to My Team', to: '/my-team' },
        rules: ['3'],
      },
      {
        slug: 'find-a-team',
        title: 'Find a team',
        audience: 'Players without a team',
        summary: 'Let captains find you, and accept your invite.',
        steps: [
          { title: 'Finish your profile', text: 'Add your Activision ID, platform and rank: your peak in the last Call of Duty or your current rank, whichever is higher.' },
          { title: 'Post as a free agent', text: 'Use the Free Agents page, or the button at the top of #free-agents in Discord. Say when you can play.' },
          { title: 'Answer teams that are recruiting', text: 'Press “I’m interested” on Teams recruiting, and the captains get a ping.' },
          { title: 'Accept your invite', text: 'The bot sends you a DM, and the invite is on your profile too. Accepting puts you on the roster right away.' },
        ],
        action: { label: 'Go to Free Agents', to: '/free-agents' },
        rules: ['3.6'],
      },
    ],
  },
  {
    label: 'Play your match',
    guides: [
      {
        slug: 'match-week',
        title: 'Your match week',
        audience: 'Everyone',
        summary: 'The whole week in one video, from setting the time to the final score.',
        steps: [
          { title: 'Set the time', text: 'Captains agree on it by Wednesday, 5:00 PM ET. If they don’t, Staff pick it.' },
          { title: 'Check in', text: 'Every player checks in for themselves before the match starts. Each team needs 4.' },
          { title: 'Do the map veto', text: 'It opens as soon as the match has a time, and has to be finished 8 hours before it.' },
          { title: 'Report the scores', text: 'Both captains report after the match. When the scores match, the result is final.' },
        ],
        action: { label: 'See the matches', to: '/matches' },
        rules: ['6', '7', '9'],
      },
      {
        slug: 'set-a-match-time',
        title: 'Set a match time',
        audience: 'Captains, co-captains and managers',
        summary: 'Propose a time, accept one, and what happens at the deadline.',
        steps: [
          { title: 'Tick when you can play', text: 'Every player can, on the match page or in Discord. It’s optional and only helps the captains.' },
          { title: 'Propose a time', text: 'On the match page, or with /schedule in your match channel. It has to be at least 5 hours away and by Sunday, 7:00 PM ET.' },
          { title: 'Get it accepted', text: 'The other team accepts in Discord or on the match page. No two league matches can start within 2 hours of each other, so the first match to take a time gets it.' },
          { title: 'Do it by Wednesday, 5:00 PM ET', text: 'Until then you can move it with a new proposal. After that only Staff can change it, and they pick a time if you haven’t.' },
        ],
        action: { label: 'See the matches', to: '/matches' },
        rules: ['6'],
      },
      {
        slug: 'check-in',
        title: 'Check in',
        audience: 'Every player',
        summary: 'Tell your team and the league you’re playing.',
        steps: [
          { title: 'Press Check in', text: 'In your match channel or on the match page, any time from when the match has a time until it starts. Each team needs 4, and only players who checked in can play or sub in.' },
          { title: 'Can’t make it?', text: 'Press “I can’t play” as early as you can, so your captain can find someone else.' },
          { title: 'Watch for reminders', text: 'The bot pings your team 24 hours and 1 hour before the match while it’s short of 4. If the match gets a new time, everyone checks in again.' },
        ],
        action: { label: 'See the matches', to: '/matches' },
        rules: ['7.2'],
      },
      {
        slug: 'map-veto',
        title: 'The map veto',
        audience: 'Captains, co-captains and managers',
        summary: 'Ban maps, pick maps and choose your sides.',
        steps: [
          { title: 'Choose Team A or Team B', text: 'The higher seed chooses. Before both teams have a result, a coin flip decides who does.' },
          { title: 'Ban and pick maps', text: 'Take turns on the match page or with the buttons in Discord: Hardpoint, then Search & Destroy, then Hijack.' },
          { title: 'Choose your side', text: 'When the other team picks a map, you choose Team 1 or Team 2 in the lobby.' },
          { title: 'Finish 8 hours before the match', text: 'There’s no clock per turn, but turn time adds up. If the veto isn’t done, the team that used more time loses the rest of its turns.' },
          { title: 'Play those maps', text: 'The final list is on the match page and in Discord. Only Staff can change it.' },
        ],
        action: { label: 'See the map pool', to: '/maps' },
        rules: ['7.7'],
      },
    ],
  },
  {
    label: 'After the match',
    guides: [
      {
        slug: 'report-scores',
        title: 'Report your scores',
        audience: 'Captains, co-captains and managers',
        summary: 'Both teams report the map scores. It takes a minute.',
        steps: [
          { title: 'Open your match', text: 'Press “Report this match” on the match page after you’ve played.' },
          { title: 'Enter the final score of each map', text: 'The modes and maps are filled in from your veto. Leave out maps you didn’t play.' },
          { title: 'Add screenshots', text: 'They’re optional, but they settle disputes fast.' },
          { title: 'Submit it', text: 'When the other team sends the same scores, the result is final. You don’t report player stats: casters add those.' },
          { title: 'Or use /report in Discord', text: 'Pick the match and type one score per map, in the order the label shows.' },
          { title: 'If something doesn’t match', text: 'You both see which map is different. Check yours and send it again, or Staff decide. If the other team never reports, yours counts 24 hours after the match.' },
        ],
        action: { label: 'See the matches', to: '/matches' },
        rules: ['9'],
      },
      {
        slug: 'no-shows-and-disputes',
        title: 'No-shows and disputes',
        audience: 'Captains, co-captains and managers',
        summary: 'What to do when the other team isn’t there, or something went wrong.',
        steps: [
          { title: 'Report a no-show', text: 'From 15 minutes to 1 hour after the start, with the button or /noshow in Discord or on the match page. Your team needs 4 players checked in, and you win by forfeit. After an hour, ask Staff.' },
          { title: 'Open a dispute', text: 'On the match page, within 24 hours of the match. Pick what it’s about.' },
          { title: 'Say what happened', text: 'Name the map, the time and who was involved. This part is public.' },
          { title: 'Add your proof', text: 'Screenshots and clip links stay private. The result is on hold until Staff decide.' },
          { title: 'Or use /dispute in Discord', text: 'Either way you get a private thread with both captains and Staff. Their decision is final.' },
        ],
        action: { label: 'See the matches', to: '/matches' },
        rules: ['7.3', '10'],
      },
    ],
  },
]

export const guides: readonly Guide[] = guideGroups.flatMap((g) => g.guides)

export const findGuide = (slug: string): Guide | null => guides.find((g) => g.slug === slug) ?? null

/** The guide after this one, or the first after the last. */
export function nextGuide(slug: string): Guide | null {
  const i = guides.findIndex((g) => g.slug === slug)
  return i < 0 ? null : (guides[(i + 1) % guides.length] ?? null)
}

export const guideVideo = (g: Guide): string => `/guides/${g.slug}.mp4`
export const guidePoster = (g: Guide): string => `/guides/${g.slug}.webp`

/** 47 → "0:47". */
export const formatLength = (seconds: number): string => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`

/** The video's length; the recorder writes guideLengths.json. */
export const guideLength = (g: Guide): string => formatLength((lengths as Record<string, number>)[g.slug] ?? 0)
