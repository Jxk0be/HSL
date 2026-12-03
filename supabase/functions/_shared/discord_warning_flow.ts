/**
 * Rule 3.13 warnings, run by the discord-scheduler each pass: for every approved team in the
 * running season whose roster has players the bot has seen are not in the server
 * (discord_presence.in_server = false), post the automated warning in the team's own channel when
 * a slot is due (schedule in discord_warning.ts). Each slot is claimed in bot_events
 * (kind 'discord_warn:<slot>', no match; unique index bot_events_discord_warn_once_idx), so
 * overlapping runs never double-post, and a refused post releases its claims for the next run.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { sendMessage } from './discord.ts'
import { discordWarningMessage, dueWarningSlots, daysUntil, WARN_KIND_PREFIX } from './discord_warning.ts'
import { LEAGUE_TZ, zonedToUtc } from './time.ts'

interface Member {
  user_id: string
  profile: { activision_id: string | null; discord_username: string | null; discord_id: string | null } | null
}

export async function runDiscordWarnings(
  db: SupabaseClient,
  siteUrl: string,
  now: Date,
  onError: (teamId: string, err: unknown) => Promise<void>,
): Promise<number> {
  const { data: season } = await db
    .from('seasons')
    .select('id, starts_on, match_time, timezone')
    .in('status', ['signups', 'regular', 'playoffs'])
    .maybeSingle()
  if (!season) return 0
  const tz = season.timezone ?? LEAGUE_TZ
  // Cheap exit: nothing is ever due once the season has started.
  if (season.starts_on && daysUntil(season.starts_on, now, tz) < 0) return 0

  const { data: teams } = await db
    .from('teams')
    .select('id, name, discord_channel_id')
    .eq('season_id', season.id)
    .eq('status', 'approved')
    .not('discord_channel_id', 'is', null)
  let posted = 0
  for (const team of teams ?? []) {
    try {
      const { data: members } = await db
        .from('team_members')
        .select('user_id, profile:profiles(activision_id, discord_username, discord_id)')
        .eq('team_id', team.id)
        .is('left_at', null)
        .eq('is_emergency', false)
      const roster = (members ?? []) as unknown as Member[]
      if (!roster.length) continue
      const { data: presence } = await db
        .from('discord_presence')
        .select('user_id, in_server')
        .in('user_id', roster.map((m) => m.user_id))
      const absent = new Set((presence ?? []).filter((p) => p.in_server === false).map((p) => p.user_id))
      const missing = roster.filter((m) => absent.has(m.user_id))
      if (!missing.length) continue

      const { data: sentRows } = await db
        .from('bot_events')
        .select('kind, sent_at')
        .is('match_id', null)
        .eq('team_id', team.id)
        .like('kind', `${WARN_KIND_PREFIX}%`)
      const sent = (sentRows ?? []).map((r) => ({ slot: (r.kind as string).slice(WARN_KIND_PREFIX.length), at: r.sent_at as string }))
      const due = dueWarningSlots({ now, startsOn: season.starts_on, tz, sent })
      if (!due.length) continue

      // Claim every due slot; another run may have claimed some already.
      const claimed: number[] = []
      for (const slot of due) {
        const { data, error } = await db.from('bot_events').insert({ team_id: team.id, kind: `${WARN_KIND_PREFIX}${slot}` }).select('id').single()
        if (error) {
          if (error.code === '23505') continue
          throw error
        }
        claimed.push(data.id as number)
      }
      if (!claimed.length) continue

      try {
        const msg = await sendMessage(
          team.discord_channel_id as string,
          discordWarningMessage(
            {
              teamId: team.id,
              teamName: team.name,
              missing: missing.map((m) => m.profile?.activision_id ?? m.profile?.discord_username ?? 'A player'),
              startsAt: season.starts_on ? zonedToUtc(season.starts_on, String(season.match_time ?? '21:00').slice(0, 5), tz).toISOString() : null,
              daysLeft: season.starts_on ? daysUntil(season.starts_on, now, tz) : null,
              // Ping everyone on the roster who can see the channel (players not in the server can't).
              rosterDiscordIds: roster.filter((m) => !absent.has(m.user_id)).map((m) => m.profile?.discord_id).filter((x): x is string => Boolean(x)),
              siteUrl,
            },
            now,
          ),
        )
        await db
          .from('bot_events')
          .update({ discord_channel_id: team.discord_channel_id, discord_message_id: msg.id })
          .in('id', claimed)
        posted++
      } catch (err) {
        await db.from('bot_events').delete().in('id', claimed)
        throw err
      }
    } catch (err) {
      await onError(team.id, err)
    }
  }
  return posted
}
