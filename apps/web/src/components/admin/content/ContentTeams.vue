<script setup lang="ts">
import { computed, ref } from 'vue'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import TeamBannerField from '@/components/team/TeamBannerField.vue'
import TeamIdentityForm from '@/components/team/TeamIdentityForm.vue'
import StaffRosterModal from '@/components/admin/content/StaffRosterModal.vue'
import TeamBanDrawer from '@/components/admin/content/TeamBanDrawer.vue'
import TeamOverhaulDrawer from '@/components/admin/content/TeamOverhaulDrawer.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import { useActionsMenu, type RowAction } from '@/composables/useActionsMenu'
import { useContentTeams, useRecusal, type ContentTeam } from '@/composables/useAdmin'
import { useTeamActions } from '@/composables/useTeamActions'
import { useToast } from '@/composables/useToast'
import { useTeamBans } from '@/composables/useTeamBans'
import { useAuthStore } from '@/stores/auth'
import type { TeamIdentity } from '@/lib/teams'

const props = defineProps<{ seasonId: string }>()
const toast = useToast()
const c = useContentTeams(() => props.seasonId)
const { teams, loading, busy } = c
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)
const { isRecused } = useRecusal()

const search = ref('')
const filtered = computed(() => {
  const q = search.value.trim().toLowerCase()
  return q ? teams.value.filter((t) => t.name.toLowerCase().includes(q) || t.tag.toLowerCase().includes(q)) : teams.value
})

async function apply(t: ContentTeam, patch: Parameters<typeof c.update>[1], success: string) {
  const r = await c.update(t.id, patch)
  if (r.ok) toast.success(success)
  else toast.error(r.message)
}

// Edit: the same name / tag / logo / description form and banner field captains use on My Team.
// Staff go through the same RLS (can_staff_team), so recused staff can't save; the row hides Edit for them anyway.
const actions = useTeamActions()
const editOpen = ref(false)
const editingId = ref<string | null>(null)
// Read from the list so the modal shows the new logo/banner after each reload.
const editing = computed(() => teams.value.find((t) => t.id === editingId.value) ?? null)
const editInitial = computed(() =>
  editing.value
    ? { name: editing.value.name, tag: editing.value.tag, logoUrl: editing.value.logoUrl, description: editing.value.description, roleColor: editing.value.roleColor }
    : undefined,
)
const editError = ref<string | null>(null)
function edit(t: ContentTeam) {
  editingId.value = t.id
  editError.value = null
  editOpen.value = true
}
async function saveEdit(v: TeamIdentity) {
  const t = editing.value
  if (!t) return
  editError.value = null
  if (v.name !== t.name || v.tag !== t.tag || v.description !== t.description || v.roleColor !== t.roleColor) {
    const r = await c.update(t.id, { name: v.name, tag: v.tag, description: v.description, role_color: v.roleColor })
    if (!r.ok) {
      editError.value = r.message
      return
    }
  }
  if (v.logo) {
    const up = await actions.uploadLogo(t.id, v.logo)
    if (!up.ok) {
      editError.value = up.message ?? 'Could not upload the logo.'
      return
    }
  }
  await c.reload()
  toast.success(
    v.name !== t.name || v.tag !== t.tag ? 'Team saved. Its Discord role and channels are renamed to match.' : 'Team saved.',
  )
  editOpen.value = false
}
async function uploadBanner(file: File) {
  const t = editing.value
  if (!t) return
  const r = await actions.uploadBanner(t.id, file)
  if (!r.ok) return toast.error(r.message ?? 'Could not upload the banner.')
  await c.reload()
  toast.success('Banner updated.')
}
async function removeBanner() {
  const t = editing.value
  if (!t) return
  const r = await actions.removeBanner(t.id)
  if (!r.ok) return toast.error(r.message ?? 'Could not remove the banner.')
  await c.reload()
  toast.success('Banner removed.')
}

// Roster: add / remove / captain, straight from the Control center.
const rosterOpen = ref(false)
const rosterTeam = ref<ContentTeam | null>(null)
function openRoster(t: ContentTeam) {
  rosterTeam.value = t
  overhauling.value = false
  rosterOpen.value = true
}

