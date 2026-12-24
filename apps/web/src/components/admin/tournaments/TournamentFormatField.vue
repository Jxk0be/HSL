<script setup lang="ts">
import { computed, ref } from 'vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { allModes, formatKind, resizeFormat, SERIES_LENGTHS } from '@/lib/tournaments'

/** One part of the bracket: how many maps, and one mode, every mode in turn, or a mode per map. */
const props = defineProps<{ label: string; rotation: string[] }>()
const modes = defineModel<string[]>({ required: true })

const lengths = SERIES_LENGTHS.map((n) => ({ value: n as number, label: `Best of ${n}` }))
/** Stays on "map by map" while the picks happen to match one of the other choices. */
const perMap = ref(false)
const choice = computed(() => {
  const k = formatKind(modes.value, props.rotation)
  if (modes.value.length > 1 && (perMap.value || k.kind === 'custom')) return 'custom'
  return k.kind === 'one' ? `mode:${k.mode}` : k.kind
})
// A mode retired since stays selectable where it's already used.
const names = computed(() => [...new Set([...props.rotation, ...modes.value])])
const choices = computed(() => [
  ...(modes.value.length > 1 && props.rotation.length > 1 ? [{ value: 'all', label: 'All modes' }] : []),
  ...names.value.map((n) => ({ value: `mode:${n}`, label: modes.value.length > 1 ? `${n} only` : n })),
  ...(modes.value.length > 1 ? [{ value: 'custom', label: 'Pick map by map' }] : []),
])
const modeOptions = computed(() => names.value.map((n) => ({ value: n, label: n })))

function setLength(n: number | '') {
  if (n) modes.value = resizeFormat(modes.value, n, props.rotation)
}
function setChoice(c: string) {
  perMap.value = c === 'custom'
  if (c === 'all') modes.value = allModes(props.rotation, modes.value.length)
  else if (c.startsWith('mode:')) modes.value = modes.value.map(() => c.slice(5))
}
const setMap = (i: number, mode: string) => (modes.value = modes.value.map((m, n) => (n === i ? mode : m)))
</script>

<template>
  <fieldset class="border border-line p-4">
    <legend class="px-1 text-sm font-semibold">{{ label }}</legend>
    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <UiSelect :model-value="modes.length" label="Series" :options="lengths" @update:model-value="setLength" />
      <UiSelect :model-value="choice" label="Modes" :options="choices" @update:model-value="setChoice" />
    </div>
    <div v-if="choice === 'custom'" class="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-3">
      <UiSelect v-for="(m, i) in modes" :key="i" :model-value="m" :label="`Map ${i + 1}`" :options="modeOptions" @update:model-value="(v) => setMap(i, v)" />
    </div>
    <p v-else-if="choice === 'all'" class="mt-3 text-xs text-muted">{{ modes.join(' → ') }}</p>
  </fieldset>
</template>
