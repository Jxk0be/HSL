<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { useStaffRoster } from '@/composables/useAdmin'
import { useTeamImportedPlayers } from '@/composables/useImportedPlayers'
import { useTeamBanAdmin, type TeamBanPreview } from '@/composables/useTeamBans'
import { useToast } from '@/composables/useToast'
import { memberRoleLabel, type MemberRole } from '@/lib/teams'
import { tagMatches } from '@/lib/teamBans'

/**
 * Overhaul a team (Control center → Content → Teams, Admins only), step 1 of 3: clear the whole roster without
 * banning anyone. The team keeps its record and schedule. `cleared` then opens the roster (step 2) and the
 * team details (step 3), so a new captain and players can take it over.
 */
const props = defineProps<{ teamId: string | null }>()
const emit = defineEmits<{ cleared: [] }>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const toast = useToast()
// The same read as the ban drawer: who is on the team and which matches aren't settled.
const { preview: loadPreview } = useTeamBanAdmin()
const { players: held, loading: heldLoading } = useTeamImportedPlayers(() => (open.value ? props.teamId : null))
const staff = useStaffRoster()
const busy = computed(() => staff.busy.value)
const preview = ref<TeamBanPreview | null>(null)
const loading = ref(false)
const loadError = ref<string | null>(null)
const reason = ref('')
const typed = ref('')
const error = ref<string | null>(null)

watch(open, async (v) => {
  if (!v || !props.teamId) return
  reason.value = ''
  typed.value = ''
  error.value = null
  loadError.value = null
  preview.value = null
  loading.value = true
  const r = await loadPreview(props.teamId)
  loading.value = false
  if (r.ok) preview.value = r.value
  else loadError.value = r.message
})

const underWay = computed(() => preview.value?.forfeits.find((m) => m.status !== 'scheduled') ?? null)
const left = computed(() => preview.value?.forfeits.length ?? 0)
/** Why it can't be done now (admin_overhaul_team checks the same things). */
const problem = computed(() => {
  const p = preview.value
  if (!p) return null
  if (p.team.banned_at) return 'This team is banned from the league, so its roster is frozen.'
  if (p.team.season_status === 'complete') return 'That season has ended.'
  if (p.players.some((x) => x.is_me)) return "You're on this team, so another Admin has to overhaul it."
  if (underWay.value) return `${underWay.value.label} is under way. Settle it first, then overhaul the team.`
  if (!p.players.length && !held.value.length) return 'This roster is already empty. Use Change the roster to add players.'
  return null
})
const confirmed = computed(() => (preview.value ? tagMatches(typed.value, preview.value.team.tag) : false))
const reasonOk = computed(() => reason.value.trim().length >= 3 && reason.value.trim().length <= 500)
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`

async function onConfirm() {
  const p = preview.value
  if (!p || problem.value || !confirmed.value || !reasonOk.value) return
  error.value = null
  const r = await staff.overhaul(p.team.id, reason.value.trim(), typed.value)
  if (!r.ok) return void (error.value = r.message)
  open.value = false
  toast.success(`${p.team.name}'s roster is cleared. Now add the new captain and players.`)
  emit('cleared')
}
</script>

<template>
  <UiModal v-model="open" variant="drawer" title="Overhaul team" :description="preview ? `${preview.team.name} [${preview.team.tag}]` : undefined">
    <p v-if="loading || heldLoading" role="status" class="text-sm text-muted">Checking the team…</p>
    <p v-else-if="loadError" role="alert" class="text-sm text-loss">{{ loadError }}</p>
    <form v-else-if="preview" class="flex flex-col gap-5" @submit.prevent="onConfirm">
      <div v-if="problem" role="alert" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">{{ problem }}</div>

      <ol class="flex list-decimal flex-col gap-1 pl-5 text-sm">
        <li class="font-semibold">Clear the roster (this step)</li>
        <li class="text-muted">Add the new captain and players</li>
        <li class="text-muted">Change the name, tag, logo and banner</li>
      </ol>

      <div class="card-accent border border-line bg-surface-2 px-4 py-3 [--card-accent:rgb(236_231_222/0.35)]">
        <p class="eyebrow mb-1 text-muted">What happens</p>
        <ul class="flex list-disc flex-col gap-1 pl-4 text-sm">
          <li>{{ plural(preview.players.length + held.length, 'person comes', 'people come') }} off the roster. Nobody is banned: they're free agents again and keep their stats.</li>
        </ul>
        <ul class="my-2 flex flex-col gap-1 text-sm">
          <li v-for="p in preview.players" :key="p.id" class="flex flex-wrap items-center gap-2">
            <span class="font-medium">{{ p.name }}</span>
            <UiBadge variant="outline">{{ memberRoleLabel(p.role as MemberRole) }}</UiBadge>
          </li>
          <li v-for="p in held" :key="p.id" class="flex flex-wrap items-center gap-2">
            <span class="font-medium">{{ p.name }}</span>
            <UiBadge variant="neutral">Never signed in</UiBadge>
          </li>
        </ul>
        <ul class="flex list-disc flex-col gap-1 pl-4 text-sm">
          <li>The team keeps its record, forfeits and {{ left ? plural(left, 'match left to play', 'matches left to play') : 'place in the season' }}. The new roster takes over from there.</li>
          <li>Its recruiting post, pending invites and open match time proposals are closed.</li>
          <li>Discord: the old players lose the team role. The team's channels stay, so the new players can read what was written there.</li>
          <li>A new name or logo also shows on the matches the team already played.</li>
        </ul>
      </div>

      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-reason`" class="eyebrow text-muted">Reason (public: shown in the audit log)</label>
        <textarea
          :id="`${id}-reason`"
          v-model="reason"
          rows="3"
          maxlength="500"
          :disabled="!!problem"
          class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>
      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-confirm`" class="eyebrow text-muted">
          Type <span class="text-text normal-case">{{ preview.team.tag }}</span> to confirm
        </label>
        <input
          :id="`${id}-confirm`"
          v-model="typed"
          type="text"
          autocomplete="off"
          spellcheck="false"
          :disabled="!!problem"
          class="h-11 border border-line-strong bg-surface-2 px-3 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>

      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" variant="danger" :loading="busy" :disabled="!!problem || !confirmed || !reasonOk">Clear the roster</UiButton>
      </div>
    </form>
  </UiModal>
</template>
