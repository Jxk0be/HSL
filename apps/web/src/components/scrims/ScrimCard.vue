<script setup lang="ts">
import { computed } from 'vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import type { Scrim } from '@/lib/scrims'

/** One scrim: who, when, the format and the note. Buttons go in the default slot. */
const props = defineProps<{ scrim: Scrim }>()
const teams = computed(() => [props.scrim.team, props.scrim.opponent].filter((t) => t !== null))
</script>

<template>
  <article class="chamfer flex h-full flex-col gap-4 border border-line bg-surface p-5">
    <div class="flex items-start justify-between gap-3">
      <div>
        <p class="font-heading text-2xl leading-tight"><LeagueTime :iso="scrim.starts_at" /></p>
        <p class="mt-1 text-sm text-muted">Best of {{ scrim.best_of }}</p>
      </div>
      <UiBadge :variant="scrim.status === 'set' ? 'win' : 'outline'">{{ scrim.status === 'set' ? 'Set' : 'Open' }}</UiBadge>
    </div>
    <ul class="flex flex-col gap-2">
      <li v-for="t in teams" :key="t.id" class="flex items-center gap-3">
        <TeamLogo :tag="t.tag" :name="t.name" :logo-url="t.logo_url" size="sm" decorative />
        <div class="min-w-0">
          <RouterLink :to="`/teams/${t.id}`" class="link-hover block truncate font-medium">{{ t.name }}</RouterLink>
          <p class="text-xs text-muted">[{{ t.tag }}]<template v-if="t.division"> · {{ t.division }}</template></p>
        </div>
      </li>
    </ul>
    <p v-if="scrim.note" class="text-sm wrap-anywhere text-muted">{{ scrim.note }}</p>
    <div v-if="$slots.default" class="mt-auto flex flex-wrap items-center justify-end gap-2">
      <slot />
    </div>
  </article>
</template>
