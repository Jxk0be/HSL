<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { watchDebounced } from '@vueuse/core'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import ImportedClaimsPanel from '@/components/admin/ImportedClaimsPanel.vue'
import { useStaffImportedClaims } from '@/composables/useImportedClaims'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { searchAccounts, useImportedPlayers, type AccountOption, type ImportedPlayer } from '@/composables/useImportedPlayers'
import {
  IMPORTED_STATUS_LABELS,
  importedMatches,
  importedStatLine,
  linkConsequence,
  type ImportedStatus,
} from '@/lib/importedPlayers'

const toast = useToast()
const data = useImportedPlayers()
const claims = useStaffImportedClaims()
const ready = useReady(() => data.loading.value || claims.loading.value)
const id = useId()

// Filters
const search = ref('')
const status = ref<ImportedStatus | ''>('')
const team = ref('')
const statusOptions = (Object.keys(IMPORTED_STATUS_LABELS) as ImportedStatus[]).map((value) => ({ value, label: IMPORTED_STATUS_LABELS[value] }))
const teamOptions = computed(() => {
  const m = new Map<string, string>()
  for (const p of data.players.value) if (p.team) m.set(p.team.id, p.team.name)
  return [...m].map(([value, label]) => ({ value, label })).sort((a, b) => a.label.localeCompare(b.label))
})
const filtered = computed(() =>
  data.players.value.filter((p) => (!team.value || p.team?.id === team.value) && importedMatches(p, status.value, search.value)),
)
const counts = computed(() => ({
  total: data.players.value.length,
  linked: data.players.value.filter((p) => p.userId).length,
  flagged: data.players.value.filter((p) => p.note).length,
}))

// Captains for imported teams
const captainPick = ref<Record<string, string>>({})
const captainBusy = ref<string | null>(null)
async function makeCaptain(teamId: string) {
  const userId = captainPick.value[teamId]
  if (!userId) return
  captainBusy.value = teamId
  const r = await data.setCaptain(teamId, userId)
  captainBusy.value = null
  if (r.ok) toast.success('Captain set. The bot gives them the Captain role.')
  else toast.error(r.message)
}
const waitingOn = (teamId: string) => data.players.value.filter((p) => p.team?.id === teamId && !p.userId).length

// Link an account
const linkOpen = ref(false)
const selected = ref<ImportedPlayer | null>(null)
const accountQuery = ref('')
const accounts = ref<AccountOption[]>([])
const searching = ref(false)
const account = ref<AccountOption | null>(null)
const busy = ref(false)
const modalError = ref<string | null>(null)

function openLink(p: ImportedPlayer) {
  selected.value = p
  accountQuery.value = p.activisionId?.split('#')[0] ?? p.name
  account.value = null
  modalError.value = null
  linkOpen.value = true
}
watchDebounced(
  [accountQuery, linkOpen],
  async () => {
    if (!linkOpen.value) return
    searching.value = true
    accounts.value = await searchAccounts(accountQuery.value)
    searching.value = false
  },
  { debounce: 250, immediate: true },
)
async function confirmLink() {
  if (!selected.value || !account.value) return
  busy.value = true
  const r = await data.link(selected.value.id, account.value.id)
  busy.value = false
  if (!r.ok) {
    modalError.value = r.message
    return
  }
  linkOpen.value = false
  toast.success(r.value === 'claimed_no_roster' ? 'Linked. They weren’t added to the roster: see the note.' : 'Linked.')
}

