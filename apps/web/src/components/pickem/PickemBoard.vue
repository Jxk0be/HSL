<script setup lang="ts">
import { computed, ref } from 'vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import type { PickemRow } from '@/composables/usePickem'
import type { BracketTeam } from '@/lib/bracket'
import { useAuthStore } from '@/stores/auth'

/** A pick'em leaderboard. `teams` (playoffs) adds each person's champion pick once it's public. */
const props = defineProps<{ rows: PickemRow[]; teams?: BracketTeam[]; empty: string }>()
const auth = useAuthStore()
const SHORT = 10
const all = ref(false)
const isMe = (r: PickemRow) => r.user_id === auth.user?.id
const shown = computed(() =>
  // Your own row is always there, even far down.
  props.rows
    .filter((r, i) => all.value || i < SHORT || isMe(r))
    .map((r) => ({ ...r, champion: props.teams?.find((t) => t.id === r.champion_team_id) ?? null })),
)
</script>

<template>
  <div class="flex flex-col gap-2">
    <p v-if="!rows.length" class="text-sm text-muted">{{ empty }}</p>
    <ol v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
      <CardBackdrop
        v-for="r in shown"
        :key="r.user_id"
        as="li"
        :card="r.calling_card"
        still
        class="flex items-center gap-2.5 px-3 py-2 text-sm"
        :class="isMe(r) ? 'shadow-[inset_2px_0_0_var(--color-text)]' : ''"
      >
        <span class="tnum w-6 shrink-0" :class="r.rank === 1 ? 'font-bold' : 'text-muted'">{{ r.rank }}</span>
        <UiAvatar :src="r.avatar_url" :name="r.name" size="sm" decorative />
        <span class="min-w-0 flex-1">
          <RouterLink :to="`/players/${r.user_id}`" class="block truncate font-semibold link-hover">
            {{ r.name.split('#')[0] }}<span v-if="isMe(r)" class="sr-only"> (you)</span>
          </RouterLink>
          <span class="tnum text-xs text-muted">{{ r.correct }} of {{ r.decided }} right</span>
        </span>
        <TeamLogo
          v-if="r.champion"
          :tag="r.champion.tag"
          :name="`Picked to win it all: ${r.champion.name}`"
          :logo-url="r.champion.logoUrl"
          :title="`Picked ${r.champion.name} in ${r.final_maps} maps`"
          size="sm"
        />
        <span class="tnum w-8 text-right text-lg font-bold"><span class="sr-only">Points: </span>{{ r.points }}</span>
      </CardBackdrop>
    </ol>
    <UiButton v-if="rows.length > SHORT" size="sm" variant="ghost" class="self-start" @click="all = !all">
      {{ all ? 'Show the top 10' : `Show all ${rows.length}` }}
    </UiButton>
  </div>
</template>
