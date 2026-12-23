<script setup lang="ts">
import { computed, reactive, watch } from 'vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import type { Database } from '@/types/database'
import type { SeasonPatch, SeasonStatus } from '@/composables/useSeasonAdmin'
import { NIGHTS, toZoned, zonedToUtc, type Night } from '@/lib/time'

type Season = Database['public']['Tables']['seasons']['Row']

const props = defineProps<{ season: Season; readonly: boolean; busy: boolean }>()
const emit = defineEmits<{ save: [patch: SeasonPatch]; banner: [file: File] }>()

function onBanner(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  if (file) emit('banner', file)
  input.value = ''
}

const form = reactive({
  name: '',
  status: 'draft' as SeasonStatus,
  signupsOpen: '',
  startsOn: '',
  regularWeeks: '8',
  matchesPerWeek: '2',
  nights: [] as Night[],
  matchTime: '21:00',
  teamScheduling: true,
  integrityEnabled: true,
  mapVeto: true,
  availabilityPoll: true,
  applications: true,
  playByTime: '19:00',
  rosterLock: '',
  playoffTeams: '8',
  prize: '',
})

const tz = () => props.season.timezone

watch(
  () => props.season,
  (s) => {
    form.name = s.name
    form.status = s.status
    form.signupsOpen = s.signups_open_at ? toZoned(s.signups_open_at, s.timezone).date : ''
    form.startsOn = s.starts_on ?? ''
    form.regularWeeks = String(s.regular_weeks)
    form.matchesPerWeek = String(s.matches_per_week)
    form.nights = [...s.match_nights] as Night[]
    form.matchTime = s.match_time.slice(0, 5)
    form.teamScheduling = s.team_scheduling
    form.integrityEnabled = s.integrity_enabled
    form.mapVeto = s.map_veto_enabled
    form.availabilityPoll = s.availability_poll_enabled
    form.applications = s.team_applications_required
    form.playByTime = s.play_by_time.slice(0, 5)
    form.rosterLock = s.roster_lock_at ? toZoned(s.roster_lock_at, s.timezone).date : ''
    form.playoffTeams = String(s.playoff_teams)
    form.prize = s.prize_text ?? ''
  },
  { immediate: true },
)

function toggleNight(n: Night, on: boolean) {
  form.nights = on ? [...new Set([...form.nights, n])] : form.nights.filter((x) => x !== n)
}

// Complete is set only by End season (admin_end_season), and an ended season stays ended.
const statusOptions = computed<{ value: SeasonStatus; label: string }[]>(() =>
  props.season.status === 'complete'
    ? [{ value: 'complete', label: 'Complete' }]
    : [
        { value: 'draft', label: 'Draft (hidden)' },
        { value: 'signups', label: 'Signups open' },
        { value: 'regular', label: 'Regular season' },
        { value: 'playoffs', label: 'Playoffs' },
      ],
)
const playoffOptions = [4, 8, 16].map((n) => ({ value: String(n), label: `Top ${n}` }))
const nightLabel: Record<Night, string> = { mon: 'Mon', tue: 'Tue', wed: 'Wed', thu: 'Thu', fri: 'Fri', sat: 'Sat', sun: 'Sun' }

function submit() {
  emit('save', {
    name: form.name.trim(),
    status: form.status,
    signups_open_at: form.signupsOpen ? zonedToUtc(form.signupsOpen, '00:00', tz()).toISOString() : null,
    starts_on: form.startsOn || null,
    regular_weeks: Number(form.regularWeeks),
    matches_per_week: Number(form.matchesPerWeek),
    match_nights: NIGHTS.filter((n) => form.nights.includes(n)),
    match_time: `${form.matchTime}:00`,
    team_scheduling: form.teamScheduling,
    integrity_enabled: form.integrityEnabled,
    map_veto_enabled: form.mapVeto,
    availability_poll_enabled: form.availabilityPoll,
    team_applications_required: form.applications,
    play_by_time: `${form.playByTime}:00`,
    roster_lock_at: form.rosterLock ? zonedToUtc(form.rosterLock, '23:59', tz()).toISOString() : null,
    playoff_teams: Number(form.playoffTeams),
    prize_text: form.prize.trim() || null,
  })
}
</script>

