import { PRESEASON_TIMES, RESCHEDULE_TIMES } from './time.ts'

/**
 * Slash command definitions: the single source for scripts/register-commands.ts and the router.
 * Plain TypeScript with no Deno or Node APIs, so both runtimes can import it.
 */

export const APPLICATION_COMMAND_TYPE = { CHAT_INPUT: 1 } as const

export interface CommandDefinition {
  name: string
  description: string
  type?: number
  options?: unknown[]
  /** Discord permission bits as a string; omit for everyone. */
  default_member_permissions?: string | null
  dm_permission?: boolean
}

export const COMMANDS: CommandDefinition[] = [
  { name: 'ping', description: 'Check that the bot is online', type: 1, dm_permission: false },
  { name: 'link', description: 'Get the link to your HSL profile', type: 1, dm_permission: false },
  { name: 'help', description: 'What this channel is for and which bot commands work here', type: 1, dm_permission: false },
  {
    name: 'stats',
    description: "A player's caster stats this season (K/D, kills, maps, rank) and career",
    type: 1,
    dm_permission: false,
    options: [{ type: 6, name: 'player', description: 'Whose stats (leave empty for your own)', required: false }],
  },
  { name: 'standings', description: 'The league standings, by series win %', type: 1, dm_permission: false },
  {
    name: 'team',
    description: "A team's record, rank, roster and next match",
    type: 1,
    dm_permission: false,
    options: [{ type: 3, name: 'team', description: 'Which team (leave empty for your own)', required: false, autocomplete: true }],
  },
  {
    name: 'next',
    description: "A team's next match: opponent, time and stream",
    type: 1,
    dm_permission: false,
    options: [{ type: 3, name: 'team', description: 'Which team (leave empty for your own)', required: false, autocomplete: true }],
  },
  { name: 'bracket', description: 'The playoff bracket', type: 1, dm_permission: false },
  {
    name: 'compare',
    description: 'Two players side by side: K/D, kills, maps, win % and head to head',
    type: 1,
    dm_permission: false,
    options: [
      { type: 6, name: 'player1', description: 'A player', required: true },
      { type: 6, name: 'player2', description: 'Another player (leave empty to compare with yourself)', required: false },
    ],
  },
  {
    name: 'lfg',
    description: 'Free agent posts in #free-agents',
    type: 1,
    dm_permission: false,
    options: [
      { type: 1, name: 'post', description: 'Post or edit your free agent post (shows on the site too)' },
      { type: 1, name: 'remove', description: 'Take your free agent post down' },
    ],
  },
  {
    name: 'scrim',
    description: 'Practice matches between league teams: post one, see open ones, or call yours off',
    type: 1,
    dm_permission: false,
    options: [
      {
        type: 1,
        name: 'post',
        description: 'Look for a scrim (captains, co-captains and managers)',
        options: [
          { type: 3, name: 'day', description: 'Day (Eastern)', required: true, autocomplete: true },
          { type: 3, name: 'time', description: 'Start time, Eastern: pick one or type it (9pm, 21:30)', required: true, autocomplete: true },
          { type: 3, name: 'format', description: 'Best of 5 unless you pick another', required: false, choices: [1, 3, 5, 7].map((n) => ({ name: `Best of ${n}`, value: String(n) })) },
          { type: 3, name: 'note', description: 'Maps, modes, anything the other team should know', required: false, max_length: 200 },
        ],
      },
      { type: 1, name: 'list', description: 'Open scrims you can accept' },
      {
        type: 1,
        name: 'cancel',
        description: 'Take your post down or call a scrim off',
        options: [{ type: 3, name: 'scrim', description: 'Which one', required: true, autocomplete: true }],
      },
    ],
  },
  {
    name: '8s',
    description: '8s pick-up games: queue up, or see the leaderboard',
    type: 1,
    dm_permission: false,
    options: [
      { type: 1, name: 'join', description: 'Join the 8s queue' },
      { type: 1, name: 'leave', description: 'Leave the 8s queue' },
      { type: 1, name: 'leaderboard', description: 'Top 8s players by Elo (with win % and W–L)' },
    ],
  },
  {
    name: 'schedule',
    description: "Propose a time for this week's match, playoff rounds 1-2 included (captains); the other team accepts",
    type: 1,
    dm_permission: false,
    options: [
      { type: 3, name: 'day', description: 'Day (Eastern)', required: true, autocomplete: true },
      { type: 3, name: 'time', description: 'Start time, Eastern: pick one or type it (9pm, 21:30)', required: true, autocomplete: true },
      { type: 3, name: 'match', description: 'Which match (not needed inside its matchup channel)', required: false, autocomplete: true },
    ],
  },
  { name: 'noshow', description: "The other team didn't show up: 15 to 60 minutes after the match time (captains)", type: 1, dm_permission: false },
  {
    name: 'reschedule',
    description: 'Ask the other team to move a fixed-time match (captains, 24h before the default time)',
    type: 1,
    dm_permission: false,
    options: [
      { type: 3, name: 'match', description: 'One of your upcoming matches', required: true, autocomplete: true },
      { type: 3, name: 'day', description: 'Day in that league week (pick the match first)', required: true, autocomplete: true },
      { type: 3, name: 'time', description: 'Start time (Eastern)', required: true, choices: RESCHEDULE_TIMES },
    ],
  },
  {
    name: 'preseason',
    description: 'Propose a time for a preseason match (captains); the other captain accepts',
    type: 1,
    dm_permission: false,
    options: [
      { type: 3, name: 'match', description: 'Your preseason match', required: true, autocomplete: true },
      { type: 3, name: 'day', description: 'Day (Eastern)', required: true, autocomplete: true },
      { type: 3, name: 'time', description: 'Start time (Eastern)', required: true, choices: PRESEASON_TIMES },
    ],
  },
  {
    name: 'report',
    description: 'Report the map scores of your match (captains); screenshots optional',
    type: 1,
    dm_permission: false,
    options: [
      { type: 3, name: 'match', description: 'A match that has started and is not confirmed', required: true, autocomplete: true },
      { type: 11, name: 'shot1', description: 'Map 1 screenshot (optional)', required: false },
      { type: 11, name: 'shot2', description: 'Map 2 screenshot', required: false },
      { type: 11, name: 'shot3', description: 'Map 3 screenshot', required: false },
    ],
  },
  {
    name: 'dispute',
    description: 'Open a dispute on a match (captains, within 24 hours)',
    type: 1,
    dm_permission: false,
    options: [
      { type: 3, name: 'match', description: 'The match', required: true, autocomplete: true },
      {
        type: 3,
        name: 'reason',
        description: 'What it is about',
        required: true,
        choices: [
          { name: 'Score', value: 'score' },
          { name: 'Player stats', value: 'stats' },
          { name: 'Conduct', value: 'conduct' },
          { name: 'Cheating', value: 'cheating' },
          { name: 'Eligibility', value: 'eligibility' },
          { name: 'Other', value: 'other' },
        ],
      },
      { type: 11, name: 'evidence', description: 'Screenshot (optional; paste video links in the description)', required: false },
    ],
  },
]
