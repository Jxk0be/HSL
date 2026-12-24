<script setup lang="ts">
import UiLoader from '@/components/ui/UiLoader.vue'
import { computed, ref, watch } from 'vue'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { useActionsMenu, type RowAction } from '@/composables/useActionsMenu'
import { useStaffRoster } from '@/composables/useAdmin'
import BlockedPlayers from '@/components/team/BlockedPlayers.vue'
import { useFreeAgentSearch } from '@/composables/useFreeAgentSearch'
import { useTeamImportedPlayers } from '@/composables/useImportedPlayers'
import { useTeam } from '@/composables/useTeams'
import { useTeamActions } from '@/composables/useTeamActions'
import { useToast } from '@/composables/useToast'
import { MAX_CO_CAPTAINS, memberRoleLabel, sortRoster, type MemberRole, type RosterPlayer } from '@/lib/teams'

/**
 * Admin/Staff roster control for one team: add any player, remove anyone (the captain too), pick
 * the captain and co-captain, switch starter/sub, and free the spots held by imported players who
 * haven't signed in. Staff changes aren't held by the roster lock or the 24-hour wait; size and role caps still apply.
 */
/** `overhaul`: opened right after the roster was cleared (TeamOverhaulDrawer); adds a Next button to the team details. */
const props = defineProps<{ teamId: string | null; teamName: string; overhaul?: boolean }>()
const open = defineModel<boolean>({ required: true })
const emit = defineEmits<{ changed: []; next: [] }>()

const toast = useToast()
const { team, loading, reload } = useTeam(() => (open.value ? props.teamId : null))
// Imported players who haven't signed in hold a spot each until Staff remove them.
const { players: held, loading: heldLoading, reload: reloadHeld } = useTeamImportedPlayers(() => (open.value ? props.teamId : null))
const actions = useTeamActions()
const staff = useStaffRoster()
const busy = computed(() => actions.busy.value || staff.busy.value)

const roster = computed(() => sortRoster(team.value?.roster ?? []))
const rules = computed(() => team.value?.rules)
// The manager doesn't use a player spot (migration team_managers).
const spotsUsed = computed(() => roster.value.filter((p) => p.role !== 'manager').length + held.value.length)
const full = computed(() => spotsUsed.value >= (rules.value?.max_roster ?? 7))
const hasManager = computed(() => roster.value.some((p) => p.role === 'manager'))

