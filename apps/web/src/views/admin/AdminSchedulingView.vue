<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import DeskMatchCard from '@/components/admin/scheduling/DeskMatchCard.vue'
import DeskTimeModal from '@/components/admin/scheduling/DeskTimeModal.vue'
import ForfeitDrawer from '@/components/admin/scheduling/ForfeitDrawer.vue'
import { useReady } from '@/composables/useReady'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useSchedulingDesk } from '@/composables/useSchedulingDesk'
import { useToast } from '@/composables/useToast'
import { weekLabel } from '@/lib/preseason'
import {
  DESK_STATUS_LABELS,
  currentDeskWeek,
  deskStatus,
  matchesSearch,
  pastDeadline,
  type DeskRow,
  type DeskStatus,
  type ForfeitSide,
} from '@/lib/schedulingDesk'

const toast = useToast()
const { season, loading: seasonLoading } = useActiveSeason()
const desk = useSchedulingDesk(() => season.value?.id)
const ready = useReady(() => seasonLoading.value || desk.loading.value)

// Filters
const week = ref<string>('')
const division = ref<string>('')
const status = ref<DeskStatus | ''>('')
const search = ref('')

const weeks = computed(() => [...new Set(desk.rows.value.filter((r) => r.stage === 'regular').map((r) => r.week))].sort((a, b) => a - b))
const hasPlayoffs = computed(() => desk.rows.value.some((r) => r.stage === 'playoff'))
const weekTabs = computed(() => [
  { value: 'all', label: 'All' },
  ...weeks.value.map((w) => ({ value: String(w), label: weekLabel(w, true) })),
  ...(hasPlayoffs.value ? [{ value: 'playoffs', label: 'Playoffs' }] : []),
])
// Default to the current week once the rows arrive.
watch(
  () => desk.rows.value,
  (rows) => {
    if (week.value || !rows.length) return
    const w = currentDeskWeek(rows)
    const playoff = rows.find((r) => r.week === w)?.stage === 'playoff'
    week.value = w == null ? 'all' : playoff ? 'playoffs' : String(w)
  },
  { immediate: true },
)

const divisions = computed(() => {
  const m = new Map<string, string>()
  for (const r of desk.rows.value) if (r.divisionId) m.set(r.divisionId, r.divisionName ?? 'Division')
  return [...m].map(([value, label]) => ({ value, label }))
})
const statusOptions = (Object.keys(DESK_STATUS_LABELS) as DeskStatus[]).map((value) => ({ value, label: DESK_STATUS_LABELS[value] }))

const filtered = computed(() =>
  desk.rows.value
    .filter((r) => {
      if (week.value === 'playoffs' && r.stage !== 'playoff') return false
      if (week.value && !['all', 'playoffs'].includes(week.value) && (r.stage !== 'regular' || String(r.week) !== week.value)) return false
      if (division.value && r.divisionId !== division.value) return false
      if (status.value && deskStatus(r) !== status.value) return false
      return matchesSearch(r, search.value)
    })
    .sort((a, b) => {
      // Past the deadline first, then whatever needs a time, then by date.
      const rank = (r: DeskRow) => (pastDeadline(r) ? 0 : deskStatus(r) === 'needs_time' ? 1 : deskStatus(r) === 'settled' ? 3 : 2)
      return rank(a) - rank(b) || new Date(a.scheduledAt).getTime() - new Date(b.scheduledAt).getTime()
    }),
)
const counts = computed(() => ({
  needs: desk.rows.value.filter((r) => deskStatus(r) === 'needs_time').length,
  late: desk.rows.value.filter((r) => pastDeadline(r)).length,
}))

// Actions
const selected = ref<DeskRow | null>(null)
const timeMode = ref<'time' | 'deadline'>('time')
const timeOpen = ref(false)
const forfeitOpen = ref(false)

function openTime(r: DeskRow, mode: 'time' | 'deadline') {
  selected.value = r
  timeMode.value = mode
  timeOpen.value = true
}
function openForfeit(r: DeskRow) {
  selected.value = r
  forfeitOpen.value = true
}

async function submitTime(at: string, reason: string, override: boolean) {
  const r = selected.value
  if (!r) return { ok: false, message: 'No match selected.' }
  const res = timeMode.value === 'time' ? await desk.setTime(r.id, at, reason, override) : await desk.extendDeadline(r.id, at, reason)
  if (res.ok) toast.success(timeMode.value === 'time' ? 'Match time set. The bot will post it.' : 'Deadline extended.')
  return res.ok ? { ok: true } : { ok: false, message: res.message }
}
async function submitForfeit(side: ForfeitSide, reason: string) {
  const r = selected.value
  if (!r) return { ok: false, message: 'No match selected.' }
  const res = await desk.forfeit(r.id, side, reason)
  if (res.ok) toast.success(side === 'both' ? 'Double forfeit recorded.' : 'Forfeit recorded.')
  return res.ok ? { ok: true } : { ok: false, message: res.message }
}
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Control center"
      title="Scheduling"
      description="Every match time, proposal and reschedule request. Set a time, give teams more time to agree or record a forfeit; each action is publicly logged and posted in Discord."
    />
    <div class="flex flex-col gap-6 px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <UiEmptyState v-if="!season" title="No season running" description="The desk lists matches once a season has a schedule." />
        <UiEmptyState v-else-if="desk.error.value" title="Couldn't load the desk" :description="desk.error.value" />
        <UiEmptyState
          v-else-if="!desk.rows.value.length"
          title="No matches yet"
          description="Generate the schedule on Season & schedule; regular-season and playoff matches show up here."
        />
        <!-- UiLoadGate wraps its slot in one element, so space the desk's parts here. -->
        <div v-else class="flex flex-col gap-6">
          <p class="text-sm text-muted" aria-live="polite">
            <strong class="tnum text-text">{{ counts.needs }}</strong> {{ counts.needs === 1 ? 'match needs' : 'matches need' }} a time<template v-if="counts.late">,
              <strong class="tnum text-loss">{{ counts.late }}</strong> past the deadline</template>.
          </p>

          <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <UiInput v-model="search" label="Search teams" type="search" placeholder="Name or tag" />
            <UiSelect v-model="status" label="Status" :options="statusOptions" placeholder="All statuses" />
            <UiSelect v-if="divisions.length > 1" v-model="division" label="Division" :options="divisions" placeholder="All divisions" />
          </div>

          <UiTabs v-model="week" :tabs="weekTabs" label="Week" variant="pill">
            <UiEmptyState v-if="!filtered.length" title="No matches" description="Nothing matches these filters." />
            <ul v-else class="flex flex-col gap-3 pt-2">
              <li v-for="r in filtered" :key="r.id">
                <DeskMatchCard
                  :match="r"
                  @set-time="openTime(r, 'time')"
                  @extend="openTime(r, 'deadline')"
                  @forfeit="openForfeit(r)"
                />
              </li>
            </ul>
          </UiTabs>
        </div>
      </UiLoadGate>
    </div>

    <DeskTimeModal v-model="timeOpen" :match="selected" :mode="timeMode" :rows="desk.rows.value" :submit="submitTime" />
    <ForfeitDrawer v-model="forfeitOpen" :match="selected" :submit="submitForfeit" />
  </div>
</template>
