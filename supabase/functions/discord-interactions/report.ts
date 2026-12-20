/**
 * /report match:<autocomplete> shot1..shot3:<optional attachments> → a modal with one line per map
 * ("Mode | Map | home-away") → submit_report_as(captain, match, maps, 'discord'): the same report
 * the site sends (maps only; captains don't report player stats, casters do). Screenshot k is
 * copied to map k's folder. report_drafts is no longer written (old rows stay unused).
 */
import { ephemeral, type DiscordAttachment, type Handler } from '../_shared/interactions.ts'
import { halEmbed, noticeEmbed } from '../_shared/embeds.ts'
import { adminClient } from '../_shared/supabase.ts'
import { SERIES_MAX_MAPS, parseReportLines, seriesOf, winsNeeded } from '../_shared/report_parse.ts'
import { formatLeague } from '../_shared/time.ts'

const IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/webp']
const MAX_BYTES = 8 * 1024 * 1024
const EXT: Record<string, string> = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp' }

interface Reportable {
  match_id: string
  week: number
  scheduled_at: string
  team_id: string
  home_tag: string
  away_tag: string
  opponent_tag: string
}

async function reportable(profileId: string): Promise<Reportable[]> {
  const { data } = await adminClient().rpc('reportable_matches_for', { p_actor: profileId })
  return (data ?? []) as Reportable[]
}

export const reportAutocomplete: Handler = {
  async run({ interaction, profile }) {
    if (!profile) return { kind: 'autocomplete', choices: [] }
    const q = String(interaction.data?.options?.find((o) => o.focused)?.value ?? '').toLowerCase()
    const list = await reportable(profile.id)
    return {
      kind: 'autocomplete',
      choices: list
        .map((m) => ({ name: `Week ${m.week} vs ${m.opponent_tag} · ${formatLeague(m.scheduled_at)}`.slice(0, 100), value: m.match_id }))
        .filter((c) => !q || c.name.toLowerCase().includes(q)),
    }
  },
}

type Named = { id: string; name: string }
/** Map numbers 1..bestOf (3, or 5 for a playoff semifinal; a Discord modal holds at most 5 inputs, so a best-of-7 is reported on the site). */
const mapNumbers = (bestOf: number) => Array.from({ length: Math.min(bestOf, 5) }, (_, i) => i + 1)

/** matches.best_of for a match (3; 5 for a playoff semifinal, 7 for the final). */
async function loadBestOf(db: ReturnType<typeof adminClient>, matchId: string): Promise<number> {
  const { data } = await db.from('matches').select('best_of').eq('id', matchId).maybeSingle()
  return data?.best_of ?? SERIES_MAX_MAPS
}

/** The fixed mode for each map number of this match (public.match_mode_slots: playoff rounds have their own order), index 0 = map 1. */
async function loadSlots(db: ReturnType<typeof adminClient>, matchId: string): Promise<(Named | null)[]> {
  const [{ data }, { data: order }] = await Promise.all([
    db.from('game_modes').select('id, name, series_slot').eq('active', true).not('series_slot', 'is', null),
    db.rpc('match_mode_slots', { p_match_id: matchId }),
  ])
  const slots: (number | null)[] = order ?? Array.from({ length: SERIES_MAX_MAPS }, (_, i) => i + 1)
  return slots.map((n) => (n === null ? null : ((data ?? []).find((m) => m.series_slot === n) ?? null)))
}

/** The maps of a finished map veto by map number, 'running' while it isn't finished, or null without one. */
async function loadVetoMaps(db: ReturnType<typeof adminClient>, matchId: string): Promise<Named[] | 'running' | null> {
  const { data, error } = await db.from('map_vetoes').select('status, lineup').eq('match_id', matchId).maybeSingle()
  if (error) throw error
  if (!data) return null
  if (data.status !== 'done') return 'running'
  return (data.lineup as { map_id: string; map: string }[]).map((l) => ({ id: l.map_id, name: l.map }))
}

function modal(match: Reportable, prefill: string[], slots: (Named | null)[], bestOf: number, fixed: Named[] | null) {
  const scoreOrder = `${match.home_tag}-${match.away_tag}`
  const need = winsNeeded(bestOf)
  return {
    custom_id: `report:submit:${match.match_id}`,
    title: `Report ${match.home_tag} vs ${match.away_tag}`.slice(0, 45),
    components: mapNumbers(bestOf).map((n) => {
      const slot = slots[n - 1]
      return {
        type: 1,
        components: [
          {
            type: 4,
            custom_id: `map${n}`,
            label: (slot && fixed?.[n - 1] ? `${n}. ${fixed[n - 1]!.name} (${slot.name}): ${scoreOrder}` : slot ? `Map ${n} ${slot.name}: map | ${scoreOrder}` : `Map ${n}: mode | map | ${scoreOrder} score`).slice(0, 45),
            style: 1,
            required: n <= need,
            max_length: 100,
            placeholder: n > need ? 'Only if the series went this far' : fixed ? 'The score, e.g. 250-187' : slot ? 'Map | home-away, e.g. Lotus | 250-187' : 'Mode | Map | home-away',
            ...(prefill[n - 1] ? { value: prefill[n - 1] } : {}),
          },
        ],
      }
    }),
  }
}

