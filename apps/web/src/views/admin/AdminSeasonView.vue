<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import SeasonSettingsForm from '@/components/admin/SeasonSettingsForm.vue'
import TeamApprovalQueue from '@/components/admin/TeamApprovalQueue.vue'
import DivisionsPanel from '@/components/admin/DivisionsPanel.vue'
import DivisionPlacementsPanel from '@/components/admin/DivisionPlacementsPanel.vue'
import ScheduleGenerator from '@/components/admin/ScheduleGenerator.vue'
import PlayoffGenerator from '@/components/admin/PlayoffGenerator.vue'
import EndSeasonDrawer from '@/components/admin/EndSeasonDrawer.vue'
import { useSeasonAdmin, type SeasonPatch } from '@/composables/useSeasonAdmin'
import { useSeasonEnd } from '@/composables/useSeasonEnd'
import { canEndStatus, cleanupLabel } from '@/lib/endSeason'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'

const auth = useAuthStore()
const toast = useToast()
const admin = useSeasonAdmin()
const { season, divisions, approved, pending, loading, busy } = admin
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)

type Tab = 'season' | 'teams' | 'divisions' | 'schedule' | 'playoffs'
const tab = ref<Tab>('season')
const tabs = computed(() => [
  { value: 'season' as const, label: 'Season' },
  { value: 'teams' as const, label: 'Team approvals', count: pending.value.length },
  { value: 'divisions' as const, label: 'Divisions' },
  // Building the schedule and the playoff bracket is Admin-only (Dec 8, 2026).
  ...(auth.isOwner
    ? [
        { value: 'schedule' as const, label: 'Schedule' },
        { value: 'playoffs' as const, label: 'Playoffs' },
      ]
    : []),
])

async function result(p: Promise<{ ok: boolean; message?: string }>, success: string) {
  const r = await p
  if (!r.ok) toast.error(r.message ?? 'Something went wrong.')
  else toast.success(success)
}
const saveSeason = (patch: SeasonPatch) => result(admin.saveSeason(patch), 'Season saved.')
const uploadBanner = (file: File) => result(admin.uploadBanner(file), 'Banner updated.')