<template>
  <form class="flex flex-col gap-6" @submit.prevent="submit">
    <p v-if="readonly" class="border border-line-strong bg-surface-2 px-4 py-3 text-sm text-muted">
      Only Admins can change season settings. You can view them here.
    </p>
    <fieldset :disabled="readonly" class="contents">
      <div class="grid grid-cols-1 gap-5 sm:grid-cols-2">
        <UiInput v-model="form.name" label="Season name" required />
        <UiSelect v-model="form.status" label="Status" :options="statusOptions" :hint="season.status === 'complete' ? 'This season has ended.' : 'Only one season can be in signups, regular season or playoffs. To end the season, use End season above.'" :disabled="season.status === 'complete'" />
        <UiInput v-model="form.signupsOpen" type="date" label="Signups open" hint="Eastern Time." />
        <UiInput v-model="form.startsOn" type="date" label="Regular season starts" hint="Week 1 starts on the Monday of this week." />
        <UiInput v-model="form.regularWeeks" type="number" label="Regular season weeks" />
        <UiInput v-model="form.matchesPerWeek" type="number" label="Matches per week" />
        <UiInput
          v-if="form.teamScheduling"
          v-model="form.playByTime"
          type="time"
          label="Latest start, Sunday (ET)"
          hint="Each week's matches have to start by this time on Sunday. Teams agree on times by Wednesday 5 PM."
        />
        <UiInput v-else v-model="form.matchTime" type="time" label="Match time (ET)" :hint="`Time zone: ${season.timezone}`" />
        <UiInput v-model="form.rosterLock" type="date" label="Roster lock" hint="Rosters lock at 11:59 PM ET on this date." />
        <UiSelect v-model="form.playoffTeams" label="Playoff teams" :options="playoffOptions" />
      </div>
      <div>
        <p class="eyebrow mb-2 text-muted">Season banner</p>
        <div class="flex flex-col gap-3 sm:flex-row sm:items-start">
          <div class="chamfer texture-crack relative aspect-video w-full max-w-sm overflow-hidden border border-line bg-surface-2">
            <img v-if="season.banner_url" :src="season.banner_url" alt="Current season banner" class="size-full object-cover" />
          </div>
          <div class="flex flex-col gap-2 text-sm text-muted">
            <p>Shown at the top of the season page. Use a wide 16:9 image; it's converted to WebP (1920px max).</p>
            <div v-if="!readonly" class="flex flex-wrap gap-2">
              <label class="inline-flex h-11 cursor-pointer items-center border border-line bg-chip px-4 font-heading text-sm tracking-wide text-text uppercase hover:border-line-strong focus-within:outline-2 focus-within:outline-accent">
                {{ season.banner_url ? 'Replace banner' : 'Upload banner' }}
                <input type="file" accept="image/png,image/jpeg,image/webp" class="sr-only" :disabled="busy" @change="onBanner" />
              </label>
              <UiButton v-if="season.banner_url" variant="ghost" :disabled="busy" @click="emit('save', { banner_url: null })">Remove</UiButton>
            </div>
          </div>
        </div>
      </div>
      <UiCheckbox
        v-model="form.integrityEnabled"
        label="Player Integrity reviews"
        description="Flag players far above or below their division for the Integrity Director (hourly, #integrity). Off for Season 1: the tab shows Coming soon."
        :disabled="readonly"
      />
      <UiCheckbox
        v-model="form.mapVeto"
        label="Map veto"
        description="The captains ban and pick maps and choose sides. In the regular season it opens as soon as a match has a time and must be finished 8 hours before it; preseason and playoff vetoes start at check-in. Set the orders and maps under Modes & maps. Off for Season 1."
        :disabled="readonly"
      />
      <UiCheckbox
        v-model="form.applications"
        label="Team applications"
        description="At 4 players, the captain or the manager fills out a written application, and Staff can't approve the team without it. Off: teams are approved from their roster alone."
        :disabled="readonly"
      />
      <UiCheckbox
        v-model="form.availabilityPoll"
        label="Availability poll"
        description="When a match's week starts, both teams can tick the hours they can play, in the matchup channel or on the match page. It only suggests times and never counts as proposing one."
        :disabled="readonly"
      />
      <UiCheckbox
        v-model="form.teamScheduling"
        label="Teams schedule their own matches"
        description="The schedule only sets each week's pairings. Every Monday the bot opens a channel per matchup and the two teams agree on a time with /schedule. Turn off for fixed match nights."
        :disabled="readonly"
      />
      <div v-if="!form.teamScheduling">
        <p class="eyebrow mb-2 text-muted">Match nights</p>
        <div class="flex flex-wrap gap-4">
          <UiCheckbox
            v-for="n in NIGHTS"
            :key="n"
            :model-value="form.nights.includes(n)"
            :label="nightLabel[n]"
            :disabled="readonly"
            @update:model-value="(v: boolean) => toggleNight(n, v)"
          />
        </div>
      </div>
    </fieldset>
    <div v-if="!readonly">
      <UiButton type="submit" :loading="busy">Save season</UiButton>
    </div>
  </form>
</template>
