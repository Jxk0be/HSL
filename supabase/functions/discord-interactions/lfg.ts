/**
 * /lfg post | remove, the post modal ("lfg:post"), the pinned guide's "Post as free agent" /
 * "Remove my post" buttons ("lfg:post", "lfg:remove") and the "Invite to team" button
 * ("lfg:invite:<userId>"). #free-agents is read-only, so the guide buttons are how most people post. The database functions (lfg_upsert_as, lfg_remove_as,
 * invite_player_as) apply the same rules as the site.
 */
import { ephemeral, type Handler, type Reply } from '../_shared/interactions.ts'
import { noticeEmbed } from '../_shared/embeds.ts'
import { adminClient } from '../_shared/supabase.ts'
import { loadChannels } from '../_shared/match_data.ts'
import { lfgModal, modalValues } from '../_shared/lfg_messages.ts'
import { deleteLfgMessage, publishLfg } from '../_shared/lfg_sync.ts'

const readable = (error: { code?: string; message: string }, fallback: string) =>
  error.code === 'P0001' || error.code === '42501' || error.code === 'P0002' ? error.message : fallback

export const lfgCommand: Handler = {
  run({ interaction, profile, deps }) {
    if (!profile) return ephemeral('Link your account on the site first.', 'error')
    const sub = interaction.data?.options?.[0]?.name
    return sub === 'remove' ? removePost(profile.id, false) : openPostForm(profile.id, deps.siteUrl)
  },
}

/** Takes the caller's post down here and on the site. */
function removePost(userId: string, newMessage: boolean): Reply {
  return {
    kind: 'deferred',
    ephemeral: true,
    // From a button, answer in a new private message instead of editing the pinned guide.
    newMessage,
    async work() {
      const db = adminClient()
      const { data, error } = await db.rpc('lfg_remove_as', { p_user_id: userId })
      if (error) return { embeds: [noticeEmbed(readable(error, 'Could not remove your post.'), 'error')] }
      const r = data as { removed: boolean; channel_id?: string; message_id?: string }
      if (!r.removed) return { embeds: [noticeEmbed('You don’t have an active free agent post.')] }
      await deleteLfgMessage(r.channel_id, r.message_id).catch((err) => console.error('delete lfg message failed', err))
      return { embeds: [noticeEmbed('Your free agent post is down, here and on the site.', 'success')] }
    },
  }
}

/** Checks the basics, then shows the post form prefilled from the current post. */
async function openPostForm(userId: string, siteUrl: string): Promise<Reply> {
  const db = adminClient()
  const [{ data: complete }, { data: onTeam }, { data: current }] = await Promise.all([
    db.rpc('is_profile_complete', { p_user_id: userId }),
    db.from('team_members').select('id').eq('user_id', userId).is('left_at', null).eq('is_emergency', false).limit(1),
    db.from('free_agent_posts').select('preferred_role, availability, note').eq('user_id', userId).eq('active', true).maybeSingle(),
  ])
  if (complete !== true) {
    // Not complete: either setup is missing, or the rank can't play in the league (rules 2.8–2.9).
    const { data: reason } = await db.rpc('rank_block_reason', { p_user_id: userId })
    const setupDone = await db
      .from('profiles')
      .select('id')
      .eq('id', userId)
      .not('activision_id', 'is', null)
      .not('platform', 'is', null)
      .not('age_confirmed_at', 'is', null)
      .not('controller_confirmed_at', 'is', null)
      .maybeSingle()
    if (setupDone.data && typeof reason === 'string') return ephemeral(`${reason} [My profile](${siteUrl}/profile)`, 'error')
    return ephemeral(`Finish your profile first (Activision ID, platform, rank and age): [set it up on the site](${siteUrl}/onboarding).`, 'error')
  }
  if (onTeam?.length) {
    return ephemeral(`You’re on a team, so you can’t post as a free agent. [My team](${siteUrl}/my-team)`, 'error')
  }
  return {
    kind: 'modal',
    data: lfgModal(current ? { role: current.preferred_role, availability: current.availability, note: current.note } : null),
  }
}

export const lfgModalHandler: Handler = {
  run({ interaction, profile, deps }) {
    const values = modalValues(interaction.data?.components)
    return {
      kind: 'deferred',
      ephemeral: true,
      async work() {
        if (!profile) return { embeds: [noticeEmbed('Link your account on the site first.', 'error')] }
        const db = adminClient()
        const { data, error } = await db.rpc('lfg_upsert_as', {
          p_user_id: profile.id,
          p_role: values.role ?? '',
          p_availability: values.availability ?? '',
          p_note: values.note ?? '',
        })
        if (error) return { embeds: [noticeEmbed(readable(error, 'Could not save your post.'), 'error')] }
        const post = data as { post_id: string }
        const channels = await loadChannels(db)
        try {
          const where = await publishLfg(db, post.post_id, channels.lfg, deps.siteUrl)
          const link = where && interaction.guild_id ? `https://discord.com/channels/${interaction.guild_id}/${where.channelId}/${where.messageId}` : null
          return {
            embeds: [
              noticeEmbed(
                `Your free agent post is up${link ? ` ([view it](${link}))` : ''} and on the [Free Agents page](${deps.siteUrl}/free-agents). Captains can invite you from either.`,
                'success',
              ),
            ],
          }
        } catch (err) {
          console.error('publish lfg failed', err)
          return { embeds: [noticeEmbed(`Saved on the site ([Free Agents](${deps.siteUrl}/free-agents)), but I couldn’t post it in Discord. An admin needs to check the #free-agents channel in Admin → Discord.`, 'error')] }
        }
      },
    }
  },
}

export const lfgButton: Handler = {
  run({ profile, deps, action, id }) {
    if (action === 'post' || action === 'remove') {
      if (!profile) return ephemeral(`Link your account first: [log in with Discord](${deps.siteUrl}/login).`, 'error')
      return action === 'post' ? openPostForm(profile.id, deps.siteUrl) : removePost(profile.id, true)
    }
    if (action !== 'invite' || !id) return ephemeral('Unknown action.', 'error')
    return {
      kind: 'deferred',
      ephemeral: true,
      newMessage: true,
      async work() {
        if (!profile) return { embeds: [noticeEmbed('Link your account on the site first.', 'error')] }
        const db = adminClient()
        const { data: teamId } = await db.rpc('captain_team_for', { p_user_id: profile.id })
        if (!teamId) return { embeds: [noticeEmbed('Only team captains and co-captains can invite players.', 'error')] }
        const { error } = await db.rpc('invite_player_as', { p_actor: profile.id, p_team_id: teamId, p_user_id: id })
        if (error) return { embeds: [noticeEmbed(readable(error, 'Could not send the invite.'), 'error')] }

        // The invite queues a DM with Accept / Decline (team_invite_sent), same as invites from the site.
        const { data: player } = await db.from('profiles').select('discord_username, activision_id').eq('id', id).single()
        const playerName = player?.discord_username ?? player?.activision_id ?? 'the player'
        return {
          embeds: [
            noticeEmbed(
              `Invite sent to **${playerName}**. They'll get a DM with Accept / Decline within a few minutes, and it's on their HSL profile (${deps.siteUrl}/profile). Your team channel hears their answer.`,
              'success',
            ),
          ],
        }
      },
    }
  },
}
