/** Home page copy: an ad for the league. Keep league facts in step with CLAUDE.md and rules/rulebook.md. */
export const homeContent = {
  /** For screen readers and search: the slides below change. */
  heading: 'Hell Sent League: 4v4 Modern Warfare 4 for North American players',
  /** Under the Discord button. */
  small: "Free to sign up. Your email stays private.",
  join: {
    title: 'How to join',
    steps: [
      { title: 'Link your Discord', body: 'Press the button and approve it in Discord. No new password to remember.' },
      { title: 'Add your game details', body: 'Your Activision ID, your platform and your rank. That puts you on the free agent list.' },
      { title: 'Get on a team', body: 'Captains invite you straight from the list. Got a squad already? Start your own team while signups are open.' },
    ],
  },
  answers: [
    { q: "What if I don't have a team?", a: 'Sign up alone and write a short free agent post. Captains can invite you from it.', link: { label: 'See free agents', to: '/free-agents' } },
    { q: 'What does it cost?', a: 'Nothing for you. A team pays $25 for the season, and the captain takes care of it.', link: { label: 'Entry rules', to: '/rules#1.5' } },
    { q: 'When do we play?', a: 'Two matches a week. Your team and your opponent pick the times together, any day up to Sunday evening.', link: { label: 'How match times work', to: '/rules#6' } },
    { q: 'Who can play?', a: 'North American players ranked Gold to Iridescent, on any platform.', link: { label: 'Who can play', to: '/rules#2' } },
  ],
  closing: { title: "You've got Discord. That's all you need.", member: 'Know someone who should be playing?', memberBody: 'Send them the Discord invite. They sign up the same way you did.' },
} as const