// Merge two imported rows
const mergeOpen = ref(false)
const dropId = ref('')
const mergeOptions = computed(() =>
  data.players.value
    .filter((p) => p.id !== selected.value?.id && !p.userId)
    .map((p) => ({ value: p.id, label: p.team ? `${p.name} (${p.team.tag})` : p.name }))
    .sort((a, b) => a.label.localeCompare(b.label)),
)
const dropRow = computed(() => data.players.value.find((p) => p.id === dropId.value) ?? null)
function openMerge(p: ImportedPlayer) {
  selected.value = p
  // Suggest the other half of a "maybe the same person as X" note.
  const hint = p.note?.match(/same person as ([^(·]+?) \(/)?.[1]?.trim()
  dropId.value = data.players.value.find((x) => x.name === hint && x.id !== p.id && !x.userId)?.id ?? ''
  modalError.value = null
  mergeOpen.value = true
}
watch(mergeOpen, (v) => {
  if (!v) dropId.value = ''
})
async function confirmMerge() {
  if (!selected.value || !dropId.value) return
  busy.value = true
  const r = await data.merge(selected.value.id, dropId.value)
  busy.value = false
  if (!r.ok) {
    modalError.value = r.message
    return
  }
  mergeOpen.value = false
  toast.success('Merged.')
}

const roleLabel = (p: ImportedPlayer) => (p.role === 'starter' ? 'Starter' : p.role === 'sub' ? 'Sub' : null)
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Control center"
      title="Imported players"
      description="Players and stats from the old site, plus anyone added by name on a stat sheet. Players with a Discord id are linked automatically when they sign in; everyone else can claim their player from their profile. Review claims, link accounts by hand, merge duplicates and pick captains for imported teams."
    />
    <div class="flex flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <UiEmptyState v-if="data.error.value" title="Couldn't load imported players" :description="data.error.value" />
        <UiEmptyState v-else-if="!data.players.value.length" title="Nothing imported" description="Run the CSV import (docs/IMPORT.md) to bring in the old site's season." />
        <template v-else>
          <p class="text-sm text-muted" aria-live="polite">
            <strong class="tnum text-text">{{ counts.linked }}</strong> of <span class="tnum">{{ counts.total }}</span> linked to an account<template v-if="counts.flagged">,
              <strong class="tnum text-text">{{ counts.flagged }}</strong> flagged</template>.
          </p>

          <ImportedClaimsPanel :data="claims" @changed="data.reload()" />

          <!-- Imported teams without a captain -->
          <section v-if="data.captainless.value.length" :aria-labelledby="`${id}-cap`" class="flex flex-col gap-3">
            <h2 :id="`${id}-cap`" class="eyebrow-line text-muted">Teams without a captain</h2>
            <ul class="grid grid-cols-1 gap-3 md:grid-cols-2">
              <li
                v-for="t in data.captainless.value"
                :key="t.id"
                class="chamfer relative flex flex-col gap-3 border border-line bg-surface p-4 card-accent [--chamfer-line:var(--color-line)]"
              >
                <p class="font-heading text-lg leading-tight">
                  <RouterLink :to="`/teams/${t.id}`" class="link-hover">{{ t.name }}</RouterLink>
                  <span class="ml-2 text-sm text-faint">{{ t.tag }}</span>
                </p>
                <form v-if="t.members.length" class="flex flex-wrap items-end gap-2" @submit.prevent="makeCaptain(t.id)">
                  <div class="min-w-48 flex-1">
                    <UiSelect
                      v-model="captainPick[t.id]"
                      label="Captain"
                      :options="t.members.map((m) => ({ value: m.userId, label: m.name }))"
                      placeholder="Pick a rostered player"
                    />
                  </div>
                  <UiButton type="submit" size="sm" :disabled="!captainPick[t.id]" :loading="captainBusy === t.id">Make captain</UiButton>
                </form>
                <p v-else class="text-sm text-muted">
                  Nobody on this roster has signed in yet ({{ waitingOn(t.id) }} waiting). Link a player below, then pick the captain.
                </p>
              </li>
            </ul>
          </section>

          <section :aria-labelledby="`${id}-list`" class="flex flex-col gap-4">
            <h2 :id="`${id}-list`" class="eyebrow-line text-muted">Players</h2>
            <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
              <UiInput v-model="search" label="Search" type="search" placeholder="Name, Activision ID or team" />
              <UiSelect v-model="status" label="Status" :options="statusOptions" placeholder="Everyone" />
              <UiSelect v-model="team" label="Team" :options="teamOptions" placeholder="All teams" />
            </div>
            <UiEmptyState v-if="!filtered.length" title="No players" description="Nothing matches these filters." />
            <ul v-else class="flex flex-col gap-2">
              <li
                v-for="p in filtered"
                :key="p.id"
                class="chamfer chamfer-sm relative flex flex-col gap-2 border border-line bg-surface p-3 sm:flex-row sm:items-center sm:gap-4 [--chamfer-line:var(--color-line)]"
                :class="p.recused ? 'opacity-70' : ''"
              >
                <div class="min-w-0 flex-1">
                  <p class="flex flex-wrap items-center gap-2">
                    <span class="font-semibold break-all">{{ p.name }}</span>
                    <UiBadge v-if="p.team" variant="outline">{{ p.team.tag }}<template v-if="roleLabel(p)"> · {{ roleLabel(p) }}</template></UiBadge>
                    <UiBadge v-else-if="p.playedTag" variant="outline">Played for {{ p.playedTag }}</UiBadge>
                    <UiBadge v-if="p.addedByName" variant="outline">Added by name</UiBadge>
                    <UiBadge v-if="p.isCaptain" variant="accent">Captain</UiBadge>
                    <UiBadge v-if="p.userId" variant="win">Linked</UiBadge>
                  </p>
                  <p class="mt-1 flex flex-wrap gap-x-3 gap-y-0.5 text-sm text-muted">
                    <span v-if="p.activisionId" class="break-all">{{ p.activisionId }}</span>
                    <span v-if="p.discordHint">Discord ID ends in <span class="tnum">{{ p.discordHint }}</span></span>
                    <span class="tnum whitespace-normal">{{ importedStatLine(p.maps, p.kills, p.deaths) }}</span>
                    <span v-if="p.userId">Account: <span class="text-text">{{ p.userName ?? 'unnamed' }}</span></span>
                  </p>
                  <p v-if="p.note" class="mt-1 text-sm text-text card-accent pt-1">{{ p.note }}</p>
                </div>
                <RecusedNotice v-if="p.recused" />
                <div v-else class="flex flex-wrap gap-2">
                  <UiButton v-if="!p.userId" size="sm" variant="secondary" @click="openLink(p)">Link account</UiButton>
                  <UiButton size="sm" variant="ghost" @click="openMerge(p)">Merge…</UiButton>
                </div>
              </li>
            </ul>
          </section>
        </template>
      </UiLoadGate>
    </div>

    <UiModal v-model="linkOpen" title="Link to an account" :description="selected?.name" size="sm">
      <form v-if="selected" class="flex flex-col gap-4" @submit.prevent="confirmLink">
        <UiInput v-model="accountQuery" label="Find the account" type="search" placeholder="Discord name or Activision ID" hint="They need to have signed in on the site once." />
        <p v-if="searching" class="text-sm text-muted">Searching…</p>
        <p v-else-if="accountQuery.trim().length >= 2 && !accounts.length" class="text-sm text-muted">No accounts match.</p>
        <fieldset v-else-if="accounts.length" class="flex max-h-64 flex-col gap-1 overflow-y-auto">
          <legend class="sr-only">Accounts</legend>
          <label
            v-for="a in accounts"
            :key="a.id"
            class="flex min-h-11 cursor-pointer items-center gap-3 border px-3 py-2 text-sm has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
            :class="account?.id === a.id ? 'border-text bg-surface-2' : 'border-line'"
          >
            <input v-model="account" type="radio" name="account" :value="a" class="accent-[var(--color-text)]" />
            <span class="min-w-0 flex-1 break-all">{{ a.name }}<span v-if="a.activisionId && a.activisionId !== a.name" class="text-muted"> · {{ a.activisionId }}</span></span>
            <span v-if="a.teamTag" class="text-xs text-faint">{{ a.teamTag }}</span>
          </label>
        </fieldset>
        <p v-if="account" class="text-sm">{{ linkConsequence(selected, account.name) }}</p>
        <p v-if="modalError" role="alert" class="text-sm text-loss">{{ modalError }}</p>
        <PublicLogNotice />
        <div class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="linkOpen = false">Cancel</UiButton>
          <UiButton type="submit" :disabled="!account" :loading="busy">Link</UiButton>
        </div>
      </form>
    </UiModal>

    <UiModal v-model="mergeOpen" title="Merge duplicate players" :description="selected ? `Keep ${selected.name}` : undefined" size="sm">
      <form v-if="selected" class="flex flex-col gap-4" @submit.prevent="confirmMerge">
        <UiSelect v-model="dropId" label="Same person as" :options="mergeOptions" placeholder="Pick the other row" hint="Only rows not linked to an account can be merged away." />
        <p v-if="dropRow" class="text-sm">
          Moves the stats of {{ dropRow.name }} ({{ importedStatLine(dropRow.maps, dropRow.kills, dropRow.deaths) }}) onto
          {{ selected.name }} and removes the {{ dropRow.name }} row. Refused if both played the same map.
        </p>
        <p v-if="modalError" role="alert" class="text-sm text-loss">{{ modalError }}</p>
        <PublicLogNotice />
        <div class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="mergeOpen = false">Cancel</UiButton>
          <UiButton type="submit" variant="danger" :disabled="!dropId" :loading="busy">Merge</UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
