<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import CasterStatSide from '@/components/caster/CasterStatSide.vue'
import ScoreboardReadPanel from '@/components/caster/ScoreboardReadPanel.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useMatchDetail } from '@/composables/useMatches'
import { refreshServerMembers, searchStatPlayers, useCasterSheet, type StatPlayerOption } from '@/composables/useCaster'
import { useScoreboardRead } from '@/composables/useScoreboardRead'
import { useReady } from '@/composables/useReady'
import { useMatchVeto } from '@/composables/useVeto'
import { useMatchCheckins } from '@/composables/useCheckins'
import { uncheckedOnSheet } from '@/lib/checkin'
import { useToast } from '@/composables/useToast'
import { ACCEPTED_IMAGE_TYPES } from '@/lib/image'
import { weekLabel } from '@/lib/preseason'
import {
  MAX_SHEET_SHOTS,
  NOTES_MAX,
  emptySheetMap,
  fromStoredSheet,
  isNewPlayer,
  mapHasStats,
  sheetMapCount,
  sheetWarnings,
  validateSheet,
  type Sheet,
} from '@/lib/casterStats'

/**
 * Caster stat sheet for one match: a tab per map (mode, map and score from the confirmed result),
 * two columns of up to 4 players, scoreboard screenshots, notes. Saving replaces the whole sheet.
 * Drafts autosave on this device until saved.
 */
const route = useRoute()
const toast = useToast()
const matchId = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))

const detail = useMatchDetail(matchId)
const stored = useCasterSheet(matchId)
const ready = useReady(() => detail.loading.value || stored.loading.value)
const match = computed(() => detail.match.value)

// Players: both rosters up front (the picker searches everyone else as you type).
const roster = ref<StatPlayerOption[]>([])
async function loadRoster() {
  if (matchId.value) roster.value = await searchStatPlayers(matchId.value, null)
}
watch(matchId, loadRoster, { immediate: true })
const rosterFor = (teamId: string | undefined) => roster.value.filter((o) => o.teamId === teamId)

const confirmed = computed(() => match.value?.status === 'confirmed')
const resultMaps = computed(() => detail.maps.value.length)
/** 3, or 5 for the playoff final. */
const maxMaps = computed(() => match.value?.bestOf ?? 3)

// ---- Form state and draft -------------------------------------------------------------------
const form = ref<Sheet | null>(null)
const draftKey = computed(() => (matchId.value ? `hal:caster-draft:${matchId.value}` : ''))
const restoredDraft = ref(false)
let initialised = ''

function mapCountFor(stats: number) {
  return Math.min(maxMaps.value, Math.max(confirmed.value ? resultMaps.value : maxMaps.value, stats, 1))
}

function readDraft(): Sheet | null {
  try {
    const raw = draftKey.value ? localStorage.getItem(draftKey.value) : null
    return raw ? (JSON.parse(raw) as Sheet) : null
  } catch {
    return null
  }
}
function clearDraft() {
  try {
    if (draftKey.value) localStorage.removeItem(draftKey.value)
  } catch {
    /* storage unavailable */
  }
}

function initForm(useDraft = true) {
  const s = stored.sheet.value
  if (!s || !match.value) return
  const base = fromStoredSheet(s, 0, maxMaps.value)
  const fresh = fromStoredSheet(s, mapCountFor(sheetMapCount(base)), maxMaps.value)
  const draft = useDraft ? readDraft() : null
  restoredDraft.value = Boolean(draft && JSON.stringify(draft) !== JSON.stringify(fresh))
  form.value = restoredDraft.value && draft ? draft : fresh
  initialised = matchId.value ?? ''
}
watch([() => stored.sheet.value, match], () => {
  if (initialised !== matchId.value) initForm()
})

