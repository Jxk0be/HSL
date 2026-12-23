/**
 * No-show reports: /noshow and the button in the matchup channel ("noshow:ask:<matchId>") show a private
 * confirmation, whose button ("noshow:yes:<matchId>") sends it. report_no_show_as checks everything again
 * (captaincy, the time, 4 players checked in, no scores), the same rules as the match page.
 */
import { noticeEmbed } from '../_shared/embeds.ts'
import type { MessagePayload } from '../_shared/discord.ts'
import { ephemeral, type Handler, type Reply } from '../_shared/interactions.ts'
import { loadMuMatch } from '../_shared/matchup_flow.ts'
import { noShowConfirm } from '../_shared/no_show_messages.ts'
import { adminClient } from '../_shared/supabase.ts'

const notice = (text: string, tone: 'success' | 'error'): MessagePayload => ({ embeds: [noticeEmbed(text, tone)], components: [] })
const NOT_CAPTAIN = 'Only a captain, co-captain or manager of one of the two teams can report a no-show.'

/** `matchId` null = the match the caller captains that started within the last hour. */
function ask(profileId: string, matchId: string | null): Reply {
  return {
    kind: 'deferred',
    ephemeral: true,
    newMessage: true,
    async work() {
      const db = adminClient()
      const { data, error } = await db.rpc('no_show_check', { p_actor: profileId, p_match_id: matchId })
      if (error) throw error
      const c = data as { match_id: string; team_id: string; problem: string | null } | null
      if (!c) return notice(matchId ? NOT_CAPTAIN : 'You don’t captain a match that started in the last hour. After that, ask Staff.', 'error')
      if (c.problem) return notice(c.problem, 'error')
      const m = await loadMuMatch(db, c.match_id)
      if (!m) return notice('That match no longer exists.', 'error')
      const [reporter, absent] = m.home.id === c.team_id ? [m.home, m.away] : [m.away, m.home]
      return noShowConfirm(m, reporter, absent)
    },
  }
}

export const noShowCommand: Handler = {
  run: ({ profile }) => (profile ? ask(profile.id, null) : ephemeral('Link your account on the site first.', 'error')),
}

export const noShowButton: Handler = {
  run({ profile, action, id }) {
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    if (!id || !/^[0-9a-f-]{36}$/.test(id)) return ephemeral('Unknown no-show button.', 'error')
    if (action === 'ask') return ask(profile.id, id)
    if (action !== 'yes') return ephemeral('Unknown no-show button.', 'error')
    return {
      kind: 'deferred',
      async work() {
        // The database tells both teams and Staff (discord-sync no_show_changed).
        const { error } = await adminClient().rpc('report_no_show_as', { p_actor: profile.id, p_match_id: id, p_source: 'discord' })
        if (!error) return notice('Reported. Your team wins by forfeit; both teams and Staff are being told.', 'success')
        const readable = ['P0001', '42501', 'P0002'].includes(error.code ?? '')
        return notice(readable ? error.message : 'That didn’t go through. Try again, or use the match page.', 'error')
      },
    }
  },
}
