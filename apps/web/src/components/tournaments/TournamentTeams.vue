<script setup lang="ts">
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import { joinedCount, splitEntries, type Tournament, type TournamentEntry } from '@/lib/tournaments'

/** The registered teams with their players. Before the bracket: who has a spot, the waitlist, and teams still short. */
const props = defineProps<{ tournament: Tournament; entries: TournamentEntry[]; hasBracket: boolean }>()
defineSlots<{ actions?: (p: { entry: TournamentEntry }) => unknown }>()

const groups = computed(() => {
  if (props.hasBracket) {
    return [
      { title: 'In the bracket', hint: '', list: props.entries.filter((e) => e.seed) },
      { title: 'Not in the bracket', hint: '', list: props.entries.filter((e) => !e.seed) },
    ]
  }
  const s = splitEntries(props.entries, props.tournament.max_teams)
  return [
    { title: 'In', hint: `${s.inside.length} of ${props.tournament.max_teams} spots taken`, list: s.inside },
    { title: 'Waitlist', hint: 'They move up when a team drops out', list: s.waitlist },
    { title: 'Still need players', hint: 'A spot is only taken once a team is full', list: s.short },
  ]
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <section v-for="g in groups.filter((x) => x.list.length)" :key="g.title" :aria-label="g.title">
      <h3 class="eyebrow-line mb-3 text-muted">{{ g.title }}<span v-if="g.hint" class="tracking-normal normal-case"> · {{ g.hint }}</span></h3>
      <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <li v-for="e in g.list" :key="e.id" class="chamfer relative flex flex-col gap-3 border border-line bg-surface p-4">
          <div class="flex items-center gap-3">
            <TeamLogo :tag="e.tag" :name="e.name" :logo-url="e.logo_url" size="md" decorative />
            <div class="min-w-0 flex-1">
              <p class="truncate font-semibold">{{ e.name }}</p>
              <p class="text-xs text-muted">
                [{{ e.tag }}] · <template v-if="e.seed">Seed <span class="tnum">{{ e.seed }}</span></template>
                <template v-else><span class="tnum">{{ joinedCount(e) }}/{{ tournament.team_size }}</span> players</template>
              </p>
            </div>
            <slot name="actions" :entry="e" />
          </div>
          <ul class="flex flex-wrap gap-x-3 gap-y-1.5 text-sm">
            <li v-for="p in e.players" :key="p.id" class="flex items-center gap-1.5" :class="p.joined ? '' : 'text-faint'">
              <RouterLink :to="`/players/${p.id}`" class="link-hover">{{ p.name }}</RouterLink>
              <UiBadge v-if="p.id === e.captain_id" variant="accent">C</UiBadge>
              <span v-if="!p.joined" class="text-xs">(invited)</span>
            </li>
          </ul>
        </li>
      </ul>
    </section>
  </div>
</template>
