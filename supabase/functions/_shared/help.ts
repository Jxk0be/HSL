/**
 * What each Discord channel is for and which bot commands work there. Used by /help (personal,
 * ephemeral) and by the pinned channel guides the bot posts and keeps up to date. Pure: no I/O.
 *
 * Keep the wording in step with rules/rulebook.md (section numbers are quoted) and with the
 * command list in commands.ts.
 */
import type { Embed } from './discord.ts'
import { halEmbed } from './embeds.ts'

/** Channels the bot knows about. "team" is any private team channel. */
export type ChannelKind = 'team' | 'lfg' | 'results' | 'disputes' | 'achievements' | 'announcements' | 'admin' | 'other'

/** Channels that get a pinned guide (announcements stays clean; "other" has no fixed channel). */
export const GUIDE_KINDS = ['team', 'lfg', 'results', 'disputes', 'achievements', 'admin'] as const satisfies readonly ChannelKind[]

export interface Viewer {
  /** Has a HSL account linked to this Discord user. */
  linked: boolean
  /** Captain or co-captain of the team whose channel this is. */
  captain: boolean
  teamName?: string | null
}

type Field = NonNullable<Embed['fields']>[number]

const ANYWHERE: Field = {
  name: 'Anywhere',
  value: '`/help` what works here · `/stats` a player\'s stats · `/standings` the table · `/team` a team\'s record and roster · `/next` a team\'s next match · `/bracket` the playoffs · `/compare` two players side by side · `/link` your HSL profile · `/ping` is the bot up?',
}

const CAPTAIN_COMMANDS =
  '`/report` after the match: pick it, enter each map and its score (best of 5: Hardpoint, S&D, Hijack, Hardpoint, S&D). After a map veto, just enter the scores. Screenshots are optional (one per map). Casters record player stats (9.6).\n' +
  "`/schedule` set the time for this week's match: run it in the matchup channel (it opens Monday 12 AM ET) and pick a day and time; the other captain accepts. Agree by Wednesday 5 PM ET, or Staff set it. Times are 5+ hours away, 2+ hours from other league matches, and start by Sunday 7 PM ET.\n" +
  '`/dispute` within 24 hours of the match, with evidence. Opens a private thread with both captains and the admins (10.2–10.3).\n' +
  '`/preseason` propose a time for a preseason match (in your shared PRESEASON channel); the other captain accepts.'

function rulesLine(siteUrl: string) {
  return `[Full rulebook](${siteUrl}/rules) · [Video guides](${siteUrl}/guides) · [Schedule](${siteUrl}/matches) · [Standings](${siteUrl}/standings)`
}

