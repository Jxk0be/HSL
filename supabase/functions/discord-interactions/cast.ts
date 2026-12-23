/**
 * #caster-claims buttons ("cast:claim|drop:<matchId>", _shared/caster_messages.ts). claim_broadcast_as
 * holds the rules, the same as the site's caster section, and queues the redraw and the teams' post.
 */
import { noticeEmbed } from '../_shared/embeds.ts'
import { ephemeral, type Handler } from '../_shared/interactions.ts'
import { adminClient } from '../_shared/supabase.ts'

export const castButton: Handler = {
  run({ profile, deps, action, id }) {
    if (!id || (action !== 'claim' && action !== 'drop')) return ephemeral('Unknown caster button.', 'error')
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    return {
      kind: 'deferred',
      ephemeral: true,
      newMessage: true,
      async work() {
        const { error } = await adminClient().rpc('claim_broadcast_as', { p_actor: profile.id, p_match_id: id, p_claim: action === 'claim' })
        if (error) {
          const readable = ['P0001', '42501', 'P0002'].includes(error.code)
          return { embeds: [noticeEmbed(readable ? error.message : 'That didn’t go through. Try again, or use the caster section on the site.', 'error')] }
        }
        const text = action === 'claim'
          ? `The match is yours, and it's in your [caster section](${deps.siteUrl}/caster). Both teams are told in their match channel to post the lobby code there 10 minutes before the start.`
          : 'You dropped the match, so another caster can claim it.'
        return { embeds: [noticeEmbed(text, 'success')] }
      },
    }
  },
}