// Overhaul (Admins only): clear the roster, pick the new one, then rebrand. Each step opens the next.
const overhaulOpen = ref(false)
const overhauling = ref(false)
function askOverhaul(t: ContentTeam) {
  rosterTeam.value = t
  overhaulOpen.value = true
}
function onCleared() {
  overhauling.value = true
  rosterOpen.value = true
  void c.reload()
}
function onRosterNext() {
  rosterOpen.value = false
  if (rosterTeam.value) edit(rosterTeam.value)
}

// Delete: every player becomes a free agent; teams with matches are kept as "removed".
const deleteOpen = ref(false)
const deleting = ref<ContentTeam | null>(null)
function askDelete(t: ContentTeam) {
  deleting.value = t
  deleteOpen.value = true
}
async function confirmDelete() {
  const t = deleting.value
  if (!t) return
  const r = await c.deleteTeam(t.id)
  if (!r.ok) return toast.error(r.message)
  deleteOpen.value = false
  const players = r.value.released === 1 ? '1 player is' : `${r.value.released} players are`
  toast.success(
    r.value.deleted
      ? `${t.name} deleted. ${players} now free agents.`
      : `${t.name} has matches, so it's kept as removed for the record. ${players} now free agents.`,
  )
}

// Ban the team from the league (Admins only): drawer with everything it does.
const auth = useAuthStore()
const bans = useTeamBans()
const banOpen = ref(false)
const banTeamId = ref<string | null>(null)
function askBan(t: ContentTeam) {
  banTeamId.value = t.id
  banOpen.value = true
}

