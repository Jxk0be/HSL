<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { watchDebounced } from '@vueuse/core'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { useDivisionPlacements } from '@/composables/useDivisionPlacements'
import { searchAccounts } from '@/composables/useImportedPlayers'
import type { Division } from '@/composables/useSeasonAdmin'
import { useToast } from '@/composables/useToast'
import { divisionForRank } from '@/lib/divisionRanks'
import { timeAgo } from '@/lib/schedulingDesk'
import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'
import { useAuthStore } from '@/stores/auth'

/**
 * Staff place a player in a division by hand (Season 2 on, 2+ divisions). A placement wins over the player's rank:
 * their free agent tag shows it, and they may create, join or be invited to a team in that division.
 */
const props = defineProps<{ divisions: Division[] }>()
const emit = defineEmits<{ changed: [] }>()
const auth = useAuthStore()
const toast = useToast()
const uid = useId()
const { placements, loading, error, busy, place, remove } = useDivisionPlacements()
const REASON_MAX = 300

const rankDivision = (rank: CodRank | null) => divisionForRank(props.divisions, rank)?.name ?? null

// ---- Place a player ------------------------------------------------------------------
interface Option {
  id: string
  name: string
  note: string | null
  blocked: string | null
}
const open = ref(false)
const query = ref('')
const found = ref<Option[]>([])
const searching = ref(false)
const pickedId = ref('')
const division = ref('')
const reason = ref('')
const formError = ref('')
const divisionOptions = computed(() => props.divisions.map((d) => ({ value: d.id, label: d.name })))
const picked = computed(() => found.value.find((o) => o.id === pickedId.value && !o.blocked) ?? null)

let run = 0
function openPlace(userId?: string, name?: string, divisionId?: string) {
  run++
  query.value = name ?? ''
  found.value = userId && name ? [{ id: userId, name, note: null, blocked: null }] : []
  pickedId.value = userId ?? ''
  division.value = divisionId ?? props.divisions[0]?.id ?? ''
  reason.value = ''
  formError.value = ''
  searching.value = false
  open.value = true
}
watchDebounced(
  query,
  async (q) => {
    if (!open.value) return
    if (found.value.length === 1 && found.value[0]!.name === q) return
    const mine = ++run
    searching.value = q.trim().length >= 2
    const list = await searchAccounts(q)
    if (mine !== run) return
    found.value = list.map((a) => ({
      id: a.id,
      name: a.name,
      note: [a.activisionId !== a.name ? a.activisionId : null, a.teamTag].filter(Boolean).join(' · ') || null,
      // The database refuses these too: yourself (Admins exempt) and your teammates.
      blocked: a.id === auth.profile?.id && !auth.isOwner ? "You can't place yourself" : null,
    }))
    searching.value = false
  },
  { debounce: 250 },
)
watch(open, (now) => {
  if (!now) run++
})

async function save() {
  const player = picked.value
  if (!player || !division.value || !reason.value.trim()) return
  formError.value = ''
  const r = await place(player.id, division.value, reason.value.trim())
  if (!r.ok) return void (formError.value = r.message)
  const name = props.divisions.find((d) => d.id === division.value)?.name ?? 'the division'
  toast.success(`${player.name} is placed in ${name}.`)
  open.value = false
  emit('changed')
}

async function takeBack(userId: string, name: string) {
  const r = await remove(userId)
  if (!r.ok) return toast.error(r.message)
  toast.success(`${name}'s rank decides their division again.`)
  emit('changed')
}
</script>

