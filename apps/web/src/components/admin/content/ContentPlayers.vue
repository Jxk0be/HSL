<script setup lang="ts">
import { reactive, ref } from 'vue'
import { watchDebounced } from '@vueuse/core'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useActionsMenu, type RowAction } from '@/composables/useActionsMenu'
import { useContentPlayers, useRecusal, type ContentPlayer } from '@/composables/useAdmin'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { playerBanEffect } from '@/lib/teamBans'
import { zonedToUtc } from '@/lib/time'

const auth = useAuthStore()
const toast = useToast()
const c = useContentPlayers()
const { players, loading, busy } = c
const { isRecused } = useRecusal()

const query = ref('')
watchDebounced(query, (q) => void c.search(q), { debounce: 300 })
const banned = (p: ContentPlayer) => Boolean(p.bannedUntil && new Date(p.bannedUntil).getTime() > Date.now())

const open = ref(false)
const target = ref<ContentPlayer | null>(null)
const form = reactive({ until: '', reason: '', lift: false })
function openBan(p: ContentPlayer, lift: boolean) {
  target.value = p
  form.until = ''
  form.reason = ''
  form.lift = lift
  open.value = true
}
async function save() {
  const p = target.value
  if (!p) return
  // Bans end at 11:59 PM Eastern on the chosen day.
  const until = form.lift ? null : form.until ? zonedToUtc(form.until, '23:59', 'America/New_York').toISOString() : null
  if (!form.lift && !until) {
    toast.error('Choose the last day of the ban.')
    return
  }
  const r = await c.ban(p.id, until, form.reason)
  if (r.ok) {
    toast.success(form.lift ? `${p.name}'s ban is lifted.` : `${p.name} is banned.`)
    open.value = false
  } else toast.error(r.message)
}

// Remove the site account / kick from Discord (the database re-checks everything).
type AccountAction = 'remove' | 'kick'
const accountOpen = ref(false)
const accountTarget = ref<ContentPlayer | null>(null)
const accountForm = reactive({ action: 'kick' as AccountAction, reason: '', alsoKick: false, confirm: '' })
function openAccount(p: ContentPlayer, action: AccountAction) {
  accountTarget.value = p
  accountForm.action = action
  accountForm.reason = ''
  accountForm.alsoKick = false
  accountForm.confirm = ''
  accountOpen.value = true
}
async function saveAccount() {
  const p = accountTarget.value
  if (!p) return
  if (accountForm.action === 'remove') {
    if (accountForm.confirm.trim().toLowerCase() !== 'remove') return toast.error('Type REMOVE to confirm.')
    const r = await c.removeAccount(p.id, accountForm.alsoKick, accountForm.reason)
    if (!r.ok) return toast.error(r.message)
    toast.success(accountForm.alsoKick ? `${p.name}'s account is removed and they're being kicked from the Discord.` : `${p.name}'s account is removed.`)
  } else {
    const r = await c.kickFromDiscord(p.id, accountForm.reason)
    if (!r.ok) return toast.error(r.message)
    toast.success(`${p.name} is being kicked from the Discord. If it doesn't happen, check Admin → Discord for the error.`)
  }
  accountOpen.value = false
}

// Incomplete stats flag (this season's leaderboard).
const flagOpen = ref(false)
const flagTarget = ref<ContentPlayer | null>(null)
const flagNote = ref('')
function openFlag(p: ContentPlayer) {
  flagTarget.value = p
  flagNote.value = p.statsFlag?.note ?? ''
  flagOpen.value = true
}
async function saveFlag() {
  const p = flagTarget.value
  if (!p) return
  if (flagNote.value.trim().length > 200) return toast.error('Keep the note to 200 characters.')
  const r = await c.flagStats(p.id, flagNote.value)
  if (!r.ok) return toast.error(r.message)
  toast.success(`${p.name} is marked "Incomplete data" on the leaderboard.`)
  flagOpen.value = false
}
async function clearFlag(p: ContentPlayer) {
  const r = await c.clearStatsFlag(p.id)
  if (r.ok) toast.success(`${p.name}'s "Incomplete data" mark is removed.`)
  else toast.error(r.message)
}

