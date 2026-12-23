<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useGameData } from '@/composables/useGameData'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useVetoTemplates } from '@/composables/useVeto'
import { SECONDS_MAX, SECONDS_MIN, templateProblem, VETO_FORMATS, type OrderStep } from '@/lib/veto'

/**
 * Map veto setup: which maps can come up in each mode, and per series format the order of bans,
 * picks and sides and the time per turn. An order that can't work can't be saved. Vetoes that are
 * already running keep the order they started with.
 */
const toast = useToast()
const t = useVetoTemplates()
const g = useGameData()
void g.load()
const ready = useReady(() => t.loading.value || g.loading.value)

/** Per series map number: the active mode and its maps. */
const modes = computed(() =>
  g.modes.value
    .filter((m) => m.active && m.seriesSlot)
    .sort((a, b) => a.seriesSlot! - b.seriesSlot!)
    .map((m) => ({
      id: m.id,
      name: m.name,
      slot: m.seriesSlot!,
      maps: g.mapsInMode(m.id).filter((x) => x.active).map((x) => ({ id: x.id, name: x.name, on: !t.outOfPool.value.has(`${x.id}:${m.id}`) })),
    })),
)
const pools = computed(() => new Map(modes.value.map((m) => [m.slot, { name: m.name, pool: m.maps.filter((x) => x.on).length }])))
const modeName = (slot: number) => pools.value.get(slot)?.name ?? `Series map ${slot}`

async function setInPool(mapId: string, modeId: string, on: boolean) {
  const r = await t.setInPool(mapId, modeId, on)
  if (!r.ok) toast.error(r.message)
}

// ---- Order editor ----------------------------------------------------------------------------------
const format = ref<string>(VETO_FORMATS[0].key)
const current = computed(() => VETO_FORMATS.find((f) => f.key === format.value)!)
const steps = ref<OrderStep[]>([])
const seconds = ref('60')
const saved = computed(() => t.templates.value.find((x) => x.key === format.value) ?? null)
const revert = () => {
  steps.value = (saved.value?.steps ?? []).map((s) => ({ ...s }))
  seconds.value = String(saved.value?.seconds ?? 60)
}
watch([format, () => t.loading.value], revert, { immediate: true })
const dirty = computed(() => Boolean(saved.value) && (seconds.value !== String(saved.value!.seconds) || JSON.stringify(steps.value) !== JSON.stringify(saved.value!.steps)))
const problem = computed(() => {
  const n = Number(seconds.value)
  if (!Number.isInteger(n) || n < SECONDS_MIN || n > SECONDS_MAX) return `The time per turn must be ${SECONDS_MIN} to ${SECONDS_MAX} seconds.`
  return templateProblem(current.value.order, steps.value, pools.value)
})

/** One select says the whole turn: "ban:1" (mode), "pick:2" or "side:2" (map number). */
const turnOptions = computed(() => [
  ...[...new Set<number>(current.value.order)].sort((a, b) => a - b).map((slot) => ({ value: `ban:${slot}`, label: `Ban a ${modeName(slot)} map` })),
  ...current.value.order.flatMap((slot, i) => [
    { value: `pick:${i + 1}`, label: `Pick map ${i + 1} (${modeName(slot)})` },
    { value: `last:${i + 1}`, label: `The last ${modeName(slot)} map is map ${i + 1}` },
    { value: `side:${i + 1}`, label: `Choose the side on map ${i + 1}` },
  ]),
])
const turnValue = (s: OrderStep) => `${s.action}:${s.slot ?? s.map}`
function setTurn(i: number, value: string) {
  const [action, n] = value.split(':')
  if (action === 'last') return void (steps.value[i] = { team: null, action, map: Number(n) })
  const team = steps.value[i]!.team ?? 'A'
  steps.value[i] = action === 'ban' ? { team, action, slot: Number(n) } : { team, action: action as 'pick' | 'side', map: Number(n) }
}
function move(i: number, dir: -1 | 1) {
  const list = steps.value
  ;[list[i], list[i + dir]] = [list[i + dir]!, list[i]!]
}
async function save() {
  const r = await t.save(format.value, Number(seconds.value), steps.value)
  if (!r.ok) return void toast.error(r.message)
  revert()
  toast.success(`Veto saved for ${current.value.label}.`)
}
const selectClass = 'h-9 min-w-0 border border-line-strong bg-surface-2 px-2 text-sm focus-visible:outline-2 focus-visible:outline-accent'
</script>

