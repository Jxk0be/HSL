/**
 * Map veto buttons ("veto:act:<matchId>:<turn>-<choice>", _shared/veto_messages.ts). The database
 * (veto_act_as) checks captaincy, whose turn it is and that the button belongs to this turn.
 */
import { noticeEmbed } from '../_shared/embeds.ts'
import { ephemeral, type Handler } from '../_shared/interactions.ts'
import { adminClient } from '../_shared/supabase.ts'
import { syncVeto } from '../_shared/veto_flow.ts'

export const vetoButton: Handler = {
  run({ profile, deps, action, id }) {
    const m = /^([0-9a-f-]{36}):(\d{1,2})-([0-9a-f-]{1,36}|[AB12])$/.exec(id ?? '')
    if (action !== 'act' || !m) return ephemeral('Unknown veto button.', 'error')
    const [, matchId, position, choice] = m as unknown as [string, string, string, string]
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    return {
      kind: 'deferred',
      ephemeral: true,
      newMessage: true,
      async work() {
        const db = adminClient()
        const { error } = await db.rpc('veto_act_as', { p_actor: profile.id, p_match_id: matchId, p_position: Number(position), p_choice: choice })
        // Also after a refusal: an old button means the post is behind.
        await syncVeto(db, matchId, deps.siteUrl).catch((err) => console.error('veto post failed', err))
        if (!error) return { embeds: [noticeEmbed('Saved.', 'success')] }
        const readable = error.code === 'P0001' || error.code === '42501'
        return { embeds: [noticeEmbed(readable ? error.message : 'That didn’t go through. Try again, or use the match page.', 'error')] }
      },
    }
  },
}
