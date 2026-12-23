/** What the bot posts in the videos, built by its own code so the wording is always today's. */
import { checkinPost, checkinReminder as reminder, checkinReply as reply } from '../../supabase/functions/_shared/checkin_messages.ts'
import { COMMANDS } from '../../supabase/functions/_shared/commands.ts'
import { disputeOpeningMessage, disputeResolvedMessage, disputeThreadName } from '../../supabase/functions/_shared/dispute_messages.ts'
import { halEmbed, noticeEmbed } from '../../supabase/functions/_shared/embeds.ts'
import { guideComponents, guideEmbed } from '../../supabase/functions/_shared/help.ts'
import { inviteClosedDm, inviteDm } from '../../supabase/functions/_shared/invite_messages.ts'
import { lfgPostMessage } from '../../supabase/functions/_shared/lfg_messages.ts'
import { resultMessage } from '../../supabase/functions/_shared/match_messages.ts'
import { deadlineReminder, matchupIntro, timeProposalMessage, timeSetNotice } from '../../supabase/functions/_shared/matchup_messages.ts'
import { noShowConfirm as confirm, noShowNotice as noShow, noShowPrompt as prompt } from '../../supabase/functions/_shared/no_show_messages.ts'
import { turnPing, vetoMessage } from '../../supabase/functions/_shared/veto_messages.ts'
import { AGREED, AWAY, checkinPeople, HOME, id, MATCH, nameOf, PLAY_BY, S, SCHEDULE_BY, SITE } from './backend.mjs'

/** boldText() in discord-sync/plan.ts (that file needs Deno, so it can't be loaded here). */
const bold = (s) => Array.from(s, (ch) => (/[A-Z]/.test(ch) ? String.fromCodePoint(0x1d5d4 + ch.charCodeAt(0) - 65) : /[a-z]/.test(ch) ? String.fromCodePoint(0x1d5ee + ch.charCodeAt(0) - 97) : ch)).join('')
export const ROOM = `W1-${bold('GRV')}-vs-${bold('CLD')}`
export const TEAM = `【${bold('GRV')}】${bold('Grave-Shift')}`

const team = (t) => ({ id: t.id, name: t.name, tag: t.tag })
const home = team(HOME)
const away = team(AWAY)
const match = () => ({ id: MATCH, week: 1, stage: 'regular', playBy: PLAY_BY, scheduleBy: SCHEDULE_BY, bestOf: 5, scheduledAt: S.at ?? AGREED, home, away })

/** A command's own description, as Discord shows it. */
export const describe = (name) => COMMANDS.find((c) => c.name === name).description
export const notice = (text, tone) => ({ embeds: [noticeEmbed(text, tone)] })

export const intro = () => matchupIntro(match(), SITE)
export const agreeReminder = () => deadlineReminder(match(), 'day_of', SITE)
export const proposal = (status) =>
  timeProposalMessage({ id: 'p', proposer: home, other: away, proposedAt: AGREED, status, responder: status === 'accepted' ? 'Sable' : null, currentAt: null, scheduleBy: SCHEDULE_BY }, SITE, MATCH)
export const timeSet = () => timeSetNotice({ home, away, at: AGREED, matchId: MATCH, moved: false, scheduleBy: SCHEDULE_BY }, SITE)

const checkins = () => ({ key: 1, open: true, status: S.status, people: checkinPeople() })
export const checkin = () => checkinPost(match(), checkins(), SITE)
export const checkinReply = (checkedIn, count) => notice(reply({ checked_in: checkedIn, count }), checkedIn ? 'success' : undefined)
export const checkinReminder = () => reminder(match(), HOME.id, checkins(), new Map(checkinPeople().map((p) => [p.id, p.discord_username])), 1, SITE, S.t)

