/**
 * Availability poll buttons and selects (_shared/availability_messages.ts). Saving goes through
 * save_availability_as, a suggested time through match_propose_time_as, the same as /schedule.
 */
import { loadPoll, syncPoll } from '../_shared/availability_flow.ts'
import { dayMessage } from '../_shared/availability_messages.ts'
import { noticeEmbed } from '../_shared/embeds.ts'
import { ephemeral, type Handler } from '../_shared/interactions.ts'
import { postTimeProposal } from '../_shared/matchup_flow.ts'
import { adminClient } from '../_shared/supabase.ts'
import { formatLeague } from '../_shared/time.ts'

const fail = (text: string) => ({ embeds: [noticeEmbed(text, 'error')], components: [] })
const readable = (error: { code?: string; message: string }) =>
  ['P0001', '42501', 'P0002'].includes(error.code ?? '') ? error.message : 'That didn’t go through. Try again, or use the match page.'

export const availabilityComponent: Handler = {
  run({ interaction, profile, deps, action, id }) {
    const m = /^([0-9a-f-]{36}):([\d-]{8,12})$/.exec(id ?? '')
    if (!m) return ephemeral('Unknown poll button.', 'error')
    const [, matchId, what] = m as unknown as [string, string, string]
    if (!profile) return ephemeral('Link your account on the site first.', 'error')

    if (action === 'propose') {
      return {
        kind: 'deferred',
        ephemeral: true,
        newMessage: true,
        async work() {
          const db = adminClient()
          const at = new Date(Number(what) * 1000).toISOString()
          const { data: proposalId, error } = await db.rpc('match_propose_time_as', { p_actor: profile.id, p_match_id: matchId, p_at: at })
          if (error) return fail(readable(error))
          // If this fails, the scheduler posts it from the outbox.
          await postTimeProposal(db, String(proposalId), deps.siteUrl).catch((err) => console.error('post time proposal failed', err))
          return { embeds: [noticeEmbed(`Proposed **${formatLeague(at)}**. The other team's captain can accept it in this channel or on the match page.`, 'success')] }
        },
      }
    }
    if (action !== 'day' && action !== 'go' && action !== 'hours') return ephemeral('Unknown poll button.', 'error')
    return {
      kind: 'deferred',
      ephemeral: true,
      // The post's buttons open a private reply; inside it everything edits that reply.
      newMessage: action === 'day',
      async work() {
        const db = adminClient()
        if (action === 'hours') {
          const slots = (interaction.data?.values ?? []).map((v) => new Date(Number(v) * 1000).toISOString())
          const { error } = await db.rpc('save_availability_as', { p_actor: profile.id, p_match_id: matchId, p_slots: slots, p_day: what })
          if (error) return fail(readable(error))
        }
        const s = await loadPoll(db, matchId)
        if (!s?.open) {
          await syncPoll(db, matchId, deps.siteUrl).catch((err) => console.error('poll post failed', err))
          return fail('This poll is closed.')
        }
        if (!s.people.some((p) => p.id === profile.id)) return fail('Only players on the two teams can answer this poll.')
        return dayMessage(matchId, s, profile.id, what, action === 'hours')
      },
    }
  },
}
