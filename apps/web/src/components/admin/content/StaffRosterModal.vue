<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiSkeleton from '@/components/ui/UiSkeleton.vue'
import { useStaffRoster } from '@/composables/useAdmin'
import { useFreeAgentSearch } from '@/composables/useFreeAgentSearch'
import { useTeamImportedPlayers } from '@/composables/useImportedPlayers'
import { useTeam } from '@/composables/useTeams'
import { useTeamActions } from '@/composables/useTeamActions'
import { useToast } from '@/composables/useToast'
import { sortRoster, type MemberRole, type RosterPlayer } from '@/lib/teams'

/**
 * Admin/Staff roster control for one team: add any player, remove anyone (the captain too), pick
 * the captain and co-captain, switch starter/sub, and free the spots held by imported players who
 * haven't signed in. Staff changes aren't held by the roster lock or the 24-hour wait; size and role caps still apply.
 */
const props = defineProps<{ teamId: string | null; teamName: string }>()
const open = defineModel<boolean>({ required: true })
const emit = defineEmits<{ changed: [] }>()

const toast = useToast()
const { team, loading, reload } = useTeam(() => (open.value ? props.teamId : null))
// Imported players who haven't signed in hold a spot each until Staff remove them.
const { players: held, loading: heldLoading, reload: reloadHeld } = useTeamImportedPlayers(() => (open.value ? props.teamId : null))
const actions = useTeamActions()
const staff = useStaffRoster()
const busy = computed(() => actions.busy.value || staff.busy.value)

const roster = computed(() => sortRoster(team.value?.roster ?? []))
const rules = computed(() => team.value?.rules)
const spotsUsed = computed(() => roster.value.length + held.value.length)
const full = computed(() => spotsUsed.value >= (rules.value?.max_roster ?? 7))
const roleOptions = [
  { value: 'starter' as const, label: 'Starter' },
  { value: 'sub' as const, label: 'Sub' },
]

const confirming = ref<string | null>(null)
watch(open, (o) => {
  if (!o) {
    confirming.value = null
    query.value = ''
  }
})

async function done(r: { ok: boolean; message?: string }, success: string) {
  if (!r.ok) return toast.error(r.message ?? 'Something went wrong.')
  toast.success(success)
  await Promise.all([reload(), reloadHeld()])
  emit('changed')
}

async function remove(p: RosterPlayer) {
  if (confirming.value !== p.userId) {
    confirming.value = p.userId
    return
  }
  confirming.value = null
  const wasCaptain = p.isCaptain
  const r = await actions.removePlayer(props.teamId!, p.userId)
  await done(
    r,
    wasCaptain
      ? `${p.name} removed. ${team.value?.coCaptainId ? 'The co-captain is now captain.' : 'Pick a new captain.'}`
      : `${p.name} removed. They're a free agent again.`,
  )
}
async function removeHeld(p: { id: string; name: string }) {
  if (confirming.value !== p.id) {
    confirming.value = p.id
    return
  }
  confirming.value = null
  await done(await staff.removeImported(p.id), `${p.name} removed. Their spot is open and their stats are kept.`)
}
const makeCaptain = async (p: RosterPlayer) => done(await staff.setCaptain(props.teamId!, p.userId), `${p.name} is now captain.`)
const toggleCoCaptain = async (p: RosterPlayer) =>
  done(
    await actions.setCoCaptain(props.teamId!, p.isCoCaptain ? null : p.userId),
    p.isCoCaptain ? `${p.name} is no longer co-captain.` : `${p.name} is now co-captain.`,
  )
const setRole = async (p: RosterPlayer, role: MemberRole) => {
  if (role === p.role) return
  await done(await actions.setRole(p.memberId, role), `${p.name} is now a ${role}.`)
}

// Add: anyone signed in with a finished profile who isn't on a team this season.
const query = ref('')
const { results, loading: searching } = useFreeAgentSearch(query)
async function add(id: string, name: string) {
  const r = await staff.addPlayer(props.teamId!, id)
  if (!r.ok) return toast.error(r.message)
  query.value = ''
  await done({ ok: true }, `${name} added as a ${r.value}.`)
}
</script>

