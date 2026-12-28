/**
 * Scrims (practice matches) in Discord: the posts in #scrims, the private channel two teams get once
 * one accepts, and what's due when. Pure, tested in scrim_messages_test.ts; the I/O is in
 * scrim_flow.ts. Nothing here counts toward the league.
 * Buttons: scrim:post | scrim:accept|cancel|off:<scrimId>
 */
import { escapeMarkdown } from './audit_feed.ts'
import { boldText } from '../discord-sync/plan.ts'
import { perms, PERMISSIONS, type MessagePayload, type PermissionOverwrite } from './discord.ts'
import { HAL_WIN, halEmbed } from './embeds.ts'
import { discordTime } from './match_messages.ts'
import { addDays, LEAGUE_TZ, upcomingDays, zonedDate } from './time.ts'

const MIN = 60_000
const HOUR = 60 * MIN
export const SCRIM_CATEGORY = 'Scrims'
export const FORMATS = [1, 3, 5, 7]
/** How far ahead a scrim can be posted (scrim_post_as checks it too). */
export const DAYS_AHEAD = 14
/** Both teams are reminded this long before the start. */
export const REMIND_BEFORE = 60 * MIN
/** The private channel is deleted this long after the start, or after the scrim was called off. */
export const ROOM_AFTER_START = 6 * HOUR
export const ROOM_AFTER_CANCEL = 1 * HOUR

export interface ScrimTeam {
  id: string
  name: string
  tag: string
  roleId: string | null
}

export interface BotScrim {
  id: string
  status: 'open' | 'set' | 'canceled'
  startsAt: string
  bestOf: number
  note: string | null
  acceptedAt: string | null
  canceledAt: string | null
  canceledTeamId: string | null
  canceledReason: string | null
  /** Null when the team was deleted. */
  team: ScrimTeam | null
  opponent: ScrimTeam | null
  /** Only with 2+ divisions. */
  division: string | null
  postChannelId: string | null
  postMessageId: string | null
  postHash: string | null
  roomChannelId: string | null
  roomToldAt: string | null
  remindedAt: string | null
  cancelToldAt: string | null
}

const NO_PINGS = { parse: [] as ('roles' | 'users' | 'everyone')[] }
const name = (t: ScrimTeam | null) => (t ? `${escapeMarkdown(t.name)} [${escapeMarkdown(t.tag)}]` : 'A team')
const tag = (t: ScrimTeam | null) => t?.tag ?? 'A team'
const when = (s: BotScrim) => `${discordTime(s.startsAt)} (${discordTime(s.startsAt, 'R')})`

/** What Discord should have for a scrim right now. */
export function scrimPlan(s: BotScrim, now: number) {
  const start = Date.parse(s.startsAt)
  const canceled = s.canceledAt ? Date.parse(s.canceledAt) : 0
  const post = s.status !== 'canceled' && now < start
  const makeRoom = s.status === 'set' && !s.roomChannelId && now < start + HOUR
  const keepRoom = s.status === 'canceled' ? now < canceled + ROOM_AFTER_CANCEL : now < start + ROOM_AFTER_START
  return {
    post,
    makeRoom,
    dropRoom: Boolean(s.roomChannelId) && !keepRoom,
    /** Not when they accepted within the last hour or so: the channel's first post just told them. */
    remind:
      s.status === 'set' && Boolean(s.roomChannelId) && !s.remindedAt && now >= start - REMIND_BEFORE && now < start &&
      Date.parse(s.acceptedAt ?? s.startsAt) < start - REMIND_BEFORE - 15 * MIN,
    tellCanceled: s.status === 'canceled' && Boolean(s.roomChannelId) && !s.cancelToldAt && keepRoom,
    /** Nothing left to do, ever. */
    done: !post && !keepRoom && !makeRoom || (s.status === 'canceled' && !s.roomChannelId),
  }
}

/** #scrims: everyone reads, only the bot posts. */
export function scrimsChannelOverwrites(o: { guildId: string; botUserId: string }): PermissionOverwrite[] {
  return [
    { id: o.guildId, type: 0, allow: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.READ_MESSAGE_HISTORY), deny: perms(PERMISSIONS.SEND_MESSAGES) },
    { id: o.botUserId, type: 1, allow: perms(PERMISSIONS.VIEW_CHANNEL, PERMISSIONS.SEND_MESSAGES, PERMISSIONS.READ_MESSAGE_HISTORY, PERMISSIONS.EMBED_LINKS) },
  ]
}

