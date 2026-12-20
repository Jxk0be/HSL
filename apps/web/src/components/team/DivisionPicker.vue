<script setup lang="ts">
import { computed, useId, watch } from 'vue'
import { divisionChoices, rangeLabel, type RankedDivision } from '@/lib/divisionRanks'
import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'

/**
 * Create a team: which division it wants to play in (only shown when the season has 2+ divisions).
 * The captain's own rank marks where they belong; divisions below them can't be picked (the database refuses too).
 * `managing`: they don't play, so their rank doesn't count and every division is open.
 */
const props = defineProps<{ divisions: RankedDivision[]; rank: CodRank | null | undefined; managing?: boolean }>()
const model = defineModel<string | null>({ required: true })

// My Team can show two of these (bring a team back, create a team): each needs its own radio group.
const group = useId()
const choices = computed(() => divisionChoices(props.divisions, props.managing ? null : props.rank))
// Unticking "Manage this team" can leave a division picked that they're too high for.
watch(choices, (list) => {
  if (list.some((c) => c.blocked && c.division.id === model.value)) model.value = null
})
</script>

<template>
  <fieldset class="flex flex-col gap-2">
    <legend class="mb-2 text-sm font-semibold text-text">Division</legend>
    <label
      v-for="c in choices"
      :key="c.division.id"
      class="chamfer chamfer-sm relative flex items-start gap-3 border px-4 py-3 text-sm transition-colors"
      :class="[
        c.blocked ? 'cursor-not-allowed border-line opacity-60' : 'cursor-pointer',
        model === c.division.id ? 'border-text bg-surface-2' : 'border-line bg-surface hover:border-line-strong',
      ]"
      :style="{ '--chamfer-line': model === c.division.id ? 'var(--color-text)' : 'var(--color-line)' }"
    >
      <input
        v-model="model"
        type="radio"
        :name="group"
        class="mt-1 accent-[var(--color-text)]"
        :value="c.division.id"
        :disabled="c.blocked"
      />
      <span class="min-w-0 flex-1">
        <span class="font-semibold text-text">{{ c.division.name }}</span>
        <span class="text-muted"> · {{ rangeLabel(c.division) }}</span>
        <span v-if="c.fits" class="block text-xs text-muted">Your rank ({{ RANK_LABELS[rank!] }}) belongs here.</span>
        <span v-else-if="c.blocked" class="block text-xs text-muted">You're above this division's ranks.</span>
      </span>
    </label>
    <p class="text-xs text-muted">League Staff check every roster when they approve teams and can move a team to the right division.<template v-if="managing"> A manager's rank doesn't count.</template></p>
  </fieldset>
</template>