let saveTimer: ReturnType<typeof setTimeout> | undefined
watch(
  form,
  (f) => {
    if (!f || !editable.value) return
    clearTimeout(saveTimer)
    saveTimer = setTimeout(() => {
      try {
        localStorage.setItem(draftKey.value, JSON.stringify(f))
      } catch {
        /* storage full or blocked: drafts are a convenience */
      }
    }, 400)
  },
  { deep: true },
)
onBeforeUnmount(() => clearTimeout(saveTimer))

function discardDraft() {
  board.clear()
  clearDraft()
  initForm(false)
  toast.success('Draft discarded. Showing the saved sheet.')
}

// ---- Permissions ----------------------------------------------------------------------------
const recused = computed(() => stored.sheet.value?.recused === true)
const editable = computed(() => stored.sheet.value?.canEdit === true && !recused.value)
// Open once the match has started, or as soon as it has a score (Staff may enter the score for a
// match the teams never agreed a time for; caster_save_stats allows the same).
const started = computed(() =>
  Boolean(match.value && ((!match.value.timeTbd && new Date(match.value.scheduledAt).getTime() <= Date.now()) || resultMaps.value > 0)),
)
const noStats = computed(() => ['forfeit', 'cancelled'].includes(match.value?.status ?? ''))

// ---- Tabs -----------------------------------------------------------------------------------
const tab = ref('1')
const tabs = computed(() =>
  (form.value?.maps ?? []).map((m) => ({ value: String(m.number), label: `Map ${m.number}${mapHasStats(m) ? ' ✓' : ''}` })),
)
const current = computed(() => form.value?.maps.find((m) => String(m.number) === tab.value) ?? null)
/** Maps known from the veto before there's a result. */
const { veto } = useMatchVeto(matchId, null)
const vetoFor = (n: number) => veto.value?.lineup.find((l) => l.number === n) ?? null
const resultFor = (n: number) => detail.maps.value.find((m) => m.number === n) ?? null
const takenOn = (n: number) => {
  const m = form.value?.maps.find((x) => x.number === n)
  return new Set([...(m?.home ?? []), ...(m?.away ?? [])].map((l) => l.key).filter(Boolean))
}
const flagged = computed(() => Boolean(form.value && confirmed.value && sheetMapCount(form.value) > resultMaps.value))

function addMap() {
  const f = form.value
  if (!f || f.maps.length >= maxMaps.value) return
  const n = f.maps.length + 1
  f.maps.push(emptySheetMap(n))
  tab.value = String(n)
}

// ---- Screenshots ----------------------------------------------------------------------------
const uploading = ref(false)
async function onFiles(e: Event) {
  const input = e.target as HTMLInputElement
  const m = current.value
  const files = Array.from(input.files ?? []).filter((f) => ACCEPTED_IMAGE_TYPES.includes(f.type))
  input.value = ''
  if (!m || !files.length) return
  const room = MAX_SHEET_SHOTS - m.screenshots.length
  if (room <= 0) return void toast.error(`At most ${MAX_SHEET_SHOTS} screenshots per map.`)
  uploading.value = true
  const r = await stored.upload(m.number, files.slice(0, room))
  uploading.value = false
  m.screenshots = [...m.screenshots, ...r.paths]
  if (r.failed) toast.error(`${r.failed} screenshot${r.failed === 1 ? '' : 's'} didn’t upload. Try again.`)
}
function removeShot(path: string) {
  const m = current.value
  if (m) m.screenshots = m.screenshots.filter((p) => p !== path)
}

// ---- Read a screenshot into the sheet ---------------------------------------------------------
const board = useScoreboardRead({
  matchId,
  form,
  result: detail.maps,
  teams: () =>
    match.value && {
      home: { tag: match.value.home.tag, name: match.value.home.name, roster: rosterFor(match.value.home.id) },
      away: { tag: match.value.away.tag, name: match.value.away.name, roster: rosterFor(match.value.away.id) },
    },
})
async function readShot(path: string) {
  const m = current.value
  if (!m) return
  const r = await board.read(m.number, path)
  if (!r.ok) return void toast.error(r.message)
  toast.success(`Map ${m.number} filled in. Check it against the screenshot, then save.`)
}