/** The first post in #scrims. */
export function scrimsIntro(siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'Find a scrim',
        url: `${siteUrl}/scrims`,
        description: [
          'Practice matches between league teams. They never count toward standings, stats or XP.',
          'Captains, co-captains and managers: press **Post a scrim** and say when you want to play, or press **Accept** on a post below. The first team to accept gets it.',
          "Both teams then get a private channel to swap the lobby code. Can't make it? Press **Call it off** there.",
          `It's the same list as the [Scrims page](${siteUrl}/scrims). \`/scrim post\` works from any channel.`,
        ].join('\n\n'),
      }),
    ],
    components: [{ type: 1, components: [{ type: 2, style: 1, label: 'Post a scrim', custom_id: 'scrim:post' }] }],
  }
}

/** One scrim in #scrims. */
export function scrimPost(s: BotScrim, siteUrl: string): MessagePayload {
  const taken = s.status === 'set'
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: (taken ? `${tag(s.team)} vs ${tag(s.opponent)}` : `${s.team?.name ?? 'A team'} [${tag(s.team)}] want a scrim`).slice(0, 250),
        url: `${siteUrl}/scrims`,
        ...(taken ? { color: HAL_WIN } : {}),
        description: [
          when(s),
          [`Best of ${s.bestOf}`, s.division ? escapeMarkdown(s.division) : null].filter(Boolean).join(' · '),
          ...(s.note && !taken ? ['', `> ${escapeMarkdown(s.note)}`] : []),
          ...(taken ? ['', `**Taken** by ${name(s.opponent)}`] : []),
        ].join('\n'),
      }),
    ],
    components: taken ? [] : [{ type: 1, components: [{ type: 2, style: 3, label: 'Accept', custom_id: `scrim:accept:${s.id}` }] }],
  }
}

/** "scrim-𝗔𝗟𝗣-vs-𝗕𝗥𝗩", like the match channels. */
export function roomName(s: BotScrim): string {
  const t = (x: ScrimTeam | null) => boldText((x?.tag ?? '').normalize('NFKD').replace(/[^A-Za-z0-9]+/g, '').slice(0, 12) || 'team')
  return `scrim-${t(s.team)}-vs-${t(s.opponent)}`
}

/** First post in the teams' private channel, pinging both rosters (withMentions). */
export function roomIntro(s: BotScrim, siteUrl: string): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: `Scrim set: ${tag(s.team)} vs ${tag(s.opponent)}`.slice(0, 250),
        url: `${siteUrl}/scrims`,
        color: HAL_WIN,
        description: [
          `**${name(s.team)}** vs **${name(s.opponent)}**, best of ${s.bestOf}, ${when(s)}.`,
          ...(s.note ? [`> ${escapeMarkdown(s.note)}`] : []),
          `Agree on maps here and post the lobby code before the start. ${escapeMarkdown(tag(s.team))} hosts unless you agree otherwise.`,
          "It's practice: no result to report, and nothing counts toward the league. League Staff can read this channel, and it's deleted 6 hours after the start.",
        ].join('\n\n'),
      }),
    ],
    components: [{ type: 1, components: [{ type: 2, style: 2, label: 'Call it off', custom_id: `scrim:cancel:${s.id}` }] }],
  }
}

export function roomReminder(s: BotScrim): MessagePayload {
  return {
    allowed_mentions: NO_PINGS,
    embeds: [halEmbed({ title: 'Your scrim starts soon', description: `${when(s)}, best of ${s.bestOf}. Post the lobby code here.` })],
  }
}

export function roomCanceled(s: BotScrim, siteUrl: string): MessagePayload {
  const by = [s.team, s.opponent].find((t) => t && t.id === s.canceledTeamId)
  return {
    allowed_mentions: NO_PINGS,
    embeds: [
      halEmbed({
        title: 'This scrim is off',
        url: `${siteUrl}/scrims`,
        description: [
          s.canceledReason ? escapeMarkdown(s.canceledReason) : `${by ? `**${name(by)}**` : 'The other team'} can't make it.`,
          `Still want to play? [Post a new one](${siteUrl}/scrims) or press **Post a scrim** in #scrims. This channel is deleted in an hour.`,
        ].join('\n\n'),
      }),
    ],
  }
}

/** Are you sure? Only the person who pressed sees it. */
export function confirmCancel(id: string): MessagePayload {
  return {
    embeds: [halEmbed({ title: 'Call this scrim off?', description: 'The other team is told right away. This can\'t be undone, but you can post a new one.' })],
    components: [{ type: 1, components: [{ type: 2, style: 4, label: 'Call it off', custom_id: `scrim:off:${id}` }] }],
  }
}

