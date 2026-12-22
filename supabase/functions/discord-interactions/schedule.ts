/**
 * Team-scheduled matches (rule 6): /schedule day:<autocomplete> time:<autocomplete> [match:<autocomplete>]
 * and the Accept/Decline buttons on a proposed time ("mtime:accept|decline:<proposalId>").
 * Playoff rounds 1 and 2 too (rule 6.8): a match keeps its default time until the other team accepts another one.
 * Inside a matchup channel the match is that channel's; elsewhere the captain picks it. Every rule
 * lives in match_propose_time_as / match_respond_time_as, the same functions the site uses.
 */
import { ephemeral, type Handler } from '../_shared/interactions.ts'
import { noticeEmbed } from '../_shared/embeds.ts'
import { adminClient } from '../_shared/supabase.ts'
import { loadTimeProposal, postTimeProposal } from '../_shared/matchup_flow.ts'
import { parseTimeInput, scheduleDays, timeChoices, timeProposalMessage } from '../_shared/matchup_messages.ts'
import { formatLeague, LEAGUE_TZ, zonedDate, zonedTime, zonedToUtc } from '../_shared/time.ts'

interface Schedulable {
  match_id: string
  week: number
  stage: string
  play_by: string
  scheduled_at: string
  time_tbd: boolean
  opponent_tag: string
  opponent_name: string
  discord_match_channel_id: string | null
  /** Set = the teams agree by then, and nothing after play_by. */
  schedule_by: string | null
  time_set_by_staff: boolean
}

/** No time after play_by: the playoffs, and matches with a schedule_by. */
const hardLimit = (m: Schedulable) => m.stage === 'playoff' || Boolean(m.schedule_by)

const readable = (error: { code?: string; message: string }, fallback: string) =>
  error.code === 'P0001' || error.code === '42501' || error.code === 'P0002' ? error.message : fallback

// deno-lint-ignore no-explicit-any
const option = (options: any[] | undefined, name: string): string | undefined => options?.find((o) => o.name === name)?.value

async function schedulable(profileId: string): Promise<Schedulable[]> {
  const { data } = await adminClient().rpc('schedulable_matches_for', { p_actor: profileId })
  return (data ?? []) as Schedulable[]
}

/** The picked match, else the one whose matchup channel this is, else the only one. */
function pickMatch(matches: Schedulable[], picked: string | undefined, channelId: string | undefined): Schedulable | null {
  if (picked) return matches.find((m) => m.match_id === picked) ?? null
  const here = matches.find((m) => m.discord_match_channel_id && m.discord_match_channel_id === channelId)
  if (here) return here
  return matches.length === 1 ? matches[0]! : null
}

const label = (m: Schedulable) =>
  `${m.stage === 'playoff' ? 'Playoffs' : `Week ${m.week}`} vs ${m.opponent_tag} · ${m.time_tbd ? `no time yet, ${m.schedule_by ? 'agree ' : ''}by ${formatLeague(m.schedule_by ?? m.play_by)}` : `set ${m.time_set_by_staff && m.schedule_by ? 'by Staff ' : ''}for ${formatLeague(m.scheduled_at)}`}`.slice(0, 100)

export const scheduleAutocomplete: Handler = {
  async run({ interaction, profile }) {
    if (!profile) return { kind: 'autocomplete', choices: [] }
    const options = interaction.data?.options
    const focused = options?.find((o) => o.focused)
    const typed = String(focused?.value ?? '')

    const matches = await schedulable(profile.id)
    if (focused?.name === 'time') {
      // On the last day only times up to the limit are offered (the database refuses later ones anyway).
      const m = pickMatch(matches, option(options, 'match'), interaction.channel_id)
      const lastDay = m && hardLimit(m) && zonedDate(m.play_by, LEAGUE_TZ) === option(options, 'day')
      return { kind: 'autocomplete', choices: timeChoices(typed, lastDay ? zonedTime(m.play_by, LEAGUE_TZ) : null) }
    }
    if (focused?.name === 'day') {
      const m = pickMatch(matches, option(options, 'match'), interaction.channel_id) ?? matches[0]
      if (!m) return { kind: 'autocomplete', choices: [] }
      return { kind: 'autocomplete', choices: scheduleDays(m.play_by, new Date(), LEAGUE_TZ, hardLimit(m)).map((d) => ({ name: d.label, value: d.date })) }
    }

    const q = typed.toLowerCase()
    return {
      kind: 'autocomplete',
      choices: matches.map((m) => ({ name: label(m), value: m.match_id })).filter((c) => !q || c.name.toLowerCase().includes(q)),
    }
  },
}

export const scheduleCommand: Handler = {
  run({ interaction, profile, deps }) {
    const options = interaction.data?.options
    const day = option(options, 'day') ?? ''
    const time = parseTimeInput(option(options, 'time') ?? '')
    const picked = option(options, 'match')
    return {
      kind: 'deferred',
      ephemeral: true,
      async work() {
        if (!profile) return { embeds: [noticeEmbed('Link your account on the site first.', 'error')] }
        if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { embeds: [noticeEmbed('Pick a day from the list.', 'error')] }
        if (!time) return { embeds: [noticeEmbed('Pick a time from the list, or type one like `9pm` or `21:30` (Eastern).', 'error')] }
        const matches = await schedulable(profile.id)
        if (!matches.length) {
          return { embeds: [noticeEmbed("You don't have a match that needs a time. Only captains and co-captains can schedule, and only this week's matches. In the playoffs that means rounds 1 and 2, for times up to 6 PM ET on the playoff day.", 'error')] }
        }
        const m = pickMatch(matches, picked, interaction.channel_id)
        if (!m) return { embeds: [noticeEmbed('Which match? Run `/schedule` in its matchup channel, or pick it in the `match` option.', 'error')] }

        const db = adminClient()
        const proposed = zonedToUtc(day, time, LEAGUE_TZ)
        const { data: proposalId, error } = await db.rpc('match_propose_time_as', {
          p_actor: profile.id,
          p_match_id: m.match_id,
          p_at: proposed.toISOString(),
        })
        if (error) return { embeds: [noticeEmbed(readable(error, 'Could not propose that time.'), 'error')] }
        try {
          await postTimeProposal(db, String(proposalId), deps.siteUrl)
        } catch (err) {
          console.error('post time proposal failed', err) // the scheduler posts it from the outbox
        }
        return {
          embeds: [
            noticeEmbed(
              `Proposed **${formatLeague(proposed.toISOString())}** for your match vs ${m.opponent_name}. ${m.opponent_tag}'s captain or co-captain can accept it in the matchup channel or on the match page.`,
              'success',
            ),
          ],
        }
      },
    }
  },
}

export const scheduleButton: Handler = {
  async run({ profile, deps, action, id }) {
    if (!profile || !id || (action !== 'accept' && action !== 'decline')) return ephemeral('Unknown action.', 'error')
    const db = adminClient()
    const { error } = await db.rpc('match_respond_time_as', { p_actor: profile.id, p_proposal_id: id, p_accept: action === 'accept' })
    if (error) return ephemeral(readable(error, 'Could not answer.'), 'error')
    // Redraw this post now; the scheduler announces the outcome once (finishTimeProposal via the outbox).
    const p = await loadTimeProposal(db, id)
    if (!p) return ephemeral('Answered.', 'success')
    return { kind: 'update', payload: timeProposalMessage(p.view, deps.siteUrl, p.match.id) }
  },
}
