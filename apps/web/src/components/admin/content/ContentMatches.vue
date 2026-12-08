<script setup lang="ts">
import { weekLabel } from '@/lib/preseason'
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue'
import { onClickOutside } from '@vueuse/core'
import MatchEditModal from '@/components/admin/MatchEditModal.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import ResultEditorModal from '@/components/admin/ResultEditorModal.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import { useReady } from '@/composables/useReady'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useRecusal } from '@/composables/useAdmin'
import { useSeasonMatches, type AdminMatch } from '@/composables/useSeasonMatches'
import { useToast } from '@/composables/useToast'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { outcomeLine, statusLabel } from '@/lib/matchOutcomeText'

/**
 * Control center → Content → Matches. Newest first; each row says the result in words and has one
 * Actions menu (change the score, enter player stats, record a forfeit, edit teams/week/time).
 * Clearing and canceling were removed (owner, Dec 8, 2026): fix a score with "Change the score",
 * or a forfeit, instead.
 */
const props = defineProps<{
  seasonId: string
  timezone: string
  teams: { id: string; name: string; tag: string }[]
}>()

const toast = useToast()
const sm = useSeasonMatches(() => props.seasonId)
const { matches, loading, busy } = sm
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the skeleton.
const ready = useReady(() => loading.value)
const { isRecused } = useRecusal()
const uid = useId()

const search = ref('')
const status = ref<string>('')
const STATUS_OPTIONS = [
  { value: '', label: 'Any status' },
  { value: 'unreported', label: 'Unreported 24h+' },
  { value: 'scheduled', label: 'Scheduled' },
  { value: 'awaiting_reports', label: 'Awaiting reports' },
  { value: 'disputed', label: 'Disputed' },
  { value: 'confirmed', label: 'Final' },
  { value: 'forfeit', label: 'Forfeit' },
  { value: 'cancelled', label: 'Canceled' },
]
const team = (id: string) => props.teams.find((t) => t.id === id) ?? { id, name: '?', tag: '?' }

// Newest first: this page is mostly used for the current week's matches.
const filtered = computed(() => {
  const q = search.value.trim().toLowerCase()
  const dayAgo = Date.now() - 24 * 3600_000
  return matches.value
    .filter((m) => {
      if (status.value === 'unreported') {
        if (!['scheduled', 'checkin_open', 'live', 'awaiting_reports'].includes(m.status) || new Date(m.scheduledAt).getTime() > dayAgo) return false
      } else if (status.value && m.status !== status.value) return false
      if (!q) return true
      const h = team(m.homeTeamId)
      const a = team(m.awayTeamId)
      return [h.name, h.tag, a.name, a.tag, `week ${m.week}`].some((s) => s.toLowerCase().includes(q))
    })
    .sort((x, y) => new Date(y.scheduledAt).getTime() - new Date(x.scheduledAt).getTime())
})

const outcome = (m: AdminMatch) =>
  outcomeLine({
    status: m.status,
    homeId: m.homeTeamId,
    awayId: m.awayTeamId,
    home: team(m.homeTeamId).tag,
    away: team(m.awayTeamId).tag,
    homeSeries: m.homeSeries,
    awaySeries: m.awaySeries,
    forfeitTeamId: m.forfeitTeamId,
    doubleForfeit: m.doubleForfeit,
    bestOf: m.bestOf,
    timeTbd: m.timeTbd,
  })
const badgeVariant = (m: AdminMatch) =>
  m.status === 'confirmed' ? 'win' : m.status === 'disputed' || m.status === 'forfeit' ? 'loss' : 'neutral'

// ---- Actions menu (one open at a time, in the row's flow so the list's chamfer can't clip it) ----
const openId = ref<string | null>(null)
const menu = useTemplateRef<HTMLElement>('menu')
// Clicks inside a modal (score, forfeit, edit) don't close it: closing the modal leaves you where you were.
onClickOutside(menu, () => (openId.value = null), { ignore: ['[data-actions-button]', 'dialog'] })
async function toggle(id: string) {
  openId.value = openId.value === id ? null : id
  if (openId.value) {
    await nextTick()
    menu.value?.querySelector<HTMLElement>('[role="menuitem"]')?.focus()
  }
}
function closeMenu(id: string) {
  openId.value = null
  void nextTick(() => document.getElementById(`${uid}-btn-${id}`)?.focus())
}

// Edit teams and times
const editOpen = ref(false)
const editing = ref<AdminMatch | null>(null)
async function saveEdit(id: string, patch: Parameters<typeof sm.updateMatch>[1]) {
  const r = await sm.updateMatch(id, patch)
  if (r.ok) {
    toast.success('Match saved.')
    editOpen.value = false
  } else toast.error(r.message)
}

// Score
const resultOpen = ref(false)
const resultMatch = ref<{ id: string; home: { tag: string; name: string }; away: { tag: string; name: string } } | null>(null)

