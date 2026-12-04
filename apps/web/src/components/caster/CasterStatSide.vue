<script setup lang="ts">
import { nextTick, ref } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import StatPlayerPicker from './StatPlayerPicker.vue'
import { SIDE_MAX, emptyLine, kd, type Side, type StatLine } from '@/lib/casterStats'
import { parsePastedRow, parseStat } from '@/lib/reporting'
import type { StatPlayerOption } from '@/composables/useCaster'

/**
 * One team's lines on one map: player, kills, deaths, live K/D. Keyboard-first like StatGrid:
 * Enter moves to the next cell, arrows move between rows, and pasting "24 18" (or several lines)
 * fills kills and deaths across and down. A table row from 640px up, a card on phones.
 */
const props = defineProps<{
  matchId: string
  mapNumber: number
  side: Side
  team: { tag: string; name: string }
  roster: StatPlayerOption[]
  taken: Set<string>
  disabled?: boolean
}>()
const lines = defineModel<StatLine[]>({ required: true })
const root = ref<HTMLElement | null>(null)
const invalid = ref(new Set<string>())

const cellId = (row: number, col: number) => `${props.side}:${row}:${col}`
function focusCell(row: number, col: number) {
  const r = Math.max(0, Math.min(lines.value.length - 1, row))
  const el = root.value?.querySelector<HTMLInputElement>(`[data-cell="${cellId(r, col)}"]`)
  el?.focus()
  if (col > 0) el?.select()
}

function update(i: number, patch: Partial<StatLine>) {
  lines.value = lines.value.map((l, j) => (j === i ? { ...l, ...patch } : l))
}

function onNumber(i: number, field: 'kills' | 'deaths', raw: string) {
  const v = parseStat(raw)
  const key = `${i}:${field}`
  const next = new Set(invalid.value)
  if (v === undefined) next.add(key)
  else {
    next.delete(key)
    update(i, { [field]: v })
  }
  invalid.value = next
}

function onKey(e: KeyboardEvent, row: number, col: number) {
  if (e.key === 'Enter') {
    e.preventDefault()
    const flat = row * 3 + col + (e.shiftKey ? -1 : 1)
    if (flat >= 0 && flat < lines.value.length * 3) focusCell(Math.floor(flat / 3), flat % 3)
  } else if (e.key === 'ArrowDown') {
    e.preventDefault()
    focusCell(row + 1, col)
  } else if (e.key === 'ArrowUp') {
    e.preventDefault()
    focusCell(row - 1, col)
  }
}

/** "24 18" fills kills and deaths; several lines fill down. */
function onPaste(e: ClipboardEvent, row: number, col: 1 | 2) {
  const text = e.clipboardData?.getData('text') ?? ''
  const parsed = text.split(/\r?\n/).filter((l) => l.trim() !== '').map(parsePastedRow)
  if (!parsed.length || parsed.some((p) => !p) || (parsed.length === 1 && parsed[0]!.length === 1)) return
  e.preventDefault()
  let next = lines.value
  parsed.forEach((nums, li) => {
    const target = row + li
    if (!nums || target >= next.length) return
    const patch: Partial<StatLine> = {}
    nums.forEach((n, ni) => {
      const field = (['kills', 'deaths'] as const)[col - 1 + ni]
      if (field) patch[field] = n
    })
    next = next.map((l, i) => (i === target ? { ...l, ...patch } : l))
  })
  lines.value = next
}

async function addRow() {
  if (lines.value.length >= SIDE_MAX) return
  lines.value = [...lines.value, emptyLine()]
  await nextTick()
  focusCell(lines.value.length - 1, 0)
}
function removeRow(i: number) {
  lines.value = lines.value.length > 1 ? lines.value.filter((_, j) => j !== i) : [emptyLine()]
}
</script>

