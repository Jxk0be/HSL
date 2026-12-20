<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import { pollDays, toggleSlot, type Poll, type PollPerson } from '@/lib/availability'
import { formatLeagueTime, formatLocalClock, localTimeZone, LEAGUE_TZ } from '@/lib/time'
import LeagueTime from './LeagueTime.vue'

/** The availability poll itself: best times, then a day's hours with how many from each team can play. */
const props = defineProps<{
  poll: Poll
  home: { id: string; tag: string }
  away: { id: string; tag: string }
  /** The viewer's own answer; null when they only watch (staff, a manager). */
  mine: PollPerson | null
  canPropose?: boolean
  busy?: boolean
}>()
const emit = defineEmits<{ pick: [slots: string[]]; propose: [at: string] }>()

const days = computed(() => pollDays(props.poll))
const day = ref('')
watch(days, (d) => {
  if (!d.includes(day.value)) day.value = d[0] ?? ''
}, { immediate: true })
const hours = computed(() => props.poll.slots.filter((s) => s.day === day.value))
const dayPart = (d: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('en-US', { ...o, timeZone: 'UTC' }).format(new Date(`${d}T00:00:00Z`))
const picked = (at: string) => props.mine?.slots.includes(at) ?? false
const countOn = (d: string) => props.poll.slots.filter((s) => s.day === d && picked(s.at)).length
const elsewhere = localTimeZone() !== LEAGUE_TZ

/** Who can play at a best time, per team. */
const who = (at: string, teamId: string) => props.poll.people.filter((p) => p.teamId === teamId && p.slots.includes(at)).map((p) => p.name).join(', ')
const missing = computed(() => props.poll.people.filter((p) => !p.answered).map((p) => p.name))
</script>

<template>
  <div class="flex flex-col gap-4 text-sm">
    <p class="text-muted">
      <template v-if="mine">Tick every hour you could start. It only helps you find a time: a captain still proposes one and the other accepts.</template>
      <template v-else>Which hours the players can start. Captains still agree on the time themselves.</template>
    </p>

    <fieldset class="min-w-0">
      <legend class="sr-only">Day</legend>
      <div class="grid grid-cols-7 gap-1">
        <button
          v-for="d in days"
          :key="d"
          type="button"
          class="ring-focus relative flex h-14 min-w-0 cursor-pointer flex-col items-center justify-center gap-0.5 border"
          :class="d === day ? 'border-text bg-surface-3' : 'border-line bg-surface-2 text-muted hover:border-muted'"
          :aria-pressed="d === day"
          :aria-label="`${dayPart(d, { weekday: 'long', month: 'long', day: 'numeric' })}${mine ? `, ${countOn(d)} picked` : ''}`"
          @click="day = d"
        >
          <span class="text-[0.6875rem] leading-none font-semibold uppercase" aria-hidden="true">{{ dayPart(d, { weekday: 'short' }) }}</span>
          <span class="tnum text-lg leading-none font-bold" aria-hidden="true">{{ Number(d.slice(8)) }}</span>
          <span v-if="countOn(d)" class="absolute bottom-1 h-0.5 w-4 bg-text" aria-hidden="true" />
        </button>
      </div>
    </fieldset>

    <div role="group" :aria-label="`Start times${day ? ` on ${dayPart(day, { weekday: 'long' })}` : ''}`" class="grid grid-cols-3 gap-1">
      <component
        :is="mine ? 'button' : 'div'"
        v-for="s in hours"
        :key="s.at"
        :type="mine ? 'button' : undefined"
        class="flex min-w-0 flex-col items-center justify-center gap-0.5 border py-2"
        :class="[
          mine && 'ring-focus cursor-pointer',
          picked(s.at) ? 'border-brand bg-brand text-on-brand' : ['border-line-strong bg-surface-2', mine && 'hover:border-muted'],
        ]"
        :aria-pressed="mine ? picked(s.at) : undefined"
        :title="formatLeagueTime(s.at)"
        @click="mine && emit('pick', toggleSlot(mine.slots, s.at))"
      >
        <span class="tnum text-sm font-bold">{{ formatLocalClock(s.at) }}</span>
        <span class="text-xs" :class="picked(s.at) ? '' : s.home || s.away ? 'text-text' : 'text-faint'">
          {{ home.tag }} <span class="tnum">{{ s.home }}</span> · {{ away.tag }} <span class="tnum">{{ s.away }}</span>
        </span>
      </component>
    </div>
    <p v-if="elsewhere" class="-mt-2 text-xs text-muted">Hours in your time, days in Eastern.</p>

    <section v-if="poll.best.length" class="flex flex-col gap-2" aria-label="Best times">
      <h3 class="eyebrow text-muted">Best times</h3>
      <div v-for="b in poll.best" :key="b.at" class="border border-line bg-surface-2 px-3 py-2">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <strong><LeagueTime :iso="b.at" /></strong>
          <UiButton v-if="canPropose" size="sm" variant="secondary" :disabled="busy" @click="emit('propose', b.at)">Propose</UiButton>
        </div>
        <p class="mt-1 text-xs text-muted"><span class="font-semibold text-text">{{ home.tag }}</span> {{ who(b.at, home.id) }}</p>
        <p class="text-xs text-muted"><span class="font-semibold text-text">{{ away.tag }}</span> {{ who(b.at, away.id) }}</p>
      </div>
    </section>
    <p v-else-if="poll.answered.home + poll.answered.away && !poll.slots.some((s) => s.home >= 4 && s.away >= 4)">No time works for 4 on each team yet. Captains, work it out together.</p>

    <p class="text-xs text-muted">
      Answered: {{ home.tag }} <span class="tnum">{{ poll.answered.home }}</span> of <span class="tnum">{{ poll.players.home }}</span> · {{ away.tag }}
      <span class="tnum">{{ poll.answered.away }}</span> of <span class="tnum">{{ poll.players.away }}</span>.
      <template v-if="missing.length">Not yet: {{ missing.join(', ') }}.</template>
    </p>
  </div>
</template>