<template>
  <UiModal v-model="open" :title="`Roster: ${teamName}`" size="lg">
    <div class="flex flex-col gap-6">
      <div v-if="loading || heldLoading || !team" role="status" aria-busy="true" class="flex flex-col gap-2">
        <span class="sr-only">Loading…</span>
        <UiSkeleton v-for="n in 4" :key="n" class="h-12" />
      </div>
      <template v-else>
        <p class="text-sm text-muted">
          <span class="tnum">{{ spotsUsed }}/{{ rules?.max_roster ?? 7 }}</span> spots used<template v-if="held.length">
            (<span class="tnum">{{ held.length }}</span> held for imported players)</template>. The roster lock doesn't
          apply to changes you make here.
        </p>
        <p v-if="!team.captainId" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">
          This team has no captain. Pick one from the roster below.
        </p>

        <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li v-if="!roster.length" class="px-4 py-3 text-sm text-muted">Nobody on the roster.</li>
          <li v-for="p in roster" :key="p.memberId" class="flex flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3 text-sm">
            <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
            <span class="min-w-36 flex-1">
              <span class="font-medium">{{ p.name }}</span>
              <span class="ml-2 inline-flex gap-1 align-middle">
                <UiBadge v-if="p.isCaptain" variant="accent">Captain</UiBadge>
                <UiBadge v-else-if="p.isCoCaptain" variant="outline">Co-captain</UiBadge>
              </span>
            </span>
            <div class="w-28">
              <UiSelect
                :model-value="p.role"
                :options="roleOptions"
                :label="`Role for ${p.name}`"
                hide-label
                :disabled="busy"
                @update:model-value="(v) => v && setRole(p, v as MemberRole)"
              />
            </div>
            <span class="flex flex-wrap gap-1.5">
              <UiButton v-if="!p.isCaptain" size="sm" variant="ghost" :disabled="busy" @click="makeCaptain(p)">
                Make captain<span class="sr-only">: {{ p.name }}</span>
              </UiButton>
              <UiButton v-if="!p.isCaptain && team.captainId" size="sm" variant="ghost" :disabled="busy" @click="toggleCoCaptain(p)">
                {{ p.isCoCaptain ? 'Remove co-captain' : 'Make co-captain' }}<span class="sr-only">: {{ p.name }}</span>
              </UiButton>
              <UiButton size="sm" variant="danger" :disabled="busy" @click="remove(p)">
                {{ confirming === p.userId ? 'Confirm remove' : 'Remove' }}<span class="sr-only">: {{ p.name }}</span>
              </UiButton>
            </span>
          </li>
        </ul>

        <section v-if="held.length" class="flex flex-col gap-3" aria-labelledby="staff-roster-held">
          <h3 id="staff-roster-held" class="eyebrow-line text-muted">Waiting to sign in</h3>
          <p class="text-sm text-muted">
            Imported from the old site and not linked to an account. Each one holds a roster spot. Removing one opens the
            spot and keeps their stats; if they sign in later, they won't be put back on this team.
          </p>
          <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
            <li v-for="p in held" :key="p.id" class="flex flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3 text-sm">
              <span class="min-w-36 flex-1">
                <span class="font-medium break-all">{{ p.name }}</span>
                <UiBadge v-if="p.isCaptain" variant="accent" class="ml-2">Captain</UiBadge>
              </span>
              <span class="text-xs text-muted">{{ p.role === 'starter' ? 'Starter' : 'Sub' }}</span>
              <UiButton size="sm" variant="danger" :disabled="busy" @click="removeHeld(p)">
                {{ confirming === p.id ? 'Confirm remove' : 'Remove' }}<span class="sr-only">: {{ p.name }}</span>
              </UiButton>
            </li>
          </ul>
        </section>

        <section class="flex flex-col gap-3" aria-labelledby="staff-roster-add">
          <h3 id="staff-roster-add" class="eyebrow-line text-muted">Add a player</h3>
          <UiInput
            v-model="query"
            label="Find a player"
            hide-label
            placeholder="Discord name or Activision ID"
            autocomplete="off"
            :disabled="full"
            :hint="full ? 'The roster is full. Remove someone first.' : 'Anyone signed in with a finished profile who isn\'t on a team this season. They join right away, no invite.'"
          />
          <p v-if="searching" class="text-sm text-muted">Searching…</p>
          <ul v-else-if="results.length" class="flex flex-col divide-y divide-line border border-line">
            <li v-for="r in results" :key="r.id" class="flex items-center gap-3 px-3 py-2 text-sm">
              <UiAvatar :src="r.avatarUrl" :name="r.name" size="sm" decorative />
              <span class="min-w-0 flex-1 truncate">{{ r.name }}<span v-if="r.activisionId && r.activisionId !== r.name" class="ml-2 text-muted">{{ r.activisionId }}</span></span>
              <UiButton size="sm" :disabled="busy || full" @click="add(r.id, r.name)">Add<span class="sr-only"> {{ r.name }}</span></UiButton>
            </li>
          </ul>
          <p v-else-if="query.trim().length >= 2" class="text-sm text-muted">No players found who can join.</p>
        </section>
        <PublicLogNotice />
      </template>
    </div>
  </UiModal>
</template>
