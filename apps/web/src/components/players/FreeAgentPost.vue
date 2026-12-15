<script setup lang="ts">
import UiBadge from '@/components/ui/UiBadge.vue'
import { computed } from 'vue'
import CardStrip from '@/components/cards/CardStrip.vue'
import PostBody from '@/components/players/PostBody.vue'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import type { FreeAgentCard } from '@/composables/useDirectory'
import { formatKd } from '@/lib/leaderboard'
import type { PlayerFacts } from '@/lib/playerDirectory'
import { shortGamertag } from '@/lib/players'
import { rankLabel } from '@/lib/validation/profile'

/** A free agent's post: who they are, the numbers a captain looks for, then when they play and their note. */
const props = defineProps<{ player: FreeAgentCard; facts?: PlayerFacts }>()

const posted = computed(() =>
  props.player.postedAt ? `Posted ${new Date(props.player.postedAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}` : '',
)
const numbers = computed(() => {
  const f = props.facts
  const season = f?.season
  return [
    { label: 'Role', value: props.player.role ?? 'Any' },
    { label: 'Rank', value: f?.rank ? rankLabel(f.rank) : '–' },
    season ? { label: `K/D, ${season.maps} ${season.maps === 1 ? 'map' : 'maps'}`, value: formatKd(season.kd) } : { label: 'K/D', value: '–' },
  ]
})
</script>

<template>
  <article class="chamfer relative flex h-full flex-col overflow-hidden border border-line bg-surface">
    <CardStrip :card="player.callingCard" :avatar-url="player.avatarUrl" />
    <div class="flex flex-1 flex-col px-4 pb-3">
      <div class="relative -mt-7 flex items-end gap-3">
        <UiAvatar :src="player.avatarUrl" :name="player.name" size="lg" decorative class="size-14! ring-4 ring-surface" />
        <div class="min-w-0 flex-1">
          <h3 class="truncate font-heading text-xl leading-tight">
            <RouterLink :to="`/players/${player.id}`" class="link-hover">{{ shortGamertag(player.name) }}</RouterLink>
          </h3>
        </div>
      </div>
      <p class="mt-2 flex items-center gap-2 text-xs text-muted">
        <PlatformBadge :platform="player.platform" />
        <UiBadge v-if="player.divisionName" variant="outline">{{ player.divisionName }}</UiBadge>
        <span class="truncate">{{ player.activisionId }}</span>
      </p>
      <dl class="mt-3 grid grid-cols-3 gap-2 border-y border-line py-3">
        <div v-for="n in numbers" :key="n.label" class="min-w-0">
          <dt class="truncate text-xs text-muted">{{ n.label }}</dt>
          <dd class="truncate font-heading text-lg leading-tight">{{ n.value }}</dd>
        </div>
      </dl>
      <PostBody :height="92" :date="posted" :name="player.name">
        <p v-if="player.availability"><span class="font-semibold">Plays:</span> {{ player.availability }}</p>
        <p v-if="player.note" class="whitespace-pre-line text-muted" :class="player.availability ? 'mt-2' : ''">{{ player.note }}</p>
        <p v-if="!player.availability && !player.note" class="text-muted">Looking for a team.</p>
        <template #actions><slot name="actions" /></template>
      </PostBody>
    </div>
  </article>
</template>