// Actions menu (same pattern as Matches & results). Nobody acts on themselves or on a recused player.
const menu = useActionsMenu()
const openId = menu.openId
const recused = (p: ContentPlayer) => Boolean(p.team && isRecused(p.team.id))
const canAct = (p: ContentPlayer) => p.id !== auth.profile?.id && !recused(p)
type Action = 'page' | 'flag' | 'unflag' | 'lift' | 'ban' | 'kick' | 'remove'
function actionsFor(p: ContentPlayer): RowAction<Action>[] {
  const list: RowAction<Action>[] = [
    { key: 'page', label: 'Open the player page', hint: 'Their profile, stats and match history', to: `/players/${p.id}` },
    p.statsFlag
      ? { key: 'flag', label: 'Edit the stats note', hint: 'Change the note on their "Incomplete data" mark' }
      : { key: 'flag', label: 'Mark stats incomplete', hint: 'Shows "Incomplete data" on the leaderboard' },
  ]
  if (p.statsFlag) list.push({ key: 'unflag', label: 'Clear the stats mark', hint: 'Takes "Incomplete data" off the leaderboard' })
  if (banned(p)) list.push({ key: 'lift', label: 'Lift the ban', hint: "They can join a team again; it doesn't put them back on one" })
  list.push(
    banned(p)
      ? { key: 'ban', label: 'Change the ban', hint: 'Set a new end date and reason', danger: true }
      : { key: 'ban', label: 'Ban the player', hint: "Takes them off their team; they can't join or play for one until it ends", danger: true },
    { key: 'kick', label: 'Kick from Discord', hint: 'They can rejoin with an invite; their account stays', danger: true },
    { key: 'remove', label: 'Remove the account', hint: 'Deletes it for good; not for anyone with league history', danger: true },
  )
  return list
}
// The menu stays open behind a modal, so closing the modal returns you to the same row.
async function run(p: ContentPlayer, a: Action) {
  if (a === 'flag') openFlag(p)
  else if (a === 'lift') openBan(p, true)
  else if (a === 'ban') openBan(p, false)
  else if (a === 'kick' || a === 'remove') openAccount(p, a)
  else if (a === 'unflag') {
    await clearFlag(p)
    menu.close()
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="max-w-sm"><UiInput v-model="query" label="Search players" placeholder="Discord name or Activision ID" hint="Empty shows banned players and players marked as having incomplete stats." /></div>
    <PublicLogNotice />
    <UiLoader v-if="loading" size="panel" />
    <ul v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
      <li v-if="!players.length" class="px-4 py-3 text-sm text-muted">{{ query ? 'No players found.' : 'Nobody is banned or flagged.' }}</li>
      <li v-for="p in players" :key="p.id" class="px-4 py-3 text-sm">
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2" v-bind="menu.rowProps(p.id, canAct(p))">
          <span class="min-w-48 flex-1">
            <RouterLink :to="`/players/${p.id}`" class="font-medium link-hover">{{ p.name }}</RouterLink>
            <span class="block text-xs text-muted">{{ p.activisionId ?? 'No Activision ID' }}<template v-if="p.team"> · {{ p.team.tag }}</template></span>
          </span>
          <UiBadge v-if="banned(p)" variant="loss">Banned until <LeagueTime :iso="p.bannedUntil!" /></UiBadge>
          <UiBadge v-if="p.statsFlag" variant="accent" :title="p.statsFlag.note ?? undefined">Incomplete data</UiBadge>
          <RecusedNotice v-if="recused(p)" />
          <ActionsButton v-else-if="canAct(p)" :id="menu.buttonId(p.id)" :menu-id="menu.menuId(p.id)" :open="openId === p.id" :subject="p.name" @toggle="menu.toggle(p.id)" />
        </div>
        <ActionsMenu
          v-if="openId === p.id"
          :id="menu.menuId(p.id)"
          :subject="p.name"
          :actions="actionsFor(p)"
          :disabled="busy"
          @select="run(p, $event)"
          @close="menu.close"
          @escape="menu.closeToButton(p.id)"
        />
      </li>
    </ul>

    <UiModal v-model="open" :title="target ? (form.lift ? `Lift ${target.name}'s ban` : `Ban ${target.name}`) : 'Ban'">
      <form class="flex flex-col gap-4" @submit.prevent="save">
        <label v-if="!form.lift" class="flex flex-col gap-1.5 text-sm">
          <span class="font-medium">Banned through (Eastern)</span>
          <input v-model="form.until" type="date" class="h-10 border border-line-strong bg-surface-2 px-3 focus-visible:outline-2 focus-visible:outline-accent" />
        </label>
        <label class="flex flex-col gap-1.5 text-sm">
          <span class="font-medium">Reason (rule number and what happened)</span>
          <textarea v-model="form.reason" rows="3" class="border border-line-strong bg-surface-2 px-3 py-2 focus-visible:outline-2 focus-visible:outline-accent" />
        </label>
        <p v-if="form.lift" class="text-sm text-muted">They can join a team again right away. Lifting the ban doesn’t put them back on their old team.</p>
        <p v-else-if="target" class="text-sm text-muted">{{ playerBanEffect(target.team) }}</p>
        <p class="text-xs text-muted">
          <template v-if="!form.lift">A banned player can’t join or play for a team. Their free agent post, invites and emergency sub spots close too. </template>The reason is recorded as a public penalty.
        </p>
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
          <UiButton type="submit" :variant="form.lift ? 'primary' : 'danger'" :loading="busy">{{ form.lift ? 'Lift ban' : 'Ban player' }}</UiButton>
        </div>
      </form>
    </UiModal>

    <UiModal
      v-model="accountOpen"
      :title="accountTarget ? (accountForm.action === 'remove' ? `Remove ${accountTarget.name}'s account` : `Kick ${accountTarget.name} from the Discord`) : 'Account'"
      size="sm"
    >
      <form class="flex flex-col gap-4" @submit.prevent="saveAccount">
        <template v-if="accountForm.action === 'remove'">
          <p class="text-sm text-muted">
            Permanently deletes their site account: profile, roster spot, free agent post and invites. They can sign up again
            with Discord later, as a new account. This can't be undone.
          </p>
          <p class="border border-line bg-surface-2 px-3 py-2 text-xs text-muted">
            Not possible for staff, current captains, your own teammates, or anyone with league history (stats, reports, check-ins,
            disputes, 8s, a team they captained). Ban those players instead so the records stay intact.
          </p>
          <UiCheckbox
            v-model="accountForm.alsoKick"
            label="Also kick them from the Discord"
            :description="accountForm.alsoKick ? 'The bot removes them from the server too.' : 'They stay in the server, but the bot takes off their league roles.'"
          />
        </template>
        <p v-else class="text-sm text-muted">
          The bot removes them from the Discord server within a few seconds. They can rejoin with an invite link, and their site
          account isn't touched. Use a ban to stop them playing.
        </p>
        <UiInput v-model="accountForm.reason" label="Reason (shown in the public audit log)" placeholder="e.g. Duplicate account" hint="Optional." />
        <UiInput v-if="accountForm.action === 'remove'" v-model="accountForm.confirm" label="Type REMOVE to confirm" autocomplete="off" />
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="accountOpen = false">Cancel</UiButton>
          <UiButton type="submit" variant="danger" :loading="busy">{{ accountForm.action === 'remove' ? 'Remove account' : 'Kick from Discord' }}</UiButton>
        </div>
      </form>
    </UiModal>

    <UiModal v-model="flagOpen" :title="flagTarget ? `Mark ${flagTarget.name}'s stats incomplete` : 'Mark stats incomplete'" size="sm">
      <form class="flex flex-col gap-4" @submit.prevent="saveFlag">
        <p class="text-sm text-muted">
          Shows an <span class="font-semibold text-text">Incomplete data</span> mark on their row of this season's leaderboard. Their stats stay
          listed. Use it when we couldn't get their numbers for a match.
        </p>
        <UiInput v-model="flagNote" label="Note (shown publicly when hovering the mark)" placeholder="e.g. Week 3 vs ELO: scoreboard lost" hint="Optional, up to 200 characters." />
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="flagOpen = false">Cancel</UiButton>
          <UiButton type="submit" :loading="busy">Save</UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