const confirming = ref<string | null>(null)
watch(open, (o) => {
  if (!o) {
    confirming.value = null
    query.value = ''
    menu.close()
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
  const next = roster.value.find((x) => x.userId === team.value?.coCaptainIds[0])
  const r = await actions.removePlayer(props.teamId!, p.userId)
  await done(
    r,
    wasCaptain
      ? `${p.name} removed. ${next ? `${next.name} is now captain.` : 'Pick a new captain.'}`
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
    await actions.setCoCaptain(props.teamId!, p.userId, !p.isCoCaptain),
    p.isCoCaptain ? `${p.name} is no longer a co-captain.` : `${p.name} is now a co-captain.`,
  )
const setRole = async (p: RosterPlayer, role: MemberRole) => {
  if (role === p.role) return
  await done(await actions.setRole(p.memberId, role), role === 'manager' ? `${p.name} is now the manager.` : `${p.name} is now a ${role}.`)
}

/** One line under each name: spot and captaincy, e.g. "Starter · Captain". */
function roleLine(p: RosterPlayer): string {
  return [memberRoleLabel(p.role), p.isCaptain ? 'Captain' : p.isCoCaptain ? 'Co-captain' : null].filter(Boolean).join(' · ')
}

// One Actions menu per player, like the other Control center lists.
const menu = useActionsMenu()
const openId = menu.openId
type Action = 'starter' | 'sub' | 'manager' | 'captain' | 'cocaptain' | 'remove'
function actionsFor(p: RosterPlayer): RowAction<Action>[] {
  const list: RowAction<Action>[] = []
  if (p.role !== 'starter') list.push({ key: 'starter', label: 'Make a starter', hint: 'Counts toward the 4 starters' })
  if (p.role !== 'sub') list.push({ key: 'sub', label: 'Make a sub', hint: 'Counts toward the 3 subs' })
  if (p.role !== 'manager' && !hasManager.value)
    list.push({ key: 'manager', label: 'Make manager', hint: 'Runs the team, frees their player spot' })
  if (!p.isCaptain) list.push({ key: 'captain', label: 'Make captain', hint: 'Takes over the team from the captain' })
  if (!p.isCaptain && team.value?.captainId && (p.isCoCaptain || team.value.coCaptainIds.length < MAX_CO_CAPTAINS))
    list.push({ key: 'cocaptain', label: p.isCoCaptain ? 'Remove co-captain' : 'Make co-captain', hint: p.isCoCaptain ? 'Keeps their roster spot' : 'Same powers as the captain. Up to two a team' })
  list.push({
    key: 'remove',
    label: confirming.value === p.userId ? 'Click again to remove' : 'Remove from the team',
    hint: p.isCaptain ? 'Their first co-captain takes over, if there is one' : 'They become a free agent',
    danger: true,
  })
  return list
}
async function run(p: RosterPlayer, a: Action) {
  if (a === 'remove') {
    const removing = confirming.value === p.userId
    await remove(p)
    if (removing) menu.close()
    return
  }
  confirming.value = null
  if (a === 'captain') await makeCaptain(p)
  else if (a === 'cocaptain') await toggleCoCaptain(p)
  else await setRole(p, a)
  menu.close()
}

// Add: anyone signed in with a finished profile who isn't on a team this season.
const query = ref('')
const { results, blocked, loading: searching } = useFreeAgentSearch(query)
async function add(id: string, name: string, asManager = false) {
  const r = await staff.addPlayer(props.teamId!, id, asManager ? 'manager' : null)
  if (!r.ok) return toast.error(r.message)
  query.value = ''
  await done({ ok: true }, r.value === 'manager' ? `${name} added as the manager.` : `${name} added as a ${r.value}.`)
}
</script>

<template>
  <UiModal v-model="open" :title="`Roster: ${teamName}`" size="lg">
    <div class="flex flex-col gap-5">
      <UiLoader v-if="loading || heldLoading || !team" size="panel" />
      <template v-else>
        <p class="text-sm text-muted">
          <span class="tnum font-semibold text-text">{{ spotsUsed }}/{{ rules?.max_roster ?? 7 }}</span> spots used<template v-if="held.length">,
            <span class="tnum">{{ held.length }}</span> held for imported players</template>. The roster lock doesn't apply here.
        </p>
        <p v-if="!team.captainId" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">
          {{ roster.length ? 'This team has no captain. Pick one with Actions → Make captain.' : 'This team has no captain. The first player you add becomes captain; you can change it with Actions → Make captain.' }}
        </p>

        <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li v-if="!roster.length" class="px-4 py-3 text-sm text-muted">Nobody on the roster.</li>
          <li v-for="p in roster" :key="p.memberId" class="px-4 py-3 text-sm">
            <div class="flex items-center gap-3" v-bind="menu.rowProps(p.memberId)">
              <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
              <span class="min-w-0 flex-1">
                <span class="block truncate font-medium">{{ p.name }}</span>
                <span class="block text-xs text-muted">{{ roleLine(p) }}</span>
              </span>
              <ActionsButton
                :id="menu.buttonId(p.memberId)"
                :menu-id="menu.menuId(p.memberId)"
                :open="openId === p.memberId"
                :subject="p.name"
                @toggle="menu.toggle(p.memberId)"
              />
            </div>
            <ActionsMenu
              v-if="openId === p.memberId"
              :id="menu.menuId(p.memberId)"
              :subject="p.name"
              :actions="actionsFor(p)"
              :disabled="busy"
              @select="run(p, $event)"
              @close="menu.close(); confirming = null"
              @escape="menu.closeToButton(p.memberId)"
            />
          </li>
        </ul>

        <section v-if="held.length" class="flex flex-col gap-2" aria-labelledby="staff-roster-held">
          <h3 id="staff-roster-held" class="eyebrow-line text-muted">Waiting to sign in</h3>
          <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
            <li v-for="p in held" :key="p.id" class="flex items-center gap-3 px-4 py-2.5 text-sm">
              <span class="min-w-0 flex-1">
                <span class="block truncate font-medium">{{ p.name }}</span>
                <span class="block text-xs text-muted">{{ p.role === 'starter' ? 'Starter' : 'Sub' }}{{ p.isCaptain ? ' · Captain' : '' }} · imported</span>
              </span>
              <UiButton size="sm" variant="danger" :disabled="busy" @click="removeHeld(p)">
                {{ confirming === p.id ? 'Confirm' : 'Remove' }}<span class="sr-only">: {{ p.name }}</span>
              </UiButton>
            </li>
          </ul>
          <p class="text-xs text-muted">Each holds a spot until they sign in. Removing one opens the spot and keeps their stats.</p>
        </section>

        <section class="flex flex-col gap-2" aria-labelledby="staff-roster-add">
          <h3 id="staff-roster-add" class="eyebrow-line text-muted">Add a player</h3>
          <UiInput
            v-model="query"
            label="Find a player"
            hide-label
            placeholder="Discord name or Activision ID"
            autocomplete="off"
            :disabled="full && hasManager"
            :hint="full ? (hasManager ? 'The roster is full. Remove someone first.' : 'The roster is full. You can still add a manager.') : 'Anyone not on a team this season. They join right away.'"
          />
          <p v-if="searching" class="text-sm text-muted">Searching…</p>
          <ul v-else-if="results.length" class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
            <li v-for="r in results" :key="r.id" class="flex items-center gap-3 px-4 py-2 text-sm">
              <UiAvatar :src="r.avatarUrl" :name="r.name" size="sm" decorative />
              <span class="min-w-0 flex-1">
                <span class="block truncate font-medium">{{ r.name }}</span>
                <span v-if="r.activisionId && r.activisionId !== r.name" class="block truncate text-xs text-muted">{{ r.activisionId }}</span>
              </span>
              <UiButton v-if="!hasManager" size="sm" variant="ghost" :disabled="busy" @click="add(r.id, r.name, true)">As manager<span class="sr-only"> {{ r.name }}</span></UiButton>
              <UiButton size="sm" :disabled="busy || full" @click="add(r.id, r.name)">Add<span class="sr-only"> {{ r.name }}</span></UiButton>
            </li>
          </ul>
          <p v-else-if="query.trim().length >= 2 && !blocked.length" class="text-sm text-muted">No players match “{{ query.trim() }}”.</p>
          <BlockedPlayers v-if="!searching && blocked.length" :players="blocked" label="Can't be added" />
        </section>
        <PublicLogNotice />
        <div v-if="overhaul" class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Finish later</UiButton>
          <UiButton :disabled="busy" @click="emit('next')">Next: name and logo</UiButton>
        </div>
      </template>
    </div>
  </UiModal>
</template>
