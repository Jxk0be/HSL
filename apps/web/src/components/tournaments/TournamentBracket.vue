<script setup lang="ts">
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import { bracketRounds, formatText, type TournamentEntry, type TournamentMatch } from '@/lib/tournaments'

/** The single-elimination bracket: a column per round, scrolling sideways when it doesn't fit. */
const props = defineProps<{
  matches: TournamentMatch[]
  entries: Map<string, TournamentEntry>
  myEntryId?: string | null
  /** Shows Enter / Change score under each match. */
  canStaff?: boolean
}>()
const emit = defineEmits<{ score: [match: TournamentMatch] }>()

const rounds = computed(() => bracketRounds(props.matches))
const sides = ['home', 'away'] as const
const team = (m: TournamentMatch, side: 'home' | 'away') => props.entries.get(m[`${side}_entry_id`] ?? '') ?? null
const won = (m: TournamentMatch, side: 'home' | 'away') => Boolean(m.winner_entry_id) && m.winner_entry_id === m[`${side}_entry_id`]
const lost = (m: TournamentMatch, side: 'home' | 'away') => m.status === 'done' && !won(m, side)
const mine = (m: TournamentMatch) => Boolean(props.myEntryId) && (m.home_entry_id === props.myEntryId || m.away_entry_id === props.myEntryId)
function note(m: TournamentMatch): string {
  if (m.status === 'bye') return 'Bye'
  if (m.status === 'disputed') return 'Scores differ'
  if (m.forfeit) return 'Forfeit'
  if (m.status === 'ready' && (m.home_reported || m.away_reported)) return '1 of 2 reported'
  return m.status === 'waiting' ? 'Waiting for teams' : 'Ready to play'
}
const label = (m: TournamentMatch) => `${team(m, 'home')?.name ?? 'TBD'} vs ${team(m, 'away')?.name ?? 'TBD'}`
</script>

<template>
  <div class="-mx-4 overflow-x-auto px-4 pb-2 sm:mx-0 sm:px-0" tabindex="0" role="region" aria-label="Bracket">
    <!-- Two shared rows, so a long format in one round keeps every column's matches lined up. -->
    <ol class="grid auto-cols-[minmax(14rem,1fr)] grid-flow-col grid-rows-[auto_1fr] gap-x-8">
      <li v-for="r in rounds" :key="r.round" class="row-span-2 grid grid-rows-subgrid">
        <div class="mb-3">
          <h3 class="eyebrow-line text-text">{{ r.name }}</h3>
          <p class="mt-1 text-xs text-muted">{{ formatText(r.matches[0]!.modes) }}</p>
        </div>
        <ol class="flex flex-col">
          <li v-for="(m, i) in r.matches" :key="m.id" class="relative flex flex-1 flex-col justify-center gap-1.5 py-2">
            <!-- Lines to the next round: each pair meets halfway in the gap between the columns. -->
            <template v-if="r.matches.length > 1">
              <span class="absolute top-1/2 left-full h-px w-4 bg-line-strong" aria-hidden="true" />
              <span class="absolute left-[calc(100%+1rem)] h-1/2 w-px bg-line-strong" :class="i % 2 ? 'top-0' : 'top-1/2'" aria-hidden="true" />
            </template>
            <span v-if="r.round > 1" class="absolute top-1/2 right-full h-px w-4 bg-line-strong" aria-hidden="true" />
            <div
              class="chamfer chamfer-sm relative border bg-surface"
              :class="[mine(m) ? 'border-text [--chamfer-line:var(--color-text)]' : 'border-line', m.status === 'waiting' ? 'border-dashed' : '']"
              role="group"
              :aria-label="label(m)"
            >
              <p class="border-b border-line px-3 py-1 text-[0.7rem]" :class="m.status === 'disputed' ? 'text-loss' : 'text-faint'">{{ note(m) }}</p>
              <div
                v-for="side in sides"
                :key="side"
                class="flex h-12 items-center gap-2 px-3"
                :class="[side === 'away' ? 'border-t border-line' : '', lost(m, side) ? 'text-faint' : '']"
              >
                <template v-if="team(m, side)">
                  <span class="tnum w-5 text-xs text-muted">{{ team(m, side)!.seed ?? '' }}</span>
                  <TeamLogo :tag="team(m, side)!.tag" :name="team(m, side)!.name" :logo-url="team(m, side)!.logo_url" size="sm" decorative />
                  <span class="min-w-0 flex-1 truncate text-sm" :class="won(m, side) ? 'font-semibold text-text' : ''">{{ team(m, side)!.name }}</span>
                  <span class="tnum text-lg font-bold">{{ m[`${side}_score`] ?? '' }}</span>
                </template>
                <span v-else class="text-sm text-faint">{{ m.status === 'bye' ? 'No opponent' : 'TBD' }}</span>
              </div>
            </div>
            <span v-if="canStaff && ['ready', 'disputed', 'done'].includes(m.status)">
              <UiButton size="sm" :variant="m.status === 'disputed' ? 'primary' : 'secondary'" @click="emit('score', m)">
                {{ m.status === 'done' ? 'Change score' : 'Enter score' }}<span class="sr-only"> for {{ label(m) }}</span>
              </UiButton>
            </span>
          </li>
        </ol>
      </li>
    </ol>
  </div>
</template>