// Actions menu (same pattern as Matches & results)
const menu = useActionsMenu()
const openId = menu.openId
type Action = 'edit' | 'roster' | 'restore' | 'page' | 'overhaul' | 'ban' | 'delete'
function actionsFor(t: ContentTeam): RowAction<Action>[] {
  const list: RowAction<Action>[] = []
  const banned = bans.isTeamBanned(t.id)
  if (banned) {
    list.push({ key: 'page', label: 'Open the team page', hint: 'Banned from the league: the team and its roster are frozen', to: `/teams/${t.id}` })
    return list
  }
  if (t.status !== 'removed') list.push({ key: 'roster', label: 'Change the roster', hint: 'Add or remove players, pick the captain and co-captains' })
  list.push({ key: 'edit', label: 'Edit team details', hint: 'Name, tag, logo, description and banner' })
  if (t.status === 'removed' && t.rosterSize > 0) list.push({ key: 'restore', label: 'Restore the team', hint: 'Make it an approved team again' })
  list.push({ key: 'page', label: 'Open the team page', hint: 'Roster, matches and stats as everyone sees them', to: `/teams/${t.id}` })
  if (auth.isOwner && t.status !== 'removed')
    list.push({ key: 'overhaul', label: 'Overhaul the team', hint: 'Clear the roster, then pick a new captain and players and rebrand', danger: true })
  if (auth.isOwner && t.status !== 'removed')
    list.push({ key: 'ban', label: 'Ban team from the league', hint: 'Forfeit its unplayed matches, ban its players here and on Discord', danger: true })
  if (t.status !== 'removed' || t.rosterSize > 0)
    list.push({ key: 'delete', label: 'Delete the team', hint: 'Every player becomes a free agent', danger: true })
  return list
}
// The menu stays open behind a modal, so closing the modal returns you to the same row.
async function run(t: ContentTeam, a: Action) {
  if (a === 'edit') edit(t)
  else if (a === 'roster') openRoster(t)
  else if (a === 'delete') askDelete(t)
  else if (a === 'overhaul') askOverhaul(t)
  else if (a === 'ban') askBan(t)
  else if (a === 'restore') {
    await apply(t, { status: 'approved' }, `${t.name} restored.`)
    menu.close()
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="max-w-sm"><UiInput v-model="search" label="Search teams" placeholder="Name or tag" /></div>
    <PublicLogNotice />
    <UiLoader v-if="!ready" />
    <ul v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
      <li v-if="!filtered.length" class="px-4 py-3 text-sm text-muted">No teams.</li>
      <li v-for="t in filtered" :key="t.id" class="px-4 py-3 text-sm" :class="isRecused(t.id) ? 'opacity-70' : ''">
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2" v-bind="menu.rowProps(t.id, !isRecused(t.id))">
          <TeamLogo :tag="t.tag" :name="t.name" :logo-url="t.logoUrl" size="sm" decorative />
          <span class="min-w-48 flex-1">
            <RouterLink :to="`/teams/${t.id}`" class="font-medium link-hover">{{ t.name }} [{{ t.tag }}]</RouterLink>
            <span class="block text-xs text-muted">{{ t.rosterSize }} {{ t.rosterSize === 1 ? 'player' : 'players' }} · {{ t.forfeits }} {{ t.forfeits === 1 ? 'forfeit' : 'forfeits' }}</span>
          </span>
          <BannedTag v-if="bans.isTeamBanned(t.id)" :ban="bans.teamBan(t.id)" />
          <UiBadge v-else :variant="t.status === 'approved' ? 'win' : t.status === 'removed' ? 'loss' : 'accent'">{{ t.status }}</UiBadge>
          <RecusedNotice v-if="isRecused(t.id)" />
          <ActionsButton v-else :id="menu.buttonId(t.id)" :menu-id="menu.menuId(t.id)" :open="openId === t.id" :subject="t.name" @toggle="menu.toggle(t.id)" />
        </div>
        <ActionsMenu
          v-if="openId === t.id"
          :id="menu.menuId(t.id)"
          :subject="t.name"
          :actions="actionsFor(t)"
          :disabled="busy"
          @select="run(t, $event)"
          @close="menu.close"
          @escape="menu.closeToButton(t.id)"
        />
      </li>
    </ul>

    <UiModal v-model="editOpen" :title="editing ? `Edit ${editing.name}` : 'Edit team'">
      <div v-if="editing" class="flex flex-col gap-6">
        <TeamIdentityForm
          :initial="editInitial"
          submit-label="Save team"
          :busy="busy || actions.busy.value"
          :server-error="editError"
          @submit="saveEdit"
        />
        <section class="flex flex-col gap-3 border-t border-line pt-5" aria-labelledby="edit-team-banner">
          <h3 id="edit-team-banner" class="eyebrow-line text-muted">Banner</h3>
          <TeamBannerField
            :banner-url="editing.bannerUrl"
            :busy="actions.busy.value"
            @upload="uploadBanner"
            @remove="removeBanner"
          />
          <p class="text-xs text-muted">The banner saves as soon as you pick it.</p>
        </section>
        <PublicLogNotice />
      </div>
    </UiModal>

    <TeamBanDrawer v-model="banOpen" :team-id="banTeamId" @banned="c.reload()" />

    <TeamOverhaulDrawer v-model="overhaulOpen" :team-id="rosterTeam?.id ?? null" @cleared="onCleared" />

    <StaffRosterModal
      v-model="rosterOpen"
      :team-id="rosterTeam?.id ?? null"
      :team-name="rosterTeam?.name ?? ''"
      :overhaul="overhauling"
      @changed="c.reload()"
      @next="onRosterNext"
    />

    <UiModal v-model="deleteOpen" :title="deleting ? `Delete ${deleting.name}?` : 'Delete team?'">
      <div v-if="deleting" class="flex flex-col gap-4 text-sm">
        <p>
          All {{ deleting.rosterSize }} {{ deleting.rosterSize === 1 ? 'player' : 'players' }} on {{ deleting.name }}, captain included,
          leave the team and become free agents. Its Discord role and channel are deleted.
        </p>
        <p class="text-muted">
          If the team already has matches, it stays on record as removed so opponents' results and standings don't change.
          Otherwise it's deleted completely. This can't be undone.
        </p>
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="deleteOpen = false">Cancel</UiButton>
          <UiButton variant="danger" :loading="busy" @click="confirmDelete">Delete team</UiButton>
        </div>
      </div>
    </UiModal>
  </div>
</template>