// Forfeit (same rules as the Scheduling desk: a reason is required and public; both teams only in the regular season)
const forfeitOpen = ref(false)
const forfeitMatch = ref<AdminMatch | null>(null)
const forfeitSide = ref<'home' | 'away' | 'both' | null>(null)
const forfeitReason = ref('')
const forfeitBusy = ref(false)
watch(forfeitOpen, (v) => {
  if (v) {
    forfeitSide.value = null
    forfeitReason.value = ''
  }
})
const forfeitOptions = computed(() => {
  const m = forfeitMatch.value
  if (!m) return []
  const need = Math.floor(m.bestOf / 2) + 1
  const h = team(m.homeTeamId)
  const a = team(m.awayTeamId)
  return [
    { value: 'home', label: `${h.name} forfeits`, hint: `${a.tag} wins ${need}–0` },
    { value: 'away', label: `${a.name} forfeits`, hint: `${h.tag} wins ${need}–0` },
    ...(m.stage === 'regular' ? [{ value: 'both', label: 'Both teams forfeit', hint: `Both take a 0–${need} loss` }] : []),
  ]
})

async function confirmForfeit() {
  const m = forfeitMatch.value
  if (!m || !forfeitSide.value || !forfeitReason.value.trim()) return
  forfeitBusy.value = true
  const { error } = await supabase.rpc('admin_forfeit_match', { p_match_id: m.id, p_side: forfeitSide.value, p_reason: forfeitReason.value.trim() })
  forfeitBusy.value = false
  if (error) {
    toast.error(dbErrorMessage(error))
    return
  }
  toast.success(forfeitSide.value === 'both' ? 'Double forfeit recorded.' : 'Forfeit recorded.')
  forfeitOpen.value = false
  void sm.reload()
}

