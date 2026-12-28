/**
 * Scrims: /scrim post | list | cancel, and the buttons on #scrims posts and in the teams' private
 * channel (_shared/scrim_messages.ts). The rules are in scrim_post_as / scrim_accept_as /
 * scrim_cancel_as, shared with the site; each change queues scrim_changed, which updates Discord.
 */
import { noticeEmbed } from '../_shared/embeds.ts'
import { ephemeral, type Handler, type Reply } from '../_shared/interactions.ts'
import { modalValues } from '../_shared/lfg_messages.ts'
import { parseTimeInput, timeChoices } from '../_shared/matchup_messages.ts'
import { loadScrims } from '../_shared/scrim_flow.ts'
import { confirmCancel, dayChoices, FORMATS, parseDayInput, scrimList, scrimModal } from '../_shared/scrim_messages.ts'
import { adminClient } from '../_shared/supabase.ts'
import { formatLeague, zonedDate, zonedToUtc } from '../_shared/time.ts'

const readable = (error: { code?: string; message: string }, fallback: string) =>
  ['P0001', '42501', 'P0002'].includes(error.code ?? '') ? error.message : fallback
const fail = (text: string) => ({ embeds: [noticeEmbed(text, 'error')] })
const ok = (text: string) => ({ embeds: [noticeEmbed(text, 'success')], components: [] })

interface Option {
  name: string
  value?: unknown
  focused?: boolean
  options?: Option[]
}

function post(profileId: string, siteUrl: string, v: { day: string; time: string; bestOf: string; note: string }): Reply {
  return {
    kind: 'deferred',
    ephemeral: true,
    newMessage: true,
    async work() {
      const day = parseDayInput(v.day, new Date())
      const time = parseTimeInput(v.time)
      if (!day) return fail('I couldn’t read that day. Try `today`, `tomorrow`, `Friday` or `1/9`.')
      if (!time) return fail('I couldn’t read that time. Try `8pm` or `8:30 PM` (Eastern).')
      if (!FORMATS.includes(Number(v.bestOf))) return fail('A scrim is a best of 1, 3, 5 or 7.')
      const at = zonedToUtc(day, time).toISOString()
      const { error } = await adminClient().rpc('scrim_post_as', { p_actor: profileId, p_starts_at: at, p_best_of: Number(v.bestOf), p_note: v.note })
      if (error) return fail(readable(error, 'Could not post your scrim. Try again, or use the Scrims page on the site.'))
      return ok(`Your scrim for **${formatLeague(at)}** is up in #scrims and on the [Scrims page](${siteUrl}/scrims). When a team accepts, you both get a private channel.`)
    },
  }
}

function act(profileId: string, fn: 'scrim_accept_as' | 'scrim_cancel_as', scrimId: string, done: string, newMessage: boolean): Reply {
  return {
    kind: 'deferred',
    ephemeral: true,
    newMessage,
    async work() {
      const { error } = await adminClient().rpc(fn, { p_actor: profileId, p_scrim: scrimId })
      return error ? { ...fail(readable(error, 'That didn’t go through. Try again, or use the Scrims page on the site.')), components: [] } : ok(done)
    },
  }
}

const CANCELED = 'Done. It’s off the list, and the other team is told if there was one.'
const UUID = /^[0-9a-f-]{36}$/i

export const scrimCommand: Handler = {
  run({ interaction, profile, deps }) {
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    const sub = interaction.data?.options?.[0] as Option | undefined
    const option = (name: string) => String(sub?.options?.find((o) => o.name === name)?.value ?? '')
    if (sub?.name === 'list') {
      return { kind: 'deferred', ephemeral: true, work: async () => scrimList(await loadScrims(adminClient(), 'open'), deps.siteUrl) }
    }
    if (sub?.name === 'cancel') {
      if (!UUID.test(option('scrim'))) return ephemeral('Pick one of your scrims from the list.', 'error')
      return act(profile.id, 'scrim_cancel_as', option('scrim'), CANCELED, false)
    }
    return post(profile.id, deps.siteUrl, { day: option('day'), time: option('time'), bestOf: option('format') || '5', note: option('note') })
  },
}

export const scrimAutocomplete: Handler = {
  async run({ interaction, profile }) {
    const sub = interaction.data?.options?.[0] as Option | undefined
    const focused = sub?.options?.find((o) => o.focused)
    const typed = String(focused?.value ?? '')
    if (!profile || !focused) return { kind: 'autocomplete', choices: [] }
    if (focused.name === 'day') return { kind: 'autocomplete', choices: dayChoices(typed, new Date()) }
    if (focused.name === 'time') return { kind: 'autocomplete', choices: timeChoices(typed) }
    const { data } = await adminClient().rpc('cancelable_scrims_for', { p_actor: profile.id })
    const mine = (data ?? []) as { scrim_id: string; status: string; starts_at: string; opponent_tag: string | null }[]
    return {
      kind: 'autocomplete',
      choices: mine
        .map((s) => ({ name: `${formatLeague(s.starts_at)} · ${s.status === 'set' ? `vs ${s.opponent_tag}` : 'open post'}`.slice(0, 100), value: s.scrim_id }))
        .filter((c) => c.name.toLowerCase().includes(typed.toLowerCase())),
    }
  },
}

export const scrimButton: Handler = {
  run({ profile, deps, action, id }) {
    if (!profile) return ephemeral(`Link your account first: [log in with Discord](${deps.siteUrl}/login).`, 'error')
    if (action === 'post') return { kind: 'modal', data: scrimModal(zonedDate(new Date())) }
    if (!id) return ephemeral('Unknown scrim button.', 'error')
    if (action === 'accept') return act(profile.id, 'scrim_accept_as', id, 'It’s yours. Both teams get a private channel in a few seconds.', true)
    if (action === 'cancel') return { kind: 'message', ephemeral: true, payload: confirmCancel(id) }
    // On the private "are you sure" message, so it's edited in place.
    if (action === 'off') return act(profile.id, 'scrim_cancel_as', id, CANCELED, false)
    return ephemeral('Unknown scrim button.', 'error')
  },
}

export const scrimModalHandler: Handler = {
  run({ interaction, profile, deps }) {
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    const v = modalValues(interaction.data?.components)
    return post(profile.id, deps.siteUrl, { day: v.day ?? '', time: v.time ?? '', bestOf: (v.best_of ?? '').trim(), note: v.note ?? '' })
  },
}