// ---- Save -----------------------------------------------------------------------------------
const showIssues = ref(false)
const issues = computed(() => (form.value ? validateSheet(form.value, maxMaps.value) : []))
const issuesFor = (n: number) => (showIssues.value ? issues.value.filter((i) => i.map === n).map((i) => i.message) : [])
const warnings = computed(() => (form.value ? sheetWarnings(form.value, { home: match.value?.home.tag ?? 'Home', away: match.value?.away.tag ?? 'Away' }) : []))
/** Only checked-in players may play. Saving tells Staff, so nobody has to report it. */
const checkins = useMatchCheckins(match, true)
const unchecked = computed(() => {
  const m = match.value
  const s = checkins.state.value
  return m && s && form.value && roster.value.length ? uncheckedOnSheet(form.value, m, roster.value, s.mayPlay) : []
})
const saving = ref(false)
/** People typed in by name since the last save. */
const addedNames = computed(() => [
  ...new Map((form.value?.maps ?? []).flatMap((m) => [...m.home, ...m.away]).filter((l) => isNewPlayer(l.key)).map((l) => [l.key, l.name])).values(),
])

async function save() {
  if (!form.value) return
  showIssues.value = true
  if (issues.value.length) {
    const first = issues.value[0]!
    if (first.map) tab.value = String(first.map)
    toast.error('Fix the highlighted problems first.')
    return
  }
  saving.value = true
  const r = await stored.save(form.value)
  saving.value = false
  if (!r.ok) return void toast.error(r.message)
  board.clear()
  clearDraft()
  restoredDraft.value = false
  initForm(false)
  showIssues.value = false
  toast.success(r.value.lines ? `Saved ${r.value.lines} player lines.${confirmed.value ? ' They count on the leaderboard now.' : ' They count once the result is confirmed.'}` : 'Sheet cleared.')
}