<template>
  <UiLoadGate :ready="ready" size="panel" class="flex flex-col gap-6">
    <p class="text-sm text-muted">
      Before each match the two teams ban and pick maps in this order. Admins turn the veto on or off per season in
      <RouterLink to="/admin/season" class="link">Season settings</RouterLink>.
      {{ t.inUse.value ? 'It’s on for the current season.' : 'It’s off for the current season, so nothing here is used yet.' }}
      Changes apply to vetoes that start after you save.
    </p>

    <section aria-labelledby="veto-pool" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
      <h3 id="veto-pool" class="font-heading text-xl">Maps in the veto</h3>
      <p class="mt-1 text-sm text-muted">Untick a map to keep it out of vetoes. It stays in the mode for 8s.</p>
      <div class="mt-4 grid grid-cols-1 gap-5 sm:grid-cols-3">
        <fieldset v-for="m in modes" :key="m.id">
          <legend class="eyebrow mb-2 text-muted">{{ m.name }}</legend>
          <div class="flex flex-col gap-2">
            <UiCheckbox v-for="x in m.maps" :key="x.id" :model-value="x.on" :label="x.name" :disabled="t.busy.value" @update:model-value="setInPool(x.id, m.id, $event)" />
          </div>
        </fieldset>
      </div>
    </section>

    <section aria-labelledby="veto-order" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
      <h3 id="veto-order" class="mb-3 font-heading text-xl">Order and timer</h3>
      <UiTabs v-model="format" variant="pill" label="Series format" :tabs="VETO_FORMATS.map((f) => ({ value: f.key, label: f.label }))">
        <form class="flex flex-col gap-4 pt-3" @submit.prevent="save">
          <p class="text-sm text-muted">{{ current.hint }}. Team A and Team B are chosen first: by the higher seed, or by a coin flip’s winner while a team hasn’t played yet.</p>
          <ol class="flex flex-col divide-y divide-line border border-line">
            <li v-for="(s, i) in steps" :key="i" class="flex flex-wrap items-center gap-2 px-3 py-2">
              <span class="tnum w-6 text-sm text-muted">{{ i + 1 }}</span>
              <span v-if="s.action === 'last'" class="text-sm text-muted">Nobody</span>
              <select v-else v-model="s.team" :aria-label="`Turn ${i + 1}: team`" :class="selectClass">
                <option value="A">Team A</option>
                <option value="B">Team B</option>
              </select>
              <select :value="turnValue(s)" :aria-label="`Turn ${i + 1}: what they do`" :class="[selectClass, 'order-last basis-full sm:order-none sm:flex-1 sm:basis-auto']" @change="setTurn(i, ($event.target as HTMLSelectElement).value)">
                <option v-for="o in turnOptions" :key="o.value" :value="o.value">{{ o.label }}</option>
              </select>
              <span class="ml-auto flex">
                <button type="button" class="grid size-9 place-items-center text-muted hover:text-text disabled:opacity-30" :disabled="i === 0" :aria-label="`Move turn ${i + 1} up`" @click="move(i, -1)">▲</button>
                <button type="button" class="grid size-9 place-items-center text-muted hover:text-text disabled:opacity-30" :disabled="i === steps.length - 1" :aria-label="`Move turn ${i + 1} down`" @click="move(i, 1)">▼</button>
                <button type="button" class="grid size-9 place-items-center text-muted hover:text-text" :aria-label="`Remove turn ${i + 1}`" @click="steps.splice(i, 1)">×</button>
              </span>
            </li>
          </ol>
          <UiButton class="self-start" size="sm" variant="secondary" @click="steps.push({ team: 'A', action: 'ban', slot: current.order[0] })">Add a turn</UiButton>
          <UiInput v-model="seconds" class="max-w-48" inputmode="numeric" label="Seconds per turn" />
          <p v-if="format === 'bo5_regular'" class="-mt-2 text-sm text-muted">Only used in the preseason. Regular-season vetoes have no clock per turn: they have to be finished 8 hours before the match.</p>
          <p v-if="problem" class="border border-loss/50 bg-loss-soft px-4 py-3 text-sm text-loss" role="status">{{ problem }}</p>
          <PublicLogNotice />
          <div class="flex flex-wrap gap-2">
            <UiButton type="submit" :disabled="!dirty || Boolean(problem)" :loading="t.busy.value">Save</UiButton>
            <UiButton v-if="dirty" variant="ghost" @click="revert">Undo changes</UiButton>
          </div>
        </form>
      </UiTabs>
    </section>
  </UiLoadGate>
</template>