type Action = 'score' | 'stats' | 'forfeit' | 'edit' | 'page'
function actionsFor(m: AdminMatch): { key: Action; label: string; hint: string; danger?: boolean }[] {
  const list: { key: Action; label: string; hint: string; danger?: boolean }[] = []
  if (m.status !== 'cancelled') {
    list.push({
      key: 'score',
      label: m.mapCount ? 'Change the score' : 'Enter the score',
      hint: m.status === 'forfeit' ? 'Replace the forfeit with each map’s real score' : 'Set each map’s score; this confirms the result',
    })
    if (m.mapCount && m.status !== 'forfeit') list.push({ key: 'stats', label: 'Enter player stats', hint: 'Kills and deaths for each player and map' })
    list.push({ key: 'forfeit', label: 'Record a forfeit', hint: 'One team forfeits, or both (regular season only)', danger: true })
  }
  list.push({ key: 'edit', label: 'Edit teams, week or time', hint: 'Change who plays, the week or the match time' })
  list.push({ key: 'page', label: 'Open the match page', hint: 'Reports, check-ins, screenshots and disputes' })
  return list
}
// The menu stays open behind the modal, so closing the modal returns you to the same row.
function run(m: AdminMatch, a: Action) {
  if (a === 'score') {
    resultMatch.value = { id: m.id, home: team(m.homeTeamId), away: team(m.awayTeamId) }
    resultOpen.value = true
  } else if (a === 'forfeit') {
    forfeitMatch.value = m
    forfeitOpen.value = true
  } else if (a === 'edit') {
    editing.value = m
    editOpen.value = true
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-end gap-3">
      <div class="min-w-48 flex-1"><UiInput v-model="search" label="Search" placeholder="Team name, tag or week 3" /></div>
      <div class="min-w-44"><UiSelect v-model="status" label="Status" :options="STATUS_OPTIONS" /></div>
    </div>
    <PublicLogNotice />
    <div v-if="!ready" role="status" aria-busy="true"><span class="sr-only">Loading…</span><UiPageSkeleton variant="table" :count="6" /></div>
    <UiEmptyState v-else-if="!filtered.length" title="No matches" description="Nothing matches those filters." />
    <ul v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
      <li v-for="m in filtered" :key="m.id" class="px-4 py-3 text-sm" :class="isRecused(m.homeTeamId, m.awayTeamId) ? 'opacity-70' : ''">
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
          <span class="min-w-0 flex-1 basis-56">
            <RouterLink :to="`/matches/${m.id}`" class="font-medium link-hover">{{ team(m.homeTeamId).tag }} vs {{ team(m.awayTeamId).tag }}</RouterLink>
            <span class="block text-xs text-muted">
              {{ weekLabel(m.week) }}<template v-if="m.stage === 'playoff'"> · playoffs</template> ·
              <template v-if="m.timeTbd">Time TBD</template><LeagueTime v-else :iso="m.scheduledAt" />
            </span>
          </span>
          <span class="min-w-0 flex-1 basis-56 tnum" :class="['cancelled', 'scheduled', 'checkin_open'].includes(m.status) ? 'text-muted' : 'text-text'">
            {{ outcome(m) }}
          </span>
          <UiBadge :variant="badgeVariant(m)">{{ statusLabel(m.status) }}</UiBadge>
          <RecusedNotice v-if="isRecused(m.homeTeamId, m.awayTeamId)" />
          <button
            v-else
            :id="`${uid}-btn-${m.id}`"
            type="button"
            data-actions-button
            class="chamfer chamfer-sm relative flex h-9 items-center gap-2 border border-line-strong px-3 text-sm font-semibold ring-focus [--chamfer-line:var(--color-line-strong)]"
            aria-haspopup="menu"
            :aria-expanded="openId === m.id"
            :aria-controls="`${uid}-menu-${m.id}`"
            @click="toggle(m.id)"
          >
            Actions
            <svg viewBox="0 0 16 16" class="size-3.5 transition-transform" :class="openId === m.id ? 'rotate-180' : ''" fill="none" aria-hidden="true">
              <path d="m4 6 4 4 4-4" stroke="currentColor" stroke-width="1.5" />
            </svg>
          </button>
        </div>
        <div
          v-if="openId === m.id"
          :id="`${uid}-menu-${m.id}`"
          ref="menu"
          role="menu"
          :aria-label="`Actions for ${team(m.homeTeamId).tag} vs ${team(m.awayTeamId).tag}`"
          class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2"
          @keydown.esc="closeMenu(m.id)"
        >
          <template v-for="a in actionsFor(m)" :key="a.key">
            <RouterLink
              v-if="a.key === 'stats' || a.key === 'page'"
              :to="a.key === 'stats' ? `/caster/matches/${m.id}` : `/matches/${m.id}`"
              role="menuitem"
              class="chamfer chamfer-sm group relative flex items-center gap-3 border bg-surface-2 px-3 py-2.5 text-left transition-colors ring-focus hover:bg-surface-3 focus:bg-surface-3 focus:outline-none border-line-strong hover:border-text [--chamfer-line:var(--color-line-strong)]"
            >
              <span class="flex min-w-0 flex-1 flex-col"><span class="font-semibold">{{ a.label }}</span><span class="text-xs text-muted">{{ a.hint }}</span></span>
              <svg viewBox="0 0 16 16" class="size-4 shrink-0 text-muted transition-transform group-hover:translate-x-0.5 group-hover:text-text" fill="none" aria-hidden="true"><path d="m6 4 4 4-4 4" stroke="currentColor" stroke-width="1.75" /></svg>
            </RouterLink>
            <button
              v-else
              type="button"
              role="menuitem"
              class="chamfer chamfer-sm group relative flex items-center gap-3 border bg-surface-2 px-3 py-2.5 text-left transition-colors ring-focus hover:bg-surface-3 focus:bg-surface-3 focus:outline-none"
              :class="a.danger ? 'border-loss/50 hover:border-loss [--chamfer-line:color-mix(in_srgb,var(--color-loss)_50%,transparent)]' : 'border-line-strong hover:border-text [--chamfer-line:var(--color-line-strong)]'"
              @click="run(m, a.key)"
            >
              <span class="flex min-w-0 flex-1 flex-col"><span class="font-semibold" :class="a.danger ? 'text-loss' : ''">{{ a.label }}</span><span class="text-xs text-muted">{{ a.hint }}</span></span>
              <svg viewBox="0 0 16 16" class="size-4 shrink-0 text-muted transition-transform group-hover:translate-x-0.5 group-hover:text-text" fill="none" aria-hidden="true"><path d="m6 4 4 4-4 4" stroke="currentColor" stroke-width="1.75" /></svg>
            </button>
          </template>
        </div>
      </li>
    </ul>

    <MatchEditModal v-model="editOpen" :match="editing" :teams="teams" :timezone="timezone" :busy="busy" @save="saveEdit" />
    <ResultEditorModal v-model="resultOpen" :match="resultMatch" @saved="sm.reload()" />

    <UiModal v-model="forfeitOpen" :title="forfeitMatch ? `Record a forfeit: ${team(forfeitMatch.homeTeamId).tag} vs ${team(forfeitMatch.awayTeamId).tag}` : 'Record a forfeit'">
      <form v-if="forfeitMatch" class="flex flex-col gap-4" @submit.prevent="confirmForfeit">
        <p class="text-sm text-muted">Right now: {{ outcome(forfeitMatch) }}.</p>
        <fieldset class="flex flex-col gap-2">
          <legend class="eyebrow mb-2 text-muted">Who forfeits?</legend>
          <label
            v-for="o in forfeitOptions"
            :key="o.value" class="flex cursor-pointer items-start gap-3 border px-3 py-2.5" :class="forfeitSide === o.value ? 'border-text bg-surface-2' : 'border-line'">
            <input v-model="forfeitSide" type="radio" :name="`${uid}-side`" :value="o.value" class="mt-0.5 size-4 accent-[var(--color-text)]" />
            <span><span class="block text-sm font-semibold">{{ o.label }}</span><span class="text-xs text-muted">{{ o.hint }}</span></span>
          </label>
        </fieldset>
        <p class="text-xs text-muted">A forfeit counts toward the team's 2-forfeit limit (rule 12.2) and replaces any result already in. Both teams' channels are told in Discord.</p>
        <UiInput v-model="forfeitReason" label="Reason (public)" placeholder="No-show after 30 minutes" :maxlength="500" required />
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="forfeitOpen = false">Cancel</UiButton>
          <UiButton type="submit" variant="danger" :loading="forfeitBusy" :disabled="!forfeitSide || !forfeitReason.trim()">Confirm forfeit</UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
