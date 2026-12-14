<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { ChevronLeft, ChevronRight } from 'lucide-vue-next'
import {
  formatIn,
  HOURS,
  hourAllowed,
  minuteAllowed,
  MINUTES,
  openingWeek,
  partsOf,
  pickedInstant,
  sameClock,
  snapMinute,
  timeZoneName,
  weekDays,
  weekInRange,
  type HalfDay,
  type PickedTime,
} from '@/lib/timePicker'
import { addDays, LEAGUE_TZ, localTimeZone } from '@/lib/time'

/**
 * Pick a day and a start time: a week of day tiles, then hour, minutes and AM/PM. The model is the
 * instant (null until a day and an hour are picked), so nobody has to convert time zones. `tz` is
 * the zone being picked in: the viewer's own unless given (the staff desk works in Eastern). The
 * summary shows the same moment in the other zone too. Native radios, so arrow keys work.
 */
const props = defineProps<{
  label: string
  min?: Date | null
  max?: Date | null
  tz?: string
  /** id of text that explains the limits. */
  describedby?: string
}>()
const model = defineModel<Date | null>({ default: null })

const id = useId()
const viewerTz = localTimeZone()
const zone = computed(() => props.tz ?? viewerTz)
const range = computed(() => ({ min: props.min, max: props.max }))

const date = ref<string | null>(null)
const hour = ref<number | null>(null)
const minute = ref(0)
const half = ref<HalfDay>('PM')
/** A time that isn't on a quarter hour (a deadline at 11:59 PM) keeps its own minutes tile. */
const oddMinute = ref<number | null>(null)
const week = ref('')

const picked = computed<PickedTime | null>(() =>
  date.value && hour.value !== null ? { date: date.value, hour: hour.value, minute: minute.value, half: half.value } : null,
)
const instant = computed(() => (picked.value ? pickedInstant(picked.value, zone.value) : null))

watch(
  model,
  (at) => {
    if (week.value && (at?.getTime() ?? null) === (instant.value?.getTime() ?? null)) return
    const p = at ? partsOf(at, zone.value) : null
    date.value = p?.date ?? null
    hour.value = p?.hour ?? null
    minute.value = p?.minute ?? 0
    half.value = p?.half ?? 'PM'
    oddMinute.value = p && !(MINUTES as readonly number[]).includes(p.minute) ? p.minute : null
    week.value = openingWeek(date.value, zone.value, range.value)
  },
  { immediate: true },
)

/** Apply a choice; minutes move to the closest one allowed when the day or hour needs it. */
function choose(change: Partial<PickedTime>) {
  if (change.date !== undefined) date.value = change.date
  if (change.hour !== undefined) hour.value = change.hour
  if (change.minute !== undefined) minute.value = change.minute
  if (change.half !== undefined) half.value = change.half
  if (picked.value) minute.value = snapMinute(picked.value, zone.value, range.value).minute
  model.value = instant.value
}

const dayPart = (d: string, o: Intl.DateTimeFormatOptions) =>
  new Intl.DateTimeFormat('en-US', { ...o, timeZone: 'UTC' }).format(new Date(`${d}T00:00:00Z`))
const days = computed(() =>
  weekDays(week.value, zone.value, range.value).map((d) => ({
    ...d,
    name: dayPart(d.date, { weekday: 'short' }),
    number: Number(d.date.slice(8)),
    full: dayPart(d.date, { weekday: 'long', month: 'long', day: 'numeric' }),
  })),
)
const weekTitle = computed(
  () => `${dayPart(week.value, { month: 'short', day: 'numeric' })} – ${dayPart(addDays(week.value, 6), { month: 'short', day: 'numeric' })}`,
)
const hasPrevious = computed(() => weekInRange(addDays(week.value, -7), zone.value, range.value))
const hasNext = computed(() => weekInRange(addDays(week.value, 7), zone.value, range.value))

const hours = computed(() =>
  HOURS.map((h) => ({
    value: h,
    disabled: Boolean(date.value) && !hourAllowed({ date: date.value!, hour: h, minute: 0, half: half.value }, zone.value, range.value),
  })),
)
const minutes = computed(() =>
  [...MINUTES, ...(oddMinute.value === null ? [] : [oddMinute.value])].map((m) => ({
    value: m,
    disabled: Boolean(picked.value) && !minuteAllowed({ ...picked.value!, minute: m }, zone.value, range.value),
  })),
)

/** The same moment for the other side: Eastern for a viewer elsewhere, the viewer's own for staff. */
const other = computed(() => {
  const at = instant.value
  if (!at) return null
  const otherTz = props.tz ? viewerTz : LEAGUE_TZ
  if (sameClock(at, zone.value, otherTz)) return null
  return props.tz ? `${formatIn(at, otherTz)} your time` : `${formatIn(at, otherTz)} ET`
})
const zoneName = computed(() => timeZoneName(zone.value, instant.value ?? new Date()))

