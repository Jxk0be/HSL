<script setup lang="ts">
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import type { IntegrityPlayer } from '@/composables/useIntegrity'
import { useToast } from '@/composables/useToast'
import { discordProfileUrl, rankLabel } from '@/lib/integrity'
import { useAuthStore } from '@/stores/auth'

/** Player Integrity: how to reach a player (Discord, Activision ID, socials) and their team. */
const props = defineProps<{ player: IntegrityPlayer; hideRank?: boolean }>()
const auth = useAuthStore()
const toast = useToast()

const socials = () =>
  [
    props.player.twitch_handle && { label: 'Twitch', href: `https://twitch.tv/${props.player.twitch_handle}` },
    props.player.youtube_handle && { label: 'YouTube', href: `https://youtube.com/@${props.player.youtube_handle}` },
    props.player.x_handle && { label: 'X', href: `https://x.com/${props.player.x_handle}` },
    props.player.tiktok_handle && { label: 'TikTok', href: `https://tiktok.com/@${props.player.tiktok_handle}` },
  ].filter(Boolean) as { label: string; href: string }[]

async function copy(text: string, what: string) {
  try {
    await navigator.clipboard.writeText(text)
    toast.success(`${what} copied.`)
  } catch {
    toast.error(`Couldn't copy. Select it by hand: ${text}`)
  }
}
</script>

<template>
  <div class="flex flex-col gap-2 border-t border-line pt-3 text-sm">
    <p class="eyebrow text-faint">Contact</p>
    <p class="flex flex-wrap items-center gap-2">
      <span class="font-medium">{{ player.discord_username ?? 'No Discord name' }}</span>
      <UiBadge v-if="player.in_discord === false" variant="loss">Not in the server</UiBadge>
      <a v-if="discordProfileUrl(player.discord_id)" :href="discordProfileUrl(player.discord_id)!" target="_blank" rel="noopener noreferrer" class="link text-xs">
        Open in Discord<span class="sr-only"> (opens in a new tab)</span>
      </a>
      <button v-if="player.discord_username" type="button" class="link text-xs" @click="copy(player.discord_username!, 'Discord name')">Copy name</button>
    </p>
    <p class="flex flex-wrap items-center gap-2">
      <span class="text-muted">Activision ID</span>
      <span class="font-medium">{{ player.activision_id ?? 'Not set' }}</span>
      <button v-if="player.activision_id" type="button" class="link text-xs" @click="copy(player.activision_id!, 'Activision ID')">Copy</button>
    </p>
    <p class="text-muted">
      Platform <span class="text-text">{{ player.platform ?? 'Not set' }}</span
      ><template v-if="!hideRank"> · Rank on profile <span class="text-text">{{ rankLabel(player.cod_rank) }}</span></template>
    </p>
    <p v-if="socials().length" class="flex flex-wrap gap-3">
      <a v-for="s in socials()" :key="s.label" :href="s.href" target="_blank" rel="noopener noreferrer" class="link text-xs">{{ s.label }}</a>
    </p>
    <p v-if="player.team" class="flex flex-wrap items-center gap-2">
      <TeamLogo :tag="player.team.tag" :logo-url="player.team.logo_url" size="sm" decorative />
      <RouterLink :to="`/teams/${player.team.id}`" class="link-hover">{{ player.team.name }}</RouterLink>
      <UiBadge v-if="player.team.captain" variant="outline">Captain</UiBadge>
      <UiBadge v-else-if="player.team.co_captain" variant="outline">Co-captain</UiBadge>
    </p>
    <p v-else class="text-muted">Not on a team now.</p>
    <RouterLink v-if="auth.isAdmin" :to="`/admin/analysis/${encodeURIComponent(player.user_id)}`" class="link text-xs">Player Analysis</RouterLink>
  </div>
</template>