const refreshing = ref(false)
async function refreshMembers() {
  refreshing.value = true
  const r = await refreshServerMembers()
  refreshing.value = false
  if (!r.ok) return void toast.error(r.message)
  toast.success(`Member list refreshed (${r.value} people in the server).`)
}
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Caster section · Stats"
      :title="match ? `${match.home.tag} vs ${match.away.tag}` : 'Match stats'"
      :pending="!match"
      :description="match ? `${weekLabel(match.week)} · ${match.home.name} vs ${match.away.name}` : undefined"
    />
    <div class="flex flex-col gap-6 px-4 py-6 sm:px-6">
      <RouterLink to="/caster#stats" class="link self-start text-sm">← Back to the Caster section</RouterLink>

      <UiLoadGate :ready="ready">
        <UiEmptyState v-if="!match || stored.error.value" title="Match not found" :description="stored.error.value ?? 'Check the link, or open the match from the Caster section.'" />
        <UiEmptyState v-else-if="noStats" title="No stats for this match" :description="`This match was ${match.status === 'forfeit' ? 'forfeited' : 'canceled'}, so there's nothing to enter.`" />
        <UiEmptyState v-else-if="!started" title="Not started yet" description="Stats open once the match has started or has a score." />
        <template v-else-if="form">
          <!-- Status line -->
          <div class="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
            <UiBadge v-if="confirmed">Result confirmed</UiBadge>
            <UiBadge v-else>Awaiting result</UiBadge>
            <span class="text-muted">Starts <LeagueTime :iso="match.scheduledAt" /></span>
            <span v-if="stored.sheet.value?.claimedBy" class="text-muted">Caster: {{ stored.sheet.value.claimedBy }}</span>
            <span v-if="stored.sheet.value?.enteredBy" class="text-muted">
              Entered by {{ stored.sheet.value.enteredBy }}<template v-if="stored.sheet.value.savedAt">, <LeagueTime :iso="stored.sheet.value.savedAt" /></template>
            </span>
            <UiButton class="ml-auto" size="sm" variant="ghost" :loading="refreshing" @click="refreshMembers">Refresh members</UiButton>
          </div>

          <RecusedNotice v-if="recused" />
          <p v-else-if="!editable" class="card-accent chamfer relative border border-line bg-surface px-4 py-3 text-sm">
            Another caster has this match, so the sheet is read-only for you. Ask them, or Admin/Staff, to make changes.
          </p>
          <p v-if="restoredDraft" class="chamfer relative flex flex-wrap items-center gap-3 border border-line bg-surface px-4 py-3 text-sm">
            Restored your unsaved draft from this device.
            <UiButton size="sm" variant="ghost" @click="discardDraft">Discard draft</UiButton>
          </p>
          <p v-if="flagged" class="chamfer relative border border-loss/50 bg-loss-soft px-4 py-3 text-sm text-loss" role="alert">
            This sheet has stats for {{ sheetMapCount(form) }} maps but the confirmed result has {{ resultMaps }}. Clear the extra map.
          </p>

          <UiTabs v-model="tab" :tabs="tabs" label="Maps">
            <div v-if="current" class="flex flex-col gap-4 pt-4">
              <p class="flex flex-wrap items-baseline gap-x-3 text-sm">
                <template v-if="resultFor(current.number)">
                  <span class="font-heading text-lg">{{ resultFor(current.number)!.mode }}</span>
                  <span>{{ resultFor(current.number)!.map }}</span>
                  <span class="tnum text-muted">{{ match.home.tag }} {{ resultFor(current.number)!.homeScore ?? '–' }} – {{ resultFor(current.number)!.awayScore ?? '–' }} {{ match.away.tag }}</span>
                </template>
                <template v-else-if="!confirmed && vetoFor(current.number)">
                  <span class="font-heading text-lg">{{ vetoFor(current.number)!.mode }}</span>
                  <span>{{ vetoFor(current.number)!.map }}</span>
                  <span class="text-muted">From the map veto · awaiting result</span>
                </template>
                <span v-else class="text-muted">{{ confirmed ? 'Not in the confirmed result' : 'Awaiting result' }}</span>
              </p>
              <ul v-if="issuesFor(current.number).length" class="flex flex-col gap-1 border border-loss/50 bg-loss-soft px-4 py-3 text-sm text-loss">
                <li v-for="msg in issuesFor(current.number)" :key="msg">{{ msg }}</li>
              </ul>
              <section v-if="editable || current.screenshots.length" :aria-labelledby="`shots-${current.number}`" class="chamfer relative border border-line bg-surface p-4">
                <h3 :id="`shots-${current.number}`" class="eyebrow-line text-muted" :class="editable ? 'mb-1.5' : 'mb-3'">Scoreboard screenshots (optional)</h3>
                <p v-if="editable" class="mb-3 text-sm text-muted">
                  Add one and press Read to fill in the players, kills and deaths. The broadcast scoreboard with a Kills/Deaths column reads best. Reading uses Google Gemini.
                </p>
                <ul v-if="current.screenshots.length" class="mb-3 flex flex-wrap gap-3">
                  <li v-for="p in current.screenshots" :key="p" class="relative">
                    <a v-if="stored.previews.value[p]" :href="stored.previews.value[p]" target="_blank" rel="noopener">
                      <img :src="stored.previews.value[p]" alt="Scoreboard screenshot" class="h-24 w-40 border border-line object-cover" />
                    </a>
                    <span v-else class="flex h-24 w-40 items-center justify-center border border-line text-xs text-muted">Uploaded</span>
                    <button v-if="editable" type="button" class="absolute top-1 right-1 bg-bg/80 px-1.5 text-sm" :aria-label="`Remove screenshot`" @click="removeShot(p)">×</button>
                    <UiButton v-if="editable" size="sm" variant="secondary" class="mt-1.5 w-full" :loading="board.reading.value === p" :disabled="board.reading.value !== null" @click="readShot(p)">Read</UiButton>
                  </li>
                </ul>
                <label v-if="editable && current.screenshots.length < MAX_SHEET_SHOTS" class="inline-flex cursor-pointer items-center gap-2 text-sm">
                  <span class="link">{{ uploading ? 'Uploading…' : 'Add screenshots' }}</span>
                  <input type="file" class="sr-only" multiple :accept="ACCEPTED_IMAGE_TYPES.join(',')" :disabled="uploading" @change="onFiles" />
                  <span class="text-xs text-muted">PNG, JPEG or WebP, up to {{ MAX_SHEET_SHOTS }} per map</span>
                </label>
              </section>

              <ScoreboardReadPanel
                v-if="board.reads.value[current.number]"
                :read="board.reads.value[current.number]!"
                :tags="{ home: match.home.tag, away: match.away.tag }"
                @undo="board.undo(current.number)"
                @dismiss="board.dismiss(current.number)"
              />
              <p v-if="editable" class="text-sm text-muted">Played but isn’t on the site or in the Discord? Type their name in a player box and pick “Add”.</p>
              <div class="grid grid-cols-1 gap-4 lg:grid-cols-2">
                <CasterStatSide
                  v-model="current.home"
                  :match-id="match.id"
                  :map-number="current.number"
                  side="home"
                  :team="match.home"
                  :roster="rosterFor(match.home.id)"
                  :taken="takenOn(current.number)"
                  :disabled="!editable"
                />
                <CasterStatSide
                  v-model="current.away"
                  :match-id="match.id"
                  :map-number="current.number"
                  side="away"
                  :team="match.away"
                  :roster="rosterFor(match.away.id)"
                  :taken="takenOn(current.number)"
                  :disabled="!editable"
                />
              </div>
            </div>
          </UiTabs>
          <UiButton v-if="editable && form.maps.length < maxMaps && !confirmed" size="sm" variant="secondary" class="self-start" @click="addMap">Add map {{ form.maps.length + 1 }}</UiButton>

          <label class="flex flex-col gap-1.5 text-sm">
            <span class="font-medium">Notes <span class="text-muted">(optional, for staff)</span></span>
            <textarea
              v-model="form.notes"
              :maxlength="NOTES_MAX"
              :disabled="!editable"
              rows="3"
              class="border border-line-strong bg-surface-2 px-3 py-2 focus-visible:border-accent focus-visible:outline-2 focus-visible:outline-accent"
            />
          </label>

          <p v-if="addedNames.length" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm">
            <strong>{{ addedNames.join(', ') }}</strong> {{ addedNames.length === 1 ? 'isn’t' : 'aren’t' }} on the site, so saving adds
            {{ addedNames.length === 1 ? 'them' : 'each of them' }} by name. Once they sign up, Staff link their account under Control center →
            Imported players, and these stats become theirs.
          </p>
          <div v-if="unchecked.length" class="chamfer relative border border-loss/50 bg-loss-soft px-4 py-3 text-sm text-loss" role="alert">
            <ul class="flex flex-col gap-1"><li v-for="u in unchecked" :key="u">{{ u }}</li></ul>
            <p class="mt-1">Check it’s the right player. If it is, save anyway: Staff are told and decide.</p>
          </div>
          <ul v-if="warnings.length" class="flex flex-col gap-1 text-sm text-muted">
            <li v-for="w in warnings" :key="w">{{ w }}</li>
          </ul>

          <div v-if="editable" class="sticky bottom-0 z-10 -mx-4 flex flex-wrap items-center justify-end gap-3 border-t border-line bg-bg/95 px-4 py-3 sm:-mx-6 sm:px-6">
            <span class="mr-auto text-xs text-muted">Saving replaces the whole sheet. It's logged publicly.</span>
            <UiButton variant="accent" :loading="saving" @click="save">Save stats</UiButton>
          </div>
        </template>
      </UiLoadGate>
    </div>
  </div>
</template>
