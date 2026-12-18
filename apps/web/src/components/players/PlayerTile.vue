<script setup lang="ts">
import { computed } from 'vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import CardStrip from '@/components/cards/CardStrip.vue'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import type { DirectoryPlayer } from '@/composables/useDirectory'
import { formatKd } from '@/lib/leaderboard'
import type { PlayerFacts } from '@/lib/playerDirectory'
import { shortGamertag } from '@/lib/players'
import { rankLabel } from '@/lib/validation/profile'

/** A player on the Players page from 640px up (phones get PlayerRow). The whole tile links to them. */
const props = defineProps<{ player: DirectoryPlayer; facts?: PlayerFacts }>()
const bans = useTeamBans()
const title = computed(() => (props.player.isCaptain ? 'Captain' : props.player.isCoCaptain ? 'Co-captain' : null))
</script>

<template>
  <article class="chamfer relative flex h-full flex-col overflow-hidden border border-line bg-surface hover:border-muted hover:[--chamfer-line:var(--color-muted)]">
    <CardStrip :card="player.callingCard" :avatar-url="player.avatarUrl" />
    <div class="flex flex-1 flex-col p-4">
      <div class="relative -mt-11 flex items-end justify-between gap-2">
        <UiAvatar :src="player.avatarUrl" :name="player.name" size="lg" decorative class="size-14! ring-4 ring-surface" />
        <LevelBadge v-if="facts" :level="facts.level" size="sm" />
      </div>
      <h3 class="mt-3 truncate font-heading text-xl leading-tight">
        <RouterLink
          :to="`/players/${player.id}`"
          class="after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
        >{{ shortGamertag(player.name) }}</RouterLink>
      </h3>
      <p class="mt-1 flex items-center gap-2 text-xs text-muted">
        <BannedTag :ban="bans.playerBan(player.id)" player size="xs" />
        <PlatformBadge :platform="player.platform" />
        <span v-if="facts?.rank" class="truncate"><span class="sr-only">Rank: </span>{{ rankLabel(facts.rank) }}</span>
      </p>
      <p class="mt-3 flex min-h-8 items-center gap-2 text-sm">
        <template v-if="player.team">
          <TeamLogo :tag="player.team.tag" :name="player.team.name" :logo-url="player.team.logoUrl" size="sm" decorative />
          <span class="min-w-0 leading-tight">
            <span class="block truncate font-semibold">{{ player.team.name }}</span>
            <span v-if="title" class="block text-xs text-muted">{{ title }}</span>
          </span>
        </template>
        <span v-else-if="player.isFreeAgent" class="font-semibold text-win">Free agent</span>
        <span v-else class="text-muted">No team</span>
      </p>
      <p class="mt-auto flex items-baseline gap-4 pt-4 text-xs text-muted">
        <template v-if="facts?.season">
          <span><span class="tnum text-lg font-bold text-text">{{ formatKd(facts.season.kd) }}</span> K/D</span>
          <span><span class="tnum text-lg text-text">{{ facts.season.maps }}</span> {{ facts.season.maps === 1 ? 'map' : 'maps' }}</span>
        </template>
        <span v-else class="flex min-h-7 items-center">No league stats yet</span>
      </p>
    </div>
  </article>
</template>
