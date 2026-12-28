import { ephemeral, type Registry } from '../_shared/interactions.ts'
import { halEmbed } from '../_shared/embeds.ts'
import { checkinHandler } from './checkin.ts'
import { lfgButton, lfgCommand, lfgModalHandler } from './lfg.ts'
import { availabilityComponent } from './availability.ts'
import { vetoButton } from './veto.ts'
import { castButton } from './cast.ts'
import { noShowButton, noShowCommand } from './noshow.ts'
import { recruitButton } from './recruit.ts'
import { scrimAutocomplete, scrimButton, scrimCommand, scrimModalHandler } from './scrim.ts'
import { rescheduleAutocomplete, rescheduleButton, rescheduleCommand } from './reschedule.ts'
import { reportAutocomplete, reportCommand, reportModal } from './report.ts'
import { disputeAutocomplete, disputeCommand, disputeModal } from './dispute.ts'
import { helpCommand } from './help.ts'
import { esubButton } from './esub.ts'
import { inviteButton } from './invite.ts'
import { subsButton } from './subs.ts'
import { eightsButton, eightsCommand } from './eights.ts'
import { preseasonAutocomplete, preseasonButton, preseasonCommand } from './preseason.ts'
import { scheduleAutocomplete, scheduleButton, scheduleCommand } from './schedule.ts'
import { standingsCommand, statsCommand } from './stats.ts'
import { bracketCommand, compareCommand, nextCommand, teamAutocomplete, teamCommand } from './league.ts'

/**
 * Command, component, modal and autocomplete handlers. Later steps register more here:
 * commands by name, components/modals by the "feature" part of custom_id ("feature:action:id").
 */
export const registry: Registry = {
  commands: {
    ping: {
      public: true,
      run: () => ephemeral('HSL bot online.', 'success'),
    },
    link: {
      public: true,
      async run({ user, deps }) {
        const profile = await deps.getProfileByDiscordId(user.id)
        if (!profile) {
          return ephemeral(
            `You're not on HSL yet. [Log in with Discord](${deps.siteUrl}/login) to create your player profile.`,
          )
        }
        return {
          kind: 'message',
          ephemeral: true,
          payload: {
            embeds: [
              halEmbed({
                title: profile.activisionId ?? profile.discordUsername ?? 'Your HSL profile',
                url: `${deps.siteUrl}/players/${profile.id}`,
                description: `[Public profile](${deps.siteUrl}/players/${profile.id}) · [Edit my profile](${deps.siteUrl}/profile)`,
              }),
            ],
          },
        }
      },
    },
    help: helpCommand,
    lfg: lfgCommand,
    reschedule: rescheduleCommand,
    report: reportCommand,
    dispute: disputeCommand,
    '8s': eightsCommand,
    preseason: preseasonCommand,
    schedule: scheduleCommand,
    noshow: noShowCommand,
    scrim: scrimCommand,
    stats: statsCommand,
    standings: standingsCommand,
    team: teamCommand,
    next: nextCommand,
    bracket: bracketCommand,
    compare: compareCommand,
  },
  components: {
    checkin: checkinHandler,
    lfg: lfgButton,
    reschedule: rescheduleButton,
    esub: esubButton,
    invite: inviteButton,
    subs: subsButton,
    eights: eightsButton,
    preseason: preseasonButton,
    mtime: scheduleButton,
    recruit: recruitButton,
    scrim: scrimButton,
    veto: vetoButton,
    noshow: noShowButton,
    cast: castButton,
    avail: availabilityComponent,
  },
  modals: {
    lfg: lfgModalHandler,
    scrim: scrimModalHandler,
    report: reportModal,
    dispute: disputeModal,
  },
  autocomplete: {
    reschedule: rescheduleAutocomplete,
    report: reportAutocomplete,
    dispute: disputeAutocomplete,
    preseason: preseasonAutocomplete,
    schedule: scheduleAutocomplete,
    scrim: scrimAutocomplete,
    team: teamAutocomplete,
    next: teamAutocomplete,
  },
}