const tile =
  'relative flex min-w-0 cursor-pointer select-none items-center justify-center border border-line-strong bg-surface-2 transition-colors hover:border-muted ' +
  'has-[:checked]:border-brand has-[:checked]:bg-brand has-[:checked]:text-on-brand ' +
  'has-[:disabled]:cursor-not-allowed has-[:disabled]:border-line has-[:disabled]:bg-transparent has-[:disabled]:text-faint has-[:disabled]:opacity-50 ' +
  'has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent),inset_0_0_0_4px_var(--color-bg)]'
</script>

<template>
  <div role="group" :aria-labelledby="`${id}-label`" :aria-describedby="describedby" class="flex w-full max-w-md flex-col gap-4">
    <p :id="`${id}-label`" class="font-medium">
      {{ label }} <span class="font-normal text-muted">({{ tz ? '' : 'your time, ' }}{{ zoneName }})</span>
    </p>

    <fieldset class="min-w-0">
      <legend class="sr-only">Day</legend>
      <div class="mb-2 flex h-8 items-center justify-between gap-2">
        <span class="eyebrow text-muted" aria-live="polite">{{ weekTitle }}</span>
        <span v-if="hasPrevious || hasNext" class="flex gap-1">
          <button type="button" class="ring-focus grid size-8 cursor-pointer place-items-center border border-line-strong hover:border-muted disabled:cursor-not-allowed disabled:opacity-35" :disabled="!hasPrevious" aria-label="Previous week" @click="week = addDays(week, -7)">
            <ChevronLeft class="size-4" aria-hidden="true" />
          </button>
          <button type="button" class="ring-focus grid size-8 cursor-pointer place-items-center border border-line-strong hover:border-muted disabled:cursor-not-allowed disabled:opacity-35" :disabled="!hasNext" aria-label="Next week" @click="week = addDays(week, 7)">
            <ChevronRight class="size-4" aria-hidden="true" />
          </button>
        </span>
      </div>
      <div class="grid grid-cols-7 gap-1">
        <label v-for="d in days" :key="d.date" :class="tile" class="h-14 flex-col gap-0.5">
          <input type="radio" :name="`${id}-day`" class="sr-only" :value="d.date" :checked="d.date === date" :disabled="d.disabled" :aria-label="d.full" @change="choose({ date: d.date })" />
          <span class="text-[0.6875rem] font-semibold uppercase leading-none" aria-hidden="true">{{ d.name }}</span>
          <span class="tnum text-lg font-bold leading-none" aria-hidden="true">{{ d.number }}</span>
        </label>
      </div>
    </fieldset>

    <div class="flex flex-col gap-2">
      <fieldset class="min-w-0">
        <legend class="eyebrow mb-2 text-muted">Hour</legend>
        <div class="grid grid-cols-6 gap-1">
          <label v-for="h in hours" :key="h.value" :class="tile" class="tnum h-11 text-sm font-bold">
            <input type="radio" :name="`${id}-hour`" class="sr-only" :value="h.value" :checked="h.value === hour" :disabled="h.disabled" :aria-label="`${h.value} ${half}`" @change="choose({ hour: h.value })" />
            <span aria-hidden="true">{{ h.value }}</span>
          </label>
        </div>
      </fieldset>
      <div class="flex gap-3">
        <fieldset class="min-w-0 flex-1">
          <legend class="sr-only">Minutes</legend>
          <div class="grid auto-cols-fr grid-flow-col gap-1">
            <label v-for="m in minutes" :key="m.value" :class="tile" class="tnum h-11 text-sm font-bold">
              <input type="radio" :name="`${id}-minute`" class="sr-only" :value="m.value" :checked="m.value === minute" :disabled="m.disabled" :aria-label="`${m.value} minutes past`" @change="choose({ minute: m.value })" />
              <span aria-hidden="true">:{{ String(m.value).padStart(2, '0') }}</span>
            </label>
          </div>
        </fieldset>
        <fieldset class="min-w-0 shrink-0">
          <legend class="sr-only">AM or PM</legend>
          <div class="grid grid-cols-2 gap-1">
            <label v-for="p in (['AM', 'PM'] as const)" :key="p" :class="tile" class="h-11 w-11 text-sm font-bold">
              <input type="radio" :name="`${id}-half`" class="sr-only" :value="p" :checked="p === half" @change="choose({ half: p })" />
              <span>{{ p }}</span>
            </label>
          </div>
        </fieldset>
      </div>
    </div>

    <div class="border border-line bg-surface-2 px-3 py-2.5" aria-live="polite">
      <template v-if="instant">
        <p class="font-semibold">{{ formatIn(instant, zone) }} <span class="font-normal text-muted">{{ zoneName }}</span></p>
        <p v-if="other" class="text-xs text-muted">{{ other }}</p>
        <p v-if="!tz" class="text-xs text-muted">Everyone sees this in their own time zone.</p>
      </template>
      <p v-else class="text-muted">{{ date ? 'Now pick an hour.' : hour !== null ? 'Now pick a day.' : 'Pick a day and an hour.' }}</p>
    </div>
  </div>
</template>
