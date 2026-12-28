<script setup lang="ts">
import { reactive, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import { BOT_CHANNEL_KEYS, useBotChannels, type BotChannels } from '@/composables/useDiscordSync'
import { useToast } from '@/composables/useToast'

/** Where the bot posts results, "Now live", admin alerts and the live boards. Team reminders go to team channels. */
const toast = useToast()
const { channels, loading, saving, save } = useBotChannels()
const form = reactive<BotChannels>(Object.fromEntries(BOT_CHANNEL_KEYS.map((k) => [k, ''])) as BotChannels)
watch(channels, (c) => Object.assign(form, c), { immediate: true })

const GROUPS: { title: string; fields: { key: keyof BotChannels; label: string; hint: string }[] }[] = [
  {
    title: 'Posts',
    fields: [
      { key: 'announcements', label: '#announcements', hint: 'Season announcements and "Now live" posts when a caster goes live.' },
      { key: 'rule_updates', label: '#rule-updates', hint: 'Every rule change on the site, pinging @everyone. Without a channel here they go to #announcements.' },
      { key: 'results', label: '#results', hint: 'Final scores, map by map, and the top performer.' },
      { key: 'lfg', label: '#free-agents', hint: 'Free agent cards with an Invite to team button. Players post with the buttons on the pinned guide.' },
      { key: 'recruiting', label: '#teams-recruiting', hint: "Teams' recruiting posts from My team, with an I'm interested button. Removed when the spot fills." },
      { key: 'scrims', label: '#scrims', hint: 'Practice matches between teams, with Post a scrim and Accept buttons. The bot creates it next to #teams-recruiting; set another channel here to move it.' },
      { key: 'achievements', label: '#achievements', hint: 'Optional: Epic and Legendary unlocks and every 10th level, one post per player. No pings.' },
      { key: 'transactions', label: '#transactions', hint: 'Optional: team approvals, signings, departures, captain changes and new managers on approved teams, within 5 minutes. No pings.' },
      { key: 'pickem', label: '#pickem', hint: "Optional: when pick'em opens, the last call and the results. Without a channel here they go to #announcements. No pings." },
      { key: 'disputes', label: '#disputes', hint: 'A private thread per dispute with both captains and the non-recused admins.' },
      { key: 'admin', label: '#admin-only', hint: 'Everything waiting on an admin, with a HSL Staff ping.' },
      { key: 'applications', label: '#team-applications', hint: 'Private to Admin and Staff: every team application with its answers, pinging HSL Staff. Without a channel here they go to #admin-only.' },
      { key: 'caster_claims', label: '#caster-claims', hint: 'Private to casters and Staff: upcoming matches with a Claim button. Both teams are told who casts them. The bot creates it next to #admin-only; set another channel here to move it.' },
      { key: 'audit', label: '#audit-log', hint: 'Every manual action by an Admin, Staff member or caster (the public audit log’s wording), posted within 5 minutes. No pings.' },
      { key: 'integrity', label: '#integrity', hint: 'Player Integrity flags, pinging the Integrity Director role. The bot creates it (private, next to #admin-only) once someone has that role; set another channel here to move it.' },
    ],
  },
  {
    title: 'Live boards (kept up to date every 5 minutes)',
    fields: [
      { key: 'rules', label: '#rules', hint: 'The server rules and the short version of the rulebook, edited when they change on the site. No pings. Delete any you pasted by hand.' },
      { key: 'rosters', label: '#team-rosters', hint: 'One post per approved team, edited when the roster changes.' },
      { key: 'standings', label: '#standings', hint: 'One table per division, updated after every result.' },
      { key: 'schedule', label: '#match-schedule', hint: "This week's matches and results, one post per week." },
      { key: 'subs', label: '#sub-board', hint: "Teams short for a match. Free agents press I'm available; the captain is told." },
      { key: 'potw', label: '#player-of-the-week', hint: "Monday at noon ET: last week's best K/D from caster stats (2+ maps), plus two mentions." },
    ],
  },
  {
    title: '8s pick-up games',
    fields: [
      { key: 'eights', label: '#lf-8s', hint: 'The queue post (Join / Leave / Leaderboard) and a post per match with the report buttons.' },
      { key: 'eights_team_a', label: '🔊 8s Team A (voice)', hint: 'Team A gets moved here when a match starts. The bot needs Move Members.' },
      { key: 'eights_team_b', label: '🔊 8s Team B (voice)', hint: 'Team B gets moved here.' },
    ],
  },
]

async function submit() {
  const r = await save({ ...form })
  if (r.ok) toast.success('Channels saved. The bot uses them from its next run (every 5 minutes).')
  else toast.error(r.message)
}
</script>

<template>
  <form class="flex flex-col gap-4" @submit.prevent="submit">
    <p class="text-sm text-muted">
      In Discord: User Settings → Advanced → turn on <strong class="text-text">Developer Mode</strong>, then right-click a
      channel → <strong class="text-text">Copy Channel ID</strong>. Leave one blank to switch those posts off.
    </p>
    <fieldset v-for="g in GROUPS" :key="g.title" class="flex flex-col gap-4">
      <legend class="eyebrow mb-2 text-muted">{{ g.title }}</legend>
      <UiInput
        v-for="f in g.fields"
        :key="f.key"
        v-model="form[f.key]"
        :label="f.label"
        :hint="f.hint"
        :disabled="loading"
        placeholder="123456789012345678"
        autocomplete="off"
      />
    </fieldset>
    <UiButton type="submit" class="self-start" :loading="saving">Save channels</UiButton>
  </form>
</template>