// New season: the owner names it; it starts as a draft with default settings to edit on the Season tab.
const newSeasonName = ref('')
async function createSeason() {
  const name = newSeasonName.value.trim()
  if (!name) return
  const r = await admin.createSeason(name)
  if (!r.ok) return toast.error(r.message)
  newSeasonName.value = ''
  tab.value = 'season'
  toast.success(`${name} created as a draft. Fill in the settings, then set Status to "Signups open".`)
}
// End of season (Admins): the drawer checks for a champion and lists what happens.
const ending = useSeasonEnd()
const endOpen = ref(false)
const canEnd = computed(() => Boolean(season.value && auth.isOwner && canEndStatus(season.value.status)))
async function openEnd() {
  if (!season.value) return
  endOpen.value = true
  const r = await ending.loadPreview(season.value.id)
  if (!r.ok) {
    endOpen.value = false
    toast.error(r.message)
  }
}
async function endSeason(confirm: string) {
  if (!season.value) return { ok: false, message: 'No season.' }
  const name = season.value.name
  const r = await ending.endSeason(season.value.id, confirm)
  if (!r.ok) return r
  toast.success(`${name} has ended. The bot is cleaning up Discord.`)
  await admin.reload()
  return r
}
watch(
  () => (season.value?.status === 'complete' && auth.isAdmin ? season.value.id : null),
  (id) => {
    if (id) void ending.loadCleanup(id)
  },
  { immediate: true },
)
const rerunBusy = ref(false)
async function rerunCleanup() {
  if (!season.value) return
  rerunBusy.value = true
  const r = await ending.rerunCleanup(season.value.id)
  rerunBusy.value = false
  if (!r.ok) toast.error(r.message)
  else toast.success('Discord cleanup started again.')
}
const review = (teamId: string, approve: boolean, note: string | null, divisionId?: string | null) =>
  result(
    admin.updateTeam(teamId, {
      status: approve ? 'approved' : 'removed',
      review_note: note,
      ...(approve && divisionId !== undefined ? { division_id: divisionId } : {}),
    }),
    approve ? 'Team approved. Its Discord role and channel are being created.' : 'Team denied.',
  )
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Admin" title="Season & schedule">
      <template v-if="season" #actions>
        <UiBadge variant="accent">{{ season.name }} · {{ season.status }}</UiBadge>
      </template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState
        v-else-if="!season"
        title="No season yet"
        :description="
          auth.isOwner
            ? 'Name your first season. It starts as a draft only staff can see; fill in the dates and settings, then open signups.'
            : 'Admins create seasons. Ask one to set it up.'
        "
      >
        <form v-if="auth.isOwner" class="flex w-full max-w-md flex-col items-stretch gap-2 text-left sm:flex-row sm:items-end" @submit.prevent="createSeason">
          <div class="flex-1"><UiInput v-model="newSeasonName" label="Season name" placeholder="Season 1" autocomplete="off" /></div>
          <UiButton type="submit" :disabled="busy || !newSeasonName.trim()">Create season</UiButton>
        </form>
      </UiEmptyState>

      <form
        v-if="ready && season?.status === 'complete' && auth.isOwner"
        class="mb-6 flex flex-col gap-3 chamfer relative border border-line bg-surface p-4 sm:flex-row sm:items-end"
        @submit.prevent="createSeason"
      >
        <p class="text-sm text-muted sm:flex-1">{{ season.name }} is complete. Start the next one: it begins as a draft.</p>
        <UiInput v-model="newSeasonName" label="Next season name" placeholder="Season 2" autocomplete="off" />
        <UiButton type="submit" :disabled="busy || !newSeasonName.trim()">Start next season</UiButton>
      </form>

      <section
        v-if="ready && season?.status === 'complete' && auth.isAdmin"
        class="mb-6 flex flex-col gap-3 chamfer relative border border-line bg-surface p-4 sm:flex-row sm:items-center"
        aria-label="Discord cleanup"
      >
        <p class="text-sm text-muted sm:flex-1" aria-live="polite">{{ cleanupLabel(ending.cleanup.value) }}</p>
        <UiButton v-if="auth.isOwner" variant="secondary" :loading="rerunBusy" @click="rerunCleanup">Run Discord cleanup again</UiButton>
      </section>

      <section
        v-if="ready && canEnd"
        class="mb-6 flex flex-col gap-3 chamfer relative border border-line bg-surface p-4 sm:flex-row sm:items-center"
        aria-label="End the season"
      >
        <div class="text-sm text-muted sm:flex-1">
          <p class="font-semibold text-text">End {{ season?.name }}</p>
          <p>Once the playoffs have a champion. Results and stats stay; every team role and channel of this season is removed from Discord.</p>
        </div>
        <UiButton variant="danger" @click="openEnd">End season…</UiButton>
      </section>
      <EndSeasonDrawer v-model="endOpen" :preview="ending.preview.value" :loading="ending.loading.value" :submit="endSeason" />

      <UiTabs v-if="ready && season" v-model="tab" label="Season admin sections" :tabs="tabs" hash-sync>
        <template #default="{ active }">
          <SeasonSettingsForm v-if="active === 'season'" :season="season" :readonly="!auth.isOwner" :busy="busy" @save="saveSeason" @banner="uploadBanner" />
          <TeamApprovalQueue
            v-else-if="active === 'teams'"
            :pending="pending"
            :approved="approved"
            :divisions="divisions"
            :busy="busy"
            :season-id="season.id"
            :applications-required="season.team_applications_required"
            @review="review"
            @changed="admin.reload()"
          />
          <div v-else-if="active === 'divisions'" class="flex flex-col gap-10">
            <DivisionsPanel
              :divisions="divisions"
              :teams="approved"
              :can-edit="auth.isOwner"
              :busy="busy"
              @add="(n) => result(admin.addDivision(n), 'Division added.')"
              @rename="(id, n) => result(admin.renameDivision(id, n), 'Division renamed.')"
              @assign="(t, d) => result(admin.updateTeam(t, { division_id: d }), 'Team placed.')"
              @ranks="(id, lo, hi) => result(admin.setDivisionRanks(id, lo, hi), 'Ranks saved.')"
            />
            <!-- Season 2 on: Staff place players in a division by hand (only with 2+ divisions). -->
            <DivisionPlacementsPanel v-if="divisions.length >= 2" :divisions="divisions" @changed="admin.reload()" />
          </div>
          <ScheduleGenerator v-else-if="active === 'schedule'" :season="season" :divisions="divisions" :teams="approved" :can-edit="auth.isOwner" />
          <PlayoffGenerator v-else-if="active === 'playoffs'" :season="season" :divisions="divisions" :teams="approved" :can-edit="auth.isOwner" />
        </template>
      </UiTabs>
    </div>
  </div>
</template>