const botVeto = () => {
  const v = S.veto
  return {
    matchId: MATCH, home: { ...home, captainDiscordIds: ['Marrow'], channelId: null }, away: { ...away, captainDiscordIds: ['Sable'], channelId: null }, seconds: v.seconds, turns: v.steps, pool: v.pool,
    chooserTeamId: v.chooser_team_id, coinFlip: v.coin_flip, teamAId: v.team_a_id, status: v.status, position: v.position, endsAt: v.step_ends_at, paused: false,
    early: { cutoffAt: v.cutoff_at, randomAt: v.random_at, homeSeconds: v.home_seconds, awaySeconds: v.away_seconds, turnStartedAt: v.turn_started_at, controlTeamId: null },
    lineup: v.lineup, played: v.played, startedAt: v.started_at, version: v.version,
  }
}
export const veto = () => vetoMessage(botVeto(), SITE, S.t)
export const vetoPing = () => turnPing(botVeto(), SITE)

/** The /report form after a veto (discord-interactions/report.ts). */
export const reportModal = () => ({
  title: 'Report GRV vs CLD',
  fields: S.veto.lineup.map((l) => ({ id: `map${l.number}`, label: `${l.number}. ${l.map} (${l.mode.replace('&', '&amp;')}): GRV-CLD`, req: l.number <= 3, ph: l.number <= 3 ? 'The score, e.g. 250-187' : 'Only if the series went this far' })),
})
/** Its reply (same file). */
export const reported = () => ({
  embeds: [
    halEmbed({
      title: 'GRV 3 – 0 CLD: report submitted',
      description: ['Series winner: **GRV 3–0**', '', 'Map 1 · Hardpoint · Sentry: **250-187**', 'Map 2 · Search & Destroy · Lotus: **6-3**', 'Map 3 · Hijack · Munition: **300-214**', '', '2 screenshots attached.', "Waiting for your opponent. If they haven't reported 24 hours after the match time, yours stands."].join('\n'),
    }),
  ],
  components: [{ type: 1, components: [{ type: 2, style: 5, label: 'View match' }] }],
})
const MODE = ['Hardpoint', 'Search & Destroy', 'Hijack']
export const result = (maps) =>
  resultMessage({ ...match(), status: 'confirmed', homeSeries: 3, awaySeries: 0, winnerTeamId: HOME.id, forfeitTeamId: null, division: 'Genesis' }, maps.map((m, i) => ({ number: i + 1, mode: MODE[i], map: m.map, homeScore: m.h, awayScore: m.a })), null, SITE)

const missing = { reporter: home, absent: away, forfeits: 1, by: 'Marrow' }
export const noShowPrompt = () => prompt(match(), SITE)
export const noShowConfirm = () => confirm(match(), home, away)
export const noShowNotice = () => noShow(match(), missing, null, SITE)

const DISPUTE = 'd41f0b7a-0000-4000-8000-000000000860'
export const THREAD = disputeThreadName(DISPUTE, 'GRV', 'CLD')
export const disputeOpened = () =>
  disputeOpeningMessage(
    {
      disputeId: DISPUTE, matchId: MATCH, week: 1, homeName: HOME.name, awayName: AWAY.name, openedByTeam: HOME.name, category: 'conduct',
      reason: 'Map 2, around 9:40 PM: a player who wasn’t checked in joined.', evidence: [{ url: 'https://youtu.be/clip', note: null, image: false }], captainIds: ['Marrow', 'Sable'], adminIds: ['Staff'],
    },
    SITE,
  )
export const disputeResolved = () => disputeResolvedMessage('Map 2 goes to Grave Shift.', SITE, MATCH)

const INVITE = { id: id(820), team: home, captain: 'Marrow', player: 'Kestrel', role: 'starter', expiresAt: '2027-01-12T01:00:00Z' }
export const invite = () => inviteDm(INVITE, SITE)
export const inviteAccepted = () => inviteClosedDm(INVITE, 'accepted', SITE)
export const lfgGuide = () => ({ embeds: [guideEmbed('lfg', SITE)], components: guideComponents('lfg') })
export const lfgPost = () =>
  lfgPostMessage({ userId: id(3), discordId: nameOf(3), activisionId: 'Kestrel#3308816', discordUsername: nameOf(3), platform: 'pc', role: 'Flex', availability: 'Weeknights after 8 PM ET', note: 'Calm comms, happy on any map.', division: 'Genesis' }, SITE)