function guideParts(kind: ChannelKind, siteUrl: string): { title: string; description: string; fields: Field[] } {
  switch (kind) {
    case 'team':
      return {
        title: 'Your team channel',
        description:
          'Private to your roster, league admins and the bot. Match reminders and forfeit notices land here. Match times are set in each week\'s matchup channel.',
        fields: [
          {
            name: 'Match day',
            value:
              'Reminders 24h and 1h before each match (7.1).\n' +
              'Regular season: check-in opens in the matchup channel as soon as the match has a time. Every player presses **Check in** for themselves, at least 4 per team, and only they can play. It closes when the match starts.\n' +
              'Preseason: from 15 minutes before, the captain or co-captain presses **Check in** and picks exactly 4 players.\n' +
              'Map veto, if the season has one. Regular season: it opens in the matchup channel as soon as the match has a time. Finish it 8 hours before the match, or the team that used more turn time loses its turns and the other captain chooses the rest. Preseason: it starts once both teams are checked in.\n' +
              'Preseason: 15 minutes late loses map 1; 30 minutes late loses the series (7.3).\n' +
              'Playoffs: TBD (5.8).',
          },
          { name: 'Captains and co-captains', value: CAPTAIN_COMMANDS },
          {
            name: 'Other team missing?',
            value: "Regular season: 15 to 60 minutes after the match time, a captain with 4 players checked in can use `/noshow`. The other team forfeits the series right away; Staff can overturn it.",
          },
          {
            name: 'Roster',
            value: `Invites, removals and team settings are on [My team](${siteUrl}/my-team). No limit on adds and drops until rosters lock (3.10).`,
          },
          {
            name: 'Scrims',
            value: `Want to practice? Captains: \`/scrim post\` with a day and time, or accept one in #scrims or on the [Scrims page](${siteUrl}/scrims). Both teams get a private channel. Scrims never count toward the league.`,
          },
          ANYWHERE,
        ],
      }
    case 'lfg':
      return {
        title: 'Looking for a team',
        description: `Free agent posts. Every post here is also on the [Free agents page](${siteUrl}/free-agents).`,
        fields: [
          {
            name: 'Free agents',
            value:
              'Press **Post as free agent** below to post or edit yours (role, availability, a short note), ' +
              'and **Remove my post** when you join a team or stop looking. `/lfg post` and `/lfg remove` do the same from any channel.\n' +
              'You need a finished HSL profile and a rank from Gold to Iridescent first: `/link`.',
          },
          {
            name: 'Captains',
            value: 'Press **Invite to team** on a post. The player gets a DM and accepts on the site. Invites last 7 days (3.6).',
          },
          ANYWHERE,
        ],
      }
    case 'results':
      return {
        title: 'Results',
        description: 'Confirmed results are posted here by the bot. Read-only.',
        fields: [
          {
            name: 'How results get here',
            value:
              'Both captains report with `/report` in their team channel or on the site. A result is confirmed once both reports agree (9.2).\n' +
              "If one captain hasn't reported 24 hours after the match, the other report stands (9.4).",
          },
          { name: 'Something wrong?', value: 'Captains: `/dispute` in your team channel within 24 hours of the match (10.2).' },
          ANYWHERE,
        ],
      }
    case 'disputes':
      return {
        title: 'Disputes',
        description: 'Each dispute gets its own private thread here with both captains and the admins. Nobody else can see it.',
        fields: [
          {
            name: 'Opening one',
            value:
              'Captains: `/dispute` in your team channel, within 24 hours of the match, with evidence (screenshots, clips or recordings). ' +
              "Pick the match, the reason, and attach a screenshot; paste video links in the description (10.1–10.2).",
          },
          {
            name: 'After that',
            value: 'Talk it through in the thread. Admins may ask for VODs or POVs, and decide on the site. Admin decisions are final (10.4–10.5).',
          },
          ANYWHERE,
        ],
      }
    case 'achievements':
      return {
        title: 'Achievements',
        description: 'The rarest unlocks in the league, posted here by the bot. Read-only.',
        fields: [
          { name: 'What gets posted', value: 'Every **Epic** and **Legendary** achievement, and every 10th level. No pings.' },
          {
            name: 'How to get one',
            value:
              'League matches, 8s, casting and entering stats all give XP and count toward achievements. Nothing to claim: they unlock by themselves a few minutes after a result or stat sheet counts.\n' +
              "Open your player page on the site and press **View all** to see every challenge, how close you are, and to pin up to 5 on your profile.",
          },
          ANYWHERE,
        ],
      }
    case 'admin':
      return {
        title: 'Staff channel',
        description: 'Bot alerts for league staff.',
        fields: [
          {
            name: 'Where to act',
            value: `Mismatches, disputes, rosters and results are handled on the [admin panel](${siteUrl}/admin), so every decision is in the public audit log.`,
          },
          {
            name: 'Match times',
            value: `[Admin → Scheduling](${siteUrl}/admin/scheduling) lists every match time, proposal and reschedule request. Set a time (it shows the open slots), give teams more time to agree or record a forfeit there (a reason is required); the bot posts the decision in the matchup channel and both team channels.`,
          },
          {
            name: 'No-shows',
            value: 'Captains report these themselves, and each one is posted here. Wrong? Press **Overturn the no-show** on the match page (a reason is required).',
          },
          {
            name: 'Recusal',
            value: 'Never act on a match or team you are rostered on. Another admin handles it; the database enforces this (13.3–13.4).',
          },
          ANYWHERE,
        ],
      }
    case 'announcements':
    case 'other':
      return {
        title: 'Hell Sent League bot',
        description: 'Commands by channel:',
        fields: [
          { name: 'Your team channel (captains)', value: '`/report` · `/dispute`' },
          { name: 'Matchup channels', value: '**Check in** button (every player) · Captains: `/schedule` propose a time · `/noshow` the other team is missing · **Accept** / **Decline** buttons' },
          { name: '#free-agents', value: '**Post as free agent** button or `/lfg post` · `/lfg remove` · **Invite to team** button (captains)' },
          { name: '#scrims', value: '**Post a scrim** and **Accept** buttons (captains), or `/scrim post` · `/scrim list` · `/scrim cancel`' },
          ANYWHERE,
        ],
      }
  }
}

/** The pinned guide for a channel (the same for everyone who reads it). */
export function guideEmbed(kind: ChannelKind, siteUrl: string): Embed {
  const g = guideParts(kind, siteUrl)
  return halEmbed({
    title: g.title,
    description: `${g.description}\n\n${rulesLine(siteUrl)}`,
    fields: g.fields,
  })
}

/**
 * Buttons under a pinned guide. #free-agents is read-only (nobody can type there, so nobody can
 * run a slash command there), so its guide carries the buttons that open the post form.
 */
export function guideComponents(kind: ChannelKind): Record<string, unknown>[] {
  if (kind !== 'lfg') return []
  return [
    {
      type: 1,
      components: [
        { type: 2, style: 1, label: 'Post as free agent', custom_id: 'lfg:post' },
        { type: 2, style: 2, label: 'Remove my post', custom_id: 'lfg:remove' },
      ],
    },
  ]
}

/** /help: the channel's guide plus a line about the viewer (linked? captain here?). */
export function helpEmbeds(kind: ChannelKind, viewer: Viewer, siteUrl: string): Embed[] {
  const notes: string[] = []
  if (!viewer.linked) {
    notes.push(`You're not on HSL yet. [Log in with Discord](${siteUrl}/login) to create your player profile; your roles update automatically.`)
  } else if (kind === 'team') {
    notes.push(
      viewer.captain
        ? `You're a captain${viewer.teamName ? ` of ${viewer.teamName}` : ''}, so the captain commands are yours.`
        : 'Only your captain and co-captain can schedule, report or dispute. Check in for your matches yourself.',
    )
  }
  const guide = guideEmbed(kind, siteUrl)
  if (notes.length) guide.description = `${notes.join('\n')}\n\n${guide.description}`
  return [guide]
}
