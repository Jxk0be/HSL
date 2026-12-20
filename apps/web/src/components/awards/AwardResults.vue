<script setup lang="ts">
import { computed } from 'vue'
import AwardWinnerCard from './AwardWinnerCard.vue'
import { voteText, winnersByAward, type AwardGroup, type AwardWinner } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'

/** A season's winners, then how the vote went. */
const props = defineProps<{ winners: AwardWinner[]; groups: AwardGroup[] }>()
const awards = computed(() => winnersByAward(props.winners))
const singles = computed(() => awards.value.filter((a) => a.winners[0]!.category !== 'all_hsl'))
const teams = computed(() => awards.value.filter((a) => a.winners[0]!.category === 'all_hsl'))
const tied = computed(() => props.groups.filter((g) => g.nominees.some((n) => n.result === 'tied')).map((g) => [g.divisionName, g.label].filter(Boolean).join(' ')))
const votes = computed(() =>
  props.groups
    .map((g) => ({ ...g, nominees: g.nominees.filter((n) => n.votes) }))
    .filter((g) => g.nominees.length),
)
</script>

<template>
  <div class="flex flex-col gap-10">
    <p v-if="tied.length" class="chamfer card-accent relative border border-line bg-surface px-4 py-3 text-sm">
      A tie for {{ tied.join(' and ') }}: an Admin decides it, and the reason goes in the audit log.
    </p>
    <section v-if="singles.length" aria-labelledby="aw-winners">
      <h2 id="aw-winners" class="eyebrow-line mb-3 text-muted">Winners</h2>
      <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-5">
        <li v-for="a in singles" :key="a.key" class="min-w-0"><AwardWinnerCard :winner="a.winners[0]!" :label="a.label" /></li>
      </ul>
    </section>
    <section v-for="t in teams" :key="t.key" :aria-label="t.label">
      <h2 class="eyebrow-line mb-3 text-muted">{{ t.label }}</h2>
      <ul class="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <li v-for="w in t.winners" :key="w.name" class="min-w-0"><AwardWinnerCard :winner="w" label="All-HSL" /></li>
      </ul>
    </section>

    <section v-if="votes.length" aria-labelledby="aw-votes">
      <h2 id="aw-votes" class="eyebrow-line mb-3 text-muted">How the vote went</h2>
      <div class="grid grid-cols-1 items-start gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <div v-for="g in votes" :key="g.key" class="chamfer relative border border-line bg-surface p-4">
          <h3 class="font-heading text-xl">{{ g.label }}<span v-if="g.divisionName" class="text-muted"> · {{ g.divisionName }}</span></h3>
          <ol class="mt-2 flex flex-col gap-2 text-sm">
            <li v-for="n in g.nominees" :key="n.id">
              <span class="flex items-baseline justify-between gap-3">
                <span class="min-w-0 truncate" :class="n.result === 'winner' ? 'font-semibold' : 'text-muted'">{{ shortGamertag(n.name) }}<span v-if="n.result === 'winner'" class="sr-only"> (winner)</span></span>
                <span class="tnum shrink-0" :class="n.result === 'winner' ? 'font-bold' : 'text-muted'">{{ voteText(n.votes ?? 0) }}</span>
              </span>
              <span class="mt-1 block h-1 bg-track" aria-hidden="true">
                <span class="block h-full" :class="n.result === 'winner' ? 'bg-brand' : 'bg-line-strong'" :style="{ width: `${((n.votes ?? 0) / (g.nominees[0]!.votes || 1)) * 100}%` }" />
              </span>
            </li>
          </ol>
        </div>
      </div>
    </section>
  </div>
</template>
