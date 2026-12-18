<script setup lang="ts">
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import { formatKd } from '@/lib/leaderboard'
import type { PlayerFacts } from '@/lib/playerDirectory'
import { shortGamertag } from '@/lib/players'

/**
 * A player on one line, on their calling card: name, a line about them and their K/D once they have one.
 * The whole row links to them; the `actions` slot sits on top of the link.
 */
defineProps<{
  id: string
  name: string
  avatarUrl: string | null
  card: string | null
  /** The small line under the name. */
  detail: string
  facts?: PlayerFacts
  showLevel?: boolean
}>()
const bans = useTeamBans()
</script>

<template>
  <CardBackdrop
    :card="card"
    still
    class="chamfer chamfer-sm flex h-full items-center gap-3 border border-line px-3 py-2.5 hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
    :class="card ? '' : 'bg-surface'"
  >
    <!-- The number sits on the bright end of the card art. -->
    <span v-if="card" class="pointer-events-none absolute inset-y-0 right-0 -z-10 w-32 bg-gradient-to-l from-black/85 to-transparent" aria-hidden="true" />
    <UiAvatar :src="avatarUrl" :name="name" size="md" decorative />
    <div class="min-w-0 flex-1">
      <p class="flex items-center gap-2 font-semibold">
        <RouterLink
          :to="`/players/${id}`"
          class="min-w-0 truncate after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
        >{{ shortGamertag(name) }}</RouterLink>
        <BannedTag :ban="bans.playerBan(id)" player size="xs" />
        <LevelBadge v-if="showLevel && facts" :level="facts.level" size="sm" />
      </p>
      <p class="truncate text-xs text-text/75">{{ detail }}</p>
    </div>
    <p v-if="facts?.season" class="shrink-0 pr-1 text-right [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]">
      <span class="tnum block font-bold">{{ formatKd(facts.season.kd) }}</span>
      <span class="block text-xs text-text/75">K/D</span>
    </p>
    <div v-if="$slots.actions" class="relative z-[2] shrink-0"><slot name="actions" /></div>
  </CardBackdrop>
</template>