<template>
  <section ref="root" :aria-label="`${team.tag} players, map ${mapNumber}`" class="chamfer relative min-w-0 border border-line bg-surface p-3 sm:p-4">
    <h3 class="mb-2 flex items-baseline gap-2">
      <span class="font-heading text-lg">{{ team.tag }}</span>
      <span class="truncate text-sm text-muted">{{ team.name }}</span>
      <span class="eyebrow ml-auto text-faint">{{ side }}</span>
    </h3>
    <div class="hidden grid-cols-[minmax(0,1fr)_4.25rem_4.25rem_3rem_2rem] gap-2 px-1 pb-1 sm:grid" aria-hidden="true">
      <span class="eyebrow text-muted">Player</span>
      <span class="eyebrow text-right text-muted">Kills</span>
      <span class="eyebrow text-right text-muted">Deaths</span>
      <span class="eyebrow text-right text-muted">K/D</span>
      <span />
    </div>
    <ul class="flex flex-col gap-2">
      <li
        v-for="(l, i) in lines"
        :key="i"
        class="grid grid-cols-[1fr_1fr_3rem_2rem] items-center gap-2 border border-line bg-surface-2 p-2 sm:grid-cols-[minmax(0,1fr)_4.25rem_4.25rem_3rem_2rem] sm:border-0 sm:bg-transparent sm:p-1"
      >
        <div class="col-span-4 sm:col-span-1">
          <StatPlayerPicker
            :model-value="{ key: l.key, name: l.name }"
            :match-id="matchId"
            :roster="roster"
            :taken="taken"
            :label="`Map ${mapNumber}, ${team.tag} player ${i + 1}`"
            :cell="cellId(i, 0)"
            @update:model-value="update(i, $event)"
            @picked="focusCell(i, 1)"
            @enter="(shift) => (shift ? focusCell(i - 1, 2) : focusCell(i, 1))"
            @arrow="(d) => d === 'up' && focusCell(i - 1, 0)"
          />
        </div>
        <label class="flex flex-col gap-1 text-xs sm:block">
          <span class="text-muted sm:sr-only">Kills</span>
          <input
            :value="l.kills ?? ''"
            :data-cell="cellId(i, 1)"
            :aria-label="`Map ${mapNumber}, ${l.name || `${team.tag} player ${i + 1}`}, kills`"
            :aria-invalid="invalid.has(`${i}:kills`) || undefined"
            :disabled="disabled"
            inputmode="numeric"
            autocomplete="off"
            class="tnum h-9 w-full border bg-surface-2 px-2 text-right text-sm focus-visible:border-accent focus-visible:outline-2 focus-visible:outline-accent"
            :class="invalid.has(`${i}:kills`) ? 'border-loss' : 'border-line-strong'"
            @input="onNumber(i, 'kills', ($event.target as HTMLInputElement).value)"
            @keydown="onKey($event, i, 1)"
            @paste="onPaste($event, i, 1)"
            @focus="($event.target as HTMLInputElement).select()"
          />
        </label>
        <label class="flex flex-col gap-1 text-xs sm:block">
          <span class="text-muted sm:sr-only">Deaths</span>
          <input
            :value="l.deaths ?? ''"
            :data-cell="cellId(i, 2)"
            :aria-label="`Map ${mapNumber}, ${l.name || `${team.tag} player ${i + 1}`}, deaths`"
            :aria-invalid="invalid.has(`${i}:deaths`) || undefined"
            :disabled="disabled"
            inputmode="numeric"
            autocomplete="off"
            class="tnum h-9 w-full border bg-surface-2 px-2 text-right text-sm focus-visible:border-accent focus-visible:outline-2 focus-visible:outline-accent"
            :class="invalid.has(`${i}:deaths`) ? 'border-loss' : 'border-line-strong'"
            @input="onNumber(i, 'deaths', ($event.target as HTMLInputElement).value)"
            @keydown="onKey($event, i, 2)"
            @paste="onPaste($event, i, 2)"
            @focus="($event.target as HTMLInputElement).select()"
          />
        </label>
        <span class="tnum self-end pb-2 text-right text-sm text-muted sm:self-center sm:pb-0" :aria-label="`K/D ${kd(l.kills, l.deaths)}`">{{ kd(l.kills, l.deaths) }}</span>
        <button
          type="button"
          class="flex size-8 items-center justify-center self-end text-muted hover:text-loss focus-visible:outline-2 focus-visible:outline-accent sm:self-center"
          :aria-label="`Remove row ${i + 1} (${team.tag})`"
          :disabled="disabled"
          @click="removeRow(i)"
        >
          ×
        </button>
      </li>
    </ul>
    <UiButton v-if="lines.length < SIDE_MAX && !disabled" class="mt-2" size="sm" variant="ghost" @click="addRow">Add row</UiButton>
  </section>
</template>