<template>
  <section aria-labelledby="placed-title" class="flex flex-col gap-3">
    <div class="flex flex-wrap items-end justify-between gap-3">
      <div>
        <h3 id="placed-title" class="eyebrow-line text-muted">Players placed by hand</h3>
        <p class="mt-1 max-w-prose text-sm text-muted">
          A placement wins over the player's rank: their free agent tag shows it, and they can create, join or be invited to a
          team in that division even above its ranks.
        </p>
      </div>
      <UiButton size="sm" variant="secondary" @click="openPlace()">Place a player</UiButton>
    </div>

    <UiLoader v-if="loading" size="panel" />
    <p v-else-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
    <UiEmptyState v-else-if="!placements.length" title="Nobody placed by hand" description="Every player's division follows their rank." />
    <ul v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
      <li v-for="p in placements" :key="p.userId" class="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3">
        <div class="min-w-0 flex-1">
          <p class="text-sm font-semibold break-all">
            {{ p.name }}<span v-if="p.teamTag" class="font-normal text-muted"> · {{ p.teamTag }}</span>
          </p>
          <p class="text-sm text-muted">
            In <span class="text-text">{{ p.divisionName }}</span>
            <template v-if="p.rank">
              · {{ RANK_LABELS[p.rank] }}<template v-if="rankDivision(p.rank) && rankDivision(p.rank) !== p.divisionName">, rank says {{ rankDivision(p.rank) }}</template>
            </template>
          </p>
          <p class="text-xs text-muted">
            {{ p.reason }} · {{ p.placedBy ?? 'Staff' }}, <span class="tnum">{{ timeAgo(p.placedAt) }}</span>
          </p>
        </div>
        <div class="flex gap-2">
          <UiButton size="sm" variant="ghost" :disabled="busy" @click="openPlace(p.userId, p.name, p.divisionId)">Move</UiButton>
          <UiButton size="sm" variant="ghost" :disabled="busy" @click="takeBack(p.userId, p.name)">Take back</UiButton>
        </div>
      </li>
    </ul>

    <UiModal v-model="open" title="Place a player in a division" size="sm">
      <form class="flex flex-col gap-4" @submit.prevent="save">
        <UiInput v-model="query" label="Find the player" type="search" placeholder="Discord name or Activision ID" autocomplete="off" />
        <p v-if="searching" class="text-sm text-muted">Searching…</p>
        <p v-else-if="!found.length && query.trim().length >= 2" class="text-sm text-muted">No players match.</p>
        <fieldset v-else-if="found.length" class="flex max-h-56 flex-col gap-1 overflow-y-auto">
          <legend class="sr-only">Players</legend>
          <label
            v-for="o in found"
            :key="o.id"
            class="flex min-h-11 items-center gap-3 border px-3 py-2 text-sm has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
            :class="[pickedId === o.id ? 'border-text bg-surface-2' : 'border-line', o.blocked ? 'text-muted' : 'cursor-pointer']"
          >
            <input v-model="pickedId" type="radio" :name="`${uid}-player`" :value="o.id" :disabled="!!o.blocked" class="accent-[var(--color-text)]" />
            <span class="min-w-0 flex-1 break-all">{{ o.name }}<span v-if="o.note" class="text-muted"> · {{ o.note }}</span></span>
            <span v-if="o.blocked" class="shrink-0 text-xs text-muted">{{ o.blocked }}</span>
          </label>
        </fieldset>

        <UiSelect v-model="division" label="Division" :options="divisionOptions" />

        <div class="flex flex-col gap-1.5">
          <label :for="`${uid}-reason`" class="eyebrow text-muted">Reason<span class="text-text" aria-hidden="true"> *</span></label>
          <textarea
            :id="`${uid}-reason`"
            v-model="reason"
            rows="2"
            required
            :maxlength="REASON_MAX"
            :aria-describedby="`${uid}-reason-note`"
            class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm text-text focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
          />
          <p :id="`${uid}-reason-note`" class="text-xs text-muted">Shown in the public audit log with the placement.</p>
        </div>
        <p v-if="formError" role="alert" class="text-sm text-loss">{{ formError }}</p>
        <PublicLogNotice />
        <div class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
          <UiButton type="submit" :disabled="!picked || !division || !reason.trim()" :loading="busy">Place</UiButton>
        </div>
      </form>
    </UiModal>
  </section>
</template>