/** /scrim list. */
export function scrimList(open: BotScrim[], siteUrl: string): MessagePayload {
  const lines = open.slice(0, 15).map((s) => `${discordTime(s.startsAt, 'f')} · **${name(s.team)}** · best of ${s.bestOf}${s.division ? ` · ${escapeMarkdown(s.division)}` : ''}`)
  if (open.length > 15) lines.push(`and ${open.length - 15} more`)
  return {
    embeds: [
      halEmbed({
        title: 'Open scrims',
        url: `${siteUrl}/scrims`,
        description: `${lines.length ? lines.join('\n') : 'Nobody is looking right now. Post one with `/scrim post`.'}\n\nAccept one in #scrims or on the [Scrims page](${siteUrl}/scrims).`,
      }),
    ],
  }
}

export function scrimModal(today: string) {
  const input = (custom_id: string, label: string, style: 1 | 2, max: number, placeholder: string, value?: string) => ({
    type: 1,
    components: [{ type: 4, custom_id, label, style, required: custom_id !== 'note', max_length: max, placeholder, ...(value ? { value } : {}) }],
  })
  return {
    custom_id: 'scrim:post',
    title: 'Post a scrim',
    components: [
      input('day', 'Day', 1, 20, `Today, tomorrow, Friday or ${Number(today.slice(5, 7))}/${Number(today.slice(8))}`, 'Today'),
      input('time', 'Start time (Eastern)', 1, 12, '8pm or 8:30 PM'),
      input('best_of', 'Best of (1, 3, 5 or 7)', 1, 1, '5', '5'),
      input('note', 'Note (optional)', 2, 200, 'Hardpoint and S&D only, looking for a close game'),
    ],
  }
}

const WEEKDAYS = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday']
const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']

/** "today", "tmrw", "fri", "1/9", "Jan 9" or 2027-01-09 → YYYY-MM-DD (Eastern), else null. */
export function parseDayInput(input: string, now: Date, tz: string = LEAGUE_TZ): string | null {
  const s = input.trim().toLowerCase().replace(/[.,]/g, '').replace(/\s+/g, ' ')
  const today = zonedDate(now, tz)
  if (['today', 'tonight', 'tn'].includes(s)) return today
  if (['tomorrow', 'tmrw', 'tmr', 'tomorrow night'].includes(s)) return addDays(today, 1)
  const wd = s.length >= 3 ? WEEKDAYS.findIndex((d) => d.startsWith(s) || (s === 'tues' && d === 'tuesday') || (s === 'thurs' && d === 'thursday')) : -1
  // Today's own weekday means today.
  if (wd >= 0) return addDays(today, (wd - new Date(`${today}T12:00:00Z`).getUTCDay() + 7) % 7)
  const real = (y: number, m: number, d: number) => {
    const t = new Date(Date.UTC(y, m - 1, d))
    return t.getUTCMonth() === m - 1 && t.getUTCDate() === d ? t.toISOString().slice(0, 10) : null
  }
  const iso = s.match(/^(\d{4})-(\d{2})-(\d{2})$/)
  if (iso) return real(Number(iso[1]), Number(iso[2]), Number(iso[3]))
  const num = s.match(/^(\d{1,2})[/-](\d{1,2})$/)
  const word = s.match(/^([a-z]{3,9}) (\d{1,2})(?:st|nd|rd|th)?$/)
  const month = num ? Number(num[1]) : word ? MONTHS.indexOf(word[1]!.slice(0, 3)) + 1 : 0
  const day = Number((num ?? word)?.[2] ?? 0)
  if (month < 1 || month > 12) return null
  const year = Number(today.slice(0, 4))
  const date = real(year, month, day)
  // "1/2" typed in late December is next year.
  return date && date < today ? real(year + 1, month, day) : date
}

/** /scrim post's day list; typing filters it ("today" and "tomorrow" work too). */
export function dayChoices(query: string, now: Date): { name: string; value: string }[] {
  const q = query.trim().toLowerCase()
  return upcomingDays(now, DAYS_AHEAD)
    .map((d, i) => ({ name: i === 0 ? `Today (${d.label})` : i === 1 ? `Tomorrow (${d.label})` : d.label, value: d.date }))
    .filter((c) => !q || c.name.toLowerCase().includes(q) || c.value === parseDayInput(q, now))
}