export const reportCommand: Handler = {
  async run({ interaction, user, profile }) {
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    const options = interaction.data?.options ?? []
    const matchId = String(options.find((o) => o.name === 'match')?.value ?? '')
    const match = (await reportable(profile.id)).find((m) => m.match_id === matchId)
    if (!match) {
      return ephemeral('Pick one of your matches from the list. You can report once the match has started, as captain or co-captain, until it is confirmed.', 'error')
    }

    // A best-of-7 needs 7 lines; a Discord form holds 5.
    if ((await loadBestOf(adminClient(), matchId)) > 5) {
      return ephemeral(`A best-of-7 is reported on the site: ${Deno.env.get('SITE_URL') ?? ''}/report/${matchId}`, 'error')
    }

    const fixed = await loadVetoMaps(adminClient(), matchId)
    if (fixed === 'running') {
      return ephemeral(`Finish the map veto first: ${Deno.env.get('SITE_URL') ?? ''}/matches/${matchId}`, 'error')
    }

    // Screenshots arrive with the command; keep them until the modal comes back.
    const resolved = interaction.data?.resolved?.attachments ?? {}
    const shots = options
      .filter((o) => /^shot[1-3]$/.test(o.name))
      .sort((a, b) => a.name.localeCompare(b.name))
      .map((o) => resolved[String(o.value)])
      .filter((a): a is DiscordAttachment => Boolean(a))
    const bad = shots.find((a) => !IMAGE_TYPES.includes(a.content_type ?? '') || a.size > MAX_BYTES)
    if (bad) return ephemeral(`"${bad.filename}" must be a PNG, JPEG or WebP image under 8 MB.`, 'error')

    const db = adminClient()
    await db.from('pending_discord_reports').upsert({
      discord_user_id: user.id,
      match_id: matchId,
      attachments: shots.map((a) => ({ url: a.url, filename: a.filename, content_type: a.content_type, size: a.size })),
      created_at: new Date().toISOString(),
    })

    // Prefill from this team's earlier report for this match, if any.
    const { data: draft } = await db.from('report_submissions').select('maps').eq('match_id', matchId).eq('team_id', match.team_id).maybeSingle()
    const [slots, bestOf] = await Promise.all([loadSlots(db, matchId), loadBestOf(db, matchId)])
    let prefill: string[] = []
    if (draft && Array.isArray(draft.maps) && draft.maps.length) {
      const [{ data: modes }, { data: maps }] = await Promise.all([db.from('game_modes').select('id, name'), db.from('maps').select('id, name')])
      const nameOf = (list: { id: string; name: string }[] | null, id: string) => list?.find((x) => x.id === id)?.name ?? ''
      // deno-lint-ignore no-explicit-any
      prefill = (draft.maps as any[]).map((m, i) =>
        fixed?.[i] && slots[i]?.id === m.mode_id
          ? `${m.home_score}-${m.away_score}`
          : slots[i]?.id === m.mode_id
          ? `${nameOf(maps, m.map_id)} | ${m.home_score}-${m.away_score}`
          : `${nameOf(modes, m.mode_id)} | ${nameOf(maps, m.map_id)} | ${m.home_score}-${m.away_score}`,
      )
    }
    return { kind: 'modal', data: modal(match, prefill, slots, bestOf, fixed) }
  },
}

