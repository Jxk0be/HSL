<script setup lang="ts">
import { computed, ref } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import type { AdminTeam, Division } from '@/composables/useSeasonAdmin'
import { useRecusal } from '@/composables/useAdmin'
import { RANGE_RANKS, rangeLabel, rangeProblem } from '@/lib/divisionRanks'
import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'

const props = defineProps<{ divisions: Division[]; teams: AdminTeam[]; canEdit: boolean; busy: boolean }>()
const emit = defineEmits<{
  add: [name: string]
  rename: [id: string, name: string]
  assign: [teamId: string, divisionId: string | null]
  ranks: [id: string, minRank: CodRank | null, maxRank: CodRank | null]
}>()

const newName = ref('')
const renames = ref<Record<string, string>>({})
const options = computed(() => [
  { value: '', label: 'Unassigned' },
  ...props.divisions.map((d) => ({ value: d.id, label: d.name })),
])

/** Rank range edits, per division, until saved. '' = no limit. */
const ranges = ref<Record<string, { min: CodRank | ''; max: CodRank | '' }>>({})
const lowOptions = [{ value: '', label: 'No lower limit' }, ...RANGE_RANKS.map((r) => ({ value: r, label: RANK_LABELS[r] }))]
const highOptions = [{ value: '', label: 'No upper limit' }, ...RANGE_RANKS.map((r) => ({ value: r, label: RANK_LABELS[r] }))]

function draft(d: Division) {
  return ranges.value[d.id] ?? { min: d.minRank ?? '', max: d.maxRank ?? '' }
}
function setDraft(d: Division, side: 'min' | 'max', v: string) {
  ranges.value[d.id] = { ...draft(d), [side]: v as CodRank | '' }
}
function changed(d: Division) {
  const r = ranges.value[d.id]
  return !!r && (r.min !== (d.minRank ?? '') || r.max !== (d.maxRank ?? ''))
}
function problem(d: Division) {
  const r = draft(d)
  return rangeProblem(
    { minRank: r.min || null, maxRank: r.max || null },
    props.divisions.filter((o) => o.id !== d.id),
  )
}
function saveRange(d: Division) {
  const r = draft(d)
  emit('ranks', d.id, r.min || null, r.max || null)
  delete ranges.value[d.id]
}

function add() {
  if (!newName.value.trim()) return
  emit('add', newName.value)
  newName.value = ''
}

/** Staff never place their own team (rule 13.3; Admins are exempt); the database refuses it too. */
const { isRecused } = useRecusal()
</script>

<template>
  <div class="grid grid-cols-1 gap-8 lg:grid-cols-[20rem_1fr]">
    <section aria-labelledby="div-list">
      <h3 id="div-list" class="eyebrow mb-3 text-muted">Divisions</h3>
      <p v-if="divisions.length === 0" class="mb-3 text-sm text-muted">
        No divisions. With 16 or fewer teams you don't need any: everyone plays in one table.
      </p>
      <ul class="flex flex-col gap-3">
        <li v-for="d in divisions" :key="d.id" class="chamfer chamfer-sm relative flex flex-col gap-3 border border-line bg-surface p-3">
          <div class="flex items-end gap-2">
            <UiInput
              :model-value="renames[d.id] ?? d.name"
              :label="`Division tier ${d.tier}`"
              :disabled="!canEdit"
              @update:model-value="(v: string) => (renames[d.id] = v)"
            />
            <UiButton
              v-if="canEdit && renames[d.id] && renames[d.id] !== d.name"
              size="sm"
              variant="secondary"
              :disabled="busy"
              @click="emit('rename', d.id, renames[d.id]!)"
            >
              Rename
            </UiButton>
          </div>
          <div v-if="canEdit" class="grid grid-cols-1 gap-2 sm:grid-cols-2">
            <UiSelect
              :model-value="draft(d).min"
              :label="`Lowest rank in ${d.name}`"
              :options="lowOptions"
              :disabled="busy"
              @update:model-value="(v: string) => setDraft(d, 'min', v)"
            />
            <UiSelect
              :model-value="draft(d).max"
              :label="`Highest rank in ${d.name}`"
              :options="highOptions"
              :disabled="busy"
              @update:model-value="(v: string) => setDraft(d, 'max', v)"
            />
          </div>
          <p v-else class="text-sm text-muted">Ranks: <span class="text-text">{{ rangeLabel(d) }}</span></p>
          <p v-if="canEdit && changed(d) && problem(d)" class="text-sm text-loss" role="alert">{{ problem(d) }}</p>
          <div v-if="canEdit && changed(d)" class="flex justify-end">
            <UiButton size="sm" variant="secondary" :disabled="busy || !!problem(d)" @click="saveRange(d)">Save ranks</UiButton>
          </div>
        </li>
      </ul>
      <p v-if="divisions.length > 0" class="mt-3 text-xs text-muted">
        Ranks decide which division a player's rank belongs in (team approvals and free agent tags use it). A division with no
        limits takes every rank the others don't.
      </p>
      <form v-if="canEdit" class="mt-4 flex items-end gap-2" @submit.prevent="add">
        <UiInput v-model="newName" label="New division" placeholder="Premier" />
        <UiButton type="submit" size="sm" :disabled="busy || !newName.trim()">Add</UiButton>
      </form>
    </section>

    <section aria-labelledby="div-teams">
      <h3 id="div-teams" class="eyebrow mb-3 text-muted">Place teams</h3>
      <UiEmptyState v-if="teams.length === 0" title="No approved teams" description="Approve teams first, then place them here." />
      <ul v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
        <li v-for="t in teams" :key="t.id" class="flex flex-wrap items-center gap-3 px-4 py-2.5">
          <TeamLogo :tag="t.tag" :name="t.name" :logo-url="t.logoUrl" size="sm" decorative />
          <span class="min-w-0 flex-1 truncate text-sm">{{ t.name }}</span>
          <RecusedNotice v-if="isRecused(t.id)" />
          <div v-else class="w-48">
            <UiSelect
              :model-value="t.divisionId ?? ''"
              :label="`Division for ${t.name}`"
              hide-label
              :options="options"
              :disabled="busy || divisions.length === 0"
              @update:model-value="(v: string) => emit('assign', t.id, v || null)"
            />
          </div>
        </li>
      </ul>
    </section>
  </div>
</template>
