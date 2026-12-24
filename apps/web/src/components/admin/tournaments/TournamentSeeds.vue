<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { ArrowDown, ArrowUp } from 'lucide-vue-next'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import { mergeSeeds, moveItem, shuffled, type TournamentEntry } from '@/lib/tournaments'

/** Put the teams in seed order, then make the bracket. Top seeds get the byes and meet as late as possible. */
const props = defineProps<{ entries: TournamentEntry[]; remake: boolean; busy: boolean }>()
const emit = defineEmits<{ build: [seeds: string[]] }>()

const order = ref<string[]>([])
watch(() => props.entries.map((e) => e.id), (ids) => (order.value = mergeSeeds(order.value, ids)), { immediate: true })
const teams = computed(() => order.value.flatMap((id) => props.entries.find((e) => e.id === id) ?? []))
const list = ref<HTMLElement | null>(null)
async function move(i: number, by: -1 | 1) {
  const id = order.value[i]
  order.value = moveItem(order.value, i, by)
  // Keep the keyboard on the team that moved.
  await nextTick()
  const row = list.value?.querySelector(`[data-team="${id}"]`)
  const same = row?.querySelector<HTMLButtonElement>(`[data-by="${by}"]:not(:disabled)`)
  ;(same ?? row?.querySelector<HTMLButtonElement>('button:not(:disabled)'))?.focus()
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <ol ref="list" class="chamfer relative divide-y divide-line border border-line bg-surface">
      <li v-for="(e, i) in teams" :key="e.id" :data-team="e.id" class="flex items-center gap-3 px-4 py-2 text-sm">
        <span class="tnum w-6 text-muted">{{ i + 1 }}</span>
        <TeamLogo :tag="e.tag" :name="e.name" :logo-url="e.logo_url" size="sm" decorative />
        <span class="min-w-0 flex-1 truncate font-semibold">{{ e.name }}</span>
        <button type="button" data-by="-1" class="ring-focus flex size-10 items-center justify-center text-muted hover:text-text disabled:opacity-30" :disabled="i === 0" :aria-label="`Move ${e.name} up`" @click="move(i, -1)"><ArrowUp class="size-4" /></button>
        <button type="button" data-by="1" class="ring-focus flex size-10 items-center justify-center text-muted hover:text-text disabled:opacity-30" :disabled="i === teams.length - 1" :aria-label="`Move ${e.name} down`" @click="move(i, 1)"><ArrowDown class="size-4" /></button>
      </li>
    </ol>
    <div class="flex flex-wrap gap-2">
      <UiButton :variant="remake ? 'secondary' : 'accent'" :loading="busy" :disabled="teams.length < 2" @click="emit('build', order)">{{ remake ? 'Make the bracket again' : 'Make the bracket' }}</UiButton>
      <UiButton variant="secondary" :disabled="busy || teams.length < 2" @click="order = shuffled(order)">Shuffle</UiButton>
    </div>
  </div>
</template>