export const reportModal: Handler = {
  run({ interaction, user, profile, deps, id }) {
    const matchId = id ?? ''
    // deno-lint-ignore no-explicit-any
    const rows = (interaction.data?.components ?? []) as any[]
    const values: Record<string, string> = {}
    for (const row of rows) for (const c of row.components ?? []) values[c.custom_id] = c.value ?? ''
    const lines = mapNumbers(5).map((n) => values[`map${n}`] ?? '')

    return {
      kind: 'deferred',
      ephemeral: true,
      async work() {
        if (!profile) return { embeds: [noticeEmbed('Link your account on the site first.', 'error')] }
        const db = adminClient()
        const match = (await reportable(profile.id)).find((m) => m.match_id === matchId)
        if (!match) return { embeds: [noticeEmbed('This match can no longer be reported from Discord (it may be confirmed or disputed).', 'error')] }

        const { data: pending } = await db.from('pending_discord_reports').select('attachments').eq('discord_user_id', user.id).eq('match_id', matchId).maybeSingle()
        if (!pending) return { embeds: [noticeEmbed('This report form expired. Run /report again.', 'error')] }

        const [{ data: modes }, { data: maps }, { data: legal }, slots, bestOf, fixed] = await Promise.all([
          db.from('game_modes').select('id, name').eq('active', true),
          db.from('maps').select('id, name').eq('active', true),
          db.from('map_modes').select('map_id, mode_id'),
          loadSlots(db, matchId),
          loadBestOf(db, matchId),
          loadVetoMaps(db, matchId),
        ])
        const parsed = parseReportLines(lines, {
          modes: modes ?? [],
          maps: maps ?? [],
          legal: new Set((legal ?? []).map((x) => `${x.map_id}:${x.mode_id}`)),
          slots,
          bestOf,
          fixedMaps: Array.isArray(fixed) ? fixed : undefined,
        })
        if (!parsed.ok) {
          return {
            embeds: [
              noticeEmbed(
                [
                  `Nothing was saved. Fix these and run **/report** again:\n• ${parsed.errors.join('\n• ')}`,
                  '',
                  'What you entered (copy and fix):',
                  '```',
                  ...lines.filter((l, i) => l.trim() || i < winsNeeded(bestOf)).map((l, i) => `${i + 1}. ${l.trim() || '(empty)'}`),
                  '```',
                ].join('\n').slice(0, 4000),
                'error',
              ),
            ],
          }
        }

        // Copy the screenshots into storage (same path scheme as the site): shot k → map k.
        // deno-lint-ignore no-explicit-any
        const shots = (pending.attachments ?? []) as any[]
        const paths: string[] = []
        const stamp = Date.now().toString(36)
        for (const [i, shot] of shots.entries()) {
          const mapNumber = Math.min(i + 1, parsed.maps.length)
          try {
            const res = await fetch(shot.url)
            if (!res.ok) throw new Error(`download ${res.status}`)
            const type = shot.content_type ?? res.headers.get('content-type') ?? 'image/png'
            const path = `matches/${matchId}/${match.team_id}/map${mapNumber}-d${stamp}${i}.${EXT[type] ?? 'png'}`
            const { error } = await db.storage.from('screenshots').upload(path, await res.arrayBuffer(), { contentType: type, upsert: true })
            if (error) throw error
            paths.push(path)
          } catch (err) {
            console.error('screenshot copy failed', err)
          }
        }

        const { data: status, error } = await db.rpc('submit_report_as', {
          p_actor: profile.id,
          p_match_id: matchId,
          p_report: {
            maps: parsed.maps.map(({ number, mode_id, map_id, home_score, away_score }) => ({
              number,
              mode_id,
              map_id,
              home_score,
              away_score,
              screenshots: paths.filter((p) => p.includes(`/map${number}-`)),
            })),
          },
          p_source: 'discord',
        })
        if (error) return { embeds: [noticeEmbed(`Nothing was submitted: ${error.message}`, 'error')] }
        await db.from('pending_discord_reports').delete().eq('discord_user_id', user.id).eq('match_id', matchId)

        const s = seriesOf(parsed.maps)
        const winner = s.home > s.away ? match.home_tag : match.away_tag
        const outcome =
          status === 'confirmed'
            ? 'Both reports agree: **the result is confirmed**.'
            : status === 'disputed'
              ? "Your report doesn't match your opponent's. Admins have been notified; run **/report** again to correct yours."
              : "Waiting for your opponent. If they haven't reported 24 hours after the match time, yours stands."
        return {
          embeds: [
            halEmbed({
              title: `${match.home_tag} ${s.home} – ${s.away} ${match.away_tag}: report submitted`,
              description: [
                `Series winner: **${winner} ${Math.max(s.home, s.away)}–${Math.min(s.home, s.away)}**`,
                '',
                ...parsed.maps.map((m) => `Map ${m.number} · ${m.modeName} · ${m.mapName}: **${m.home_score}-${m.away_score}**`),
                '',
                `${paths.length} screenshot${paths.length === 1 ? '' : 's'} attached.`,
                outcome,
              ].join('\n'),
            }),
          ],
          components: [{ type: 1, components: [{ type: 2, style: 5, label: 'View match', url: `${deps.siteUrl}/matches/${matchId}` }] }],
        }
      },
    }
  },
}
