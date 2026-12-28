<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import RosterList from '@/components/team/RosterList.vue'
import ManagePlayerModal from '@/components/team/ManagePlayerModal.vue'
import InvitePanel from '@/components/team/InvitePanel.vue'
import TeamRequestsPanel from '@/components/team/TeamRequestsPanel.vue'
import TeamIdentityForm from '@/components/team/TeamIdentityForm.vue'
import TeamBannerField from '@/components/team/TeamBannerField.vue'
import VodReviewPanel from '@/components/team/VodReviewPanel.vue'
import PreseasonCard from '@/components/team/PreseasonCard.vue'
import RecruitPostCard from '@/components/team/RecruitPostCard.vue'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import DivisionPicker from '@/components/team/DivisionPicker.vue'
import TeamApplicationCard from '@/components/team/TeamApplicationCard.vue'
import TeamPaymentCard from '@/components/team/TeamPaymentCard.vue'
import { useMyTeamPayment } from '@/composables/useTeamPayments'
import BringBackCard from '@/components/team/BringBackCard.vue'
import { useTeamApplication } from '@/composables/useTeamApplication'
import { useReturningTeam } from '@/composables/useReturningTeam'
import { bringBackMessage, failedInvites } from '@/lib/returningTeam'
import { useDivisions } from '@/composables/useStats'
import { divisionForRank } from '@/lib/divisionRanks'
import { useAuthStore } from '@/stores/auth'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useTeam } from '@/composables/useTeams'
import { useTeamDiscordPresence } from '@/composables/useDiscordPresence'
import { useTeamActions } from '@/composables/useTeamActions'
import { useToast } from '@/composables/useToast'
import { MAX_CO_CAPTAINS, rosterCounts, type RosterPlayer, type TeamIdentity } from '@/lib/teams'
import { site } from '@/config/site'

const auth = useAuthStore()
const toast = useToast()
const actions = useTeamActions()

async function uploadBanner(file: File) {
  if (!team.value) return
  const r = await actions.uploadBanner(team.value.id, file)
  if (!r.ok) return toast.error(r.message ?? 'Could not upload the banner.')
  toast.success('Banner updated.')
  await reload()
}
async function removeBanner() {
  if (!team.value) return
  const r = await actions.removeBanner(team.value.id)
  if (!r.ok) return toast.error(r.message ?? 'Could not remove the banner.')
  toast.success('Banner removed.')
  await reload()
}
const { season, loading: seasonLoading } = useActiveSeason()
const { team, loading: teamLoading, reload } = useTeam(() => auth.team?.id)
// Latched: reloading the team after an edit keeps the page instead of flashing the loader.
const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(() => auth.team?.id)
const { divisions, loading: divisionsLoading } = useDivisions(() => season.value?.id)
// Signups: last season's captain can bring their team back.
const { returning, loading: returningLoading } = useReturningTeam(() => season.value?.status === 'signups' && auth.isPlayer && !auth.team)
// A pending team's captain or manager: the application Staff need before approving (Season 2 on).
const { application, loading: applicationLoading, reload: reloadApplication } = useTeamApplication()
const ready = useReady(
  () =>
    applicationLoading.value ||
    seasonLoading.value || teamLoading.value || discordLoading.value || divisionsLoading.value || returningLoading.value,
)

const TABS = [
  { value: 'team', label: 'Team' },
  { value: 'vod-review', label: 'VOD review' },
] as const
const tab = ref<(typeof TABS)[number]['value']>('team')

const uid = computed(() => auth.user?.id)
const isCaptain = computed(() => team.value?.captainId === uid.value)
/** Captain powers: captain, co-captain or the team's manager. */
const canManage = computed(
  () =>
    isCaptain.value ||
    Boolean(uid.value && team.value?.coCaptainIds.includes(uid.value)) ||
    Boolean(team.value?.roster.some((p) => p.userId === uid.value && p.role === 'manager')),
)
// The entry fee, for whoever runs the team: gone from the page once the team is paid and approved.
const { paidAt, known: paymentKnown } = useMyTeamPayment(() => (canManage.value ? team.value?.id : null))
const showPayment = computed(() => paymentKnown.value && (team.value?.status === 'pending' || (team.value?.status === 'approved' && !paidAt.value)))
const hasManager = computed(() => Boolean(team.value?.roster.some((p) => p.role === 'manager')))

const counts = computed(() => rosterCounts(team.value?.roster ?? []))
const rules = computed(() => team.value?.rules)
const openSpots = computed(() => Math.max(0, (rules.value?.max_roster ?? 7) - counts.value.total))
const locked = computed(() => {
  const at = rules.value?.roster_lock_at
  return Boolean(at && new Date(at).getTime() <= Date.now())
})

// Create team
const createError = ref<string | null>(null)
/** Create the team as its manager instead of its first starter (migration team_managers). */
const createAsManager = ref(false)
/** Seasons with 2+ divisions ask which one (Season 2 on); it defaults to where the captain's rank belongs. */
const pickDivision = computed(() => divisions.value.length >= 2)
const pickedDivision = ref<string | null>(null)
const divisionChoice = computed({
  get: () => pickedDivision.value ?? (createAsManager.value ? null : (divisionForRank(divisions.value, auth.profile?.cod_rank)?.id ?? null)),
  set: (v: string | null) => (pickedDivision.value = v),
})
async function create(v: TeamIdentity) {
  if (!season.value) return
  createError.value = null
  if (pickDivision.value && !divisionChoice.value) {
    createError.value = 'Pick the division your team wants to play in.'
    return
  }
  const result = await actions.createTeam({
    seasonId: season.value.id,
    name: v.name,
    tag: v.tag,
    description: v.description,
    roleColor: v.roleColor,
    divisionId: pickDivision.value ? divisionChoice.value : null,
    asManager: createAsManager.value,
  })
  if (!result.ok) {
    createError.value = result.message
    return
  }
  if (v.logo) {
    const up = await actions.uploadLogo(result.id, v.logo)
    if (!up.ok) toast.error(up.message)
  }
  toast.success(`${v.name} is registered. Next: get 4 players on the roster.`)
  await reload()
}

// Bring last season's team back
const bringBackError = ref<string | null>(null)
async function bringBack(v: { name: string; tag: string; divisionId: string | null; asManager: boolean; invites: string[] }) {
  if (!returning.value) return
  bringBackError.value = null
  const r = await actions.bringBackTeam(returning.value, v)
  if (!r.ok) {
    bringBackError.value = r.message
    return
  }
  toast.success(bringBackMessage(v.name, r.result))
  const failed = failedInvites(r.result)
  if (failed) toast.error(failed)
  if (!r.imagesCopied) toast.error('The logo or banner could not be copied. Upload it again under Settings.')
  await reload()
  // The form was long and the team page takes its place: start at its top.
  window.scrollTo({ top: 0 })
}

// Edit identity
const settingsError = ref<string | null>(null)
async function saveIdentity(v: TeamIdentity) {
  const t = team.value
  if (!t) return
  settingsError.value = null
  if (v.name !== t.name || v.tag !== t.tag || v.description !== t.description || v.roleColor !== t.roleColor) {
    const r = await actions.updateTeam(t.id, { name: v.name, tag: v.tag, description: v.description, role_color: v.roleColor })
    if (!r.ok) {
      settingsError.value = r.message
      return
    }
  }
  if (v.logo) {
    const up = await actions.uploadLogo(t.id, v.logo)
    if (!up.ok) {
      settingsError.value = up.message
      return
    }
  }
  toast.success('Team updated.')
  await Promise.all([reload(), auth.refresh()])
}

// Manage player
const managing = ref<RosterPlayer | null>(null)
const manageOpen = ref(false)
function manage(p: RosterPlayer) {
  managing.value = p
  manageOpen.value = true
}
async function afterChange() {
  await Promise.all([reload(), auth.refresh(), reloadApplication()])
}

// Leave
const leaveOpen = ref(false)
async function leave() {
  const t = team.value
  if (!t) return
  const r = await actions.leaveTeam(t.id)
  leaveOpen.value = false
  if (!r.ok) return toast.error(r.message)
  toast.show(`You left ${t.name}. You're back on the free agent list.`)
}

// Disband (captain only)
const disbandOpen = ref(false)
async function disband() {
  const t = team.value
  if (!t) return
  const r = await actions.disbandTeam(t.id)
  disbandOpen.value = false
  if (!r.ok) return toast.error(r.message)
  toast.show(`${t.name} is disbanded. Everyone on it, you included, is back on the free agent list.`)
}

const lockDate = computed(() =>
  rules.value?.roster_lock_at
    ? new Date(rules.value.roster_lock_at).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
    : null,
)
</script>

<template>
  <div>
    <PageHeader
      art="lineup"
      :eyebrow="team ? team.seasonName : 'Captain'"
      :title="team?.name ?? auth.team?.name ?? 'My Team'"
      :description="auth.team ? undefined : season?.status === 'signups' ? 'Create a team for this season, or wait for a captain to invite you.' : 'Wait for a captain to invite you, or post as a free agent.'"
    >
      <template v-if="ready && team" #actions>
        <UiButton :to="`/teams/${team.id}`" variant="secondary" size="sm">Public page</UiButton>
        <UiButton :href="site.discordInviteUrl" variant="secondary" size="sm">Team Discord</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" label="Loading your team…" />

      <!-- No team yet -->
      <template v-else-if="!team">
        <UiEmptyState
          v-if="!auth.isPlayer"
          title="Staff-only account"
          description="You run the league but don't play, so you can't create or join a team. An Admin can change this under Admin → User roles."
        >
          <UiButton to="/admin" variant="secondary">Admin</UiButton>
        </UiEmptyState>
        <UiEmptyState
          v-else-if="!season"
          title="Team registration isn't open yet"
          description="Signups open before each season. Join the Discord to hear first."
        >
          <UiButton :href="site.discordInviteUrl">Join the Discord</UiButton>
        </UiEmptyState>
        <UiEmptyState
          v-else-if="season.status !== 'signups'"
          title="Team registration is closed"
          description="New teams can only register during signups. Post as a free agent or check teams that are recruiting, and join when a captain invites you."
        >
          <UiButton to="/free-agents">Post as a free agent</UiButton>
          <UiButton to="/teams-recruiting" variant="secondary">Teams recruiting</UiButton>
          <UiButton to="/profile" variant="secondary">See my invites</UiButton>
        </UiEmptyState>
        <div v-else class="grid grid-cols-1 items-start gap-6 lg:grid-cols-[1fr_22rem]">
          <div class="flex min-w-0 flex-col gap-6">
          <BringBackCard
            v-if="returning"
            :team="returning"
            :divisions="divisions"
            :rank="auth.profile?.cod_rank"
            :busy="actions.busy.value"
            :server-error="bringBackError"
            @submit="bringBack"
          />
          <UiCard :eyebrow="returning ? 'Or start fresh' : 'Signups open'" title="Create a team">
            <p class="mb-6 text-sm text-muted">
              You'll be the captain and first starter. Invite up to 3 more starters and 3 subs from
              the free agent list. Once you have 4 players, the team goes to League Staff for approval.
            </p>
            <UiCheckbox
              v-model="createAsManager"
              class="mb-6"
              label="Manage this team instead of playing"
              description="You'll be the captain and the team's manager, not a player: you don't use a roster spot and play only as your own team's emergency sub. The team still needs 4 players to be approved."
            />
            <DivisionPicker v-if="pickDivision" v-model="divisionChoice" :divisions="divisions" :rank="auth.profile?.cod_rank" :managing="createAsManager" class="mb-6" />
            <TeamIdentityForm submit-label="Create team" :busy="actions.busy.value" :server-error="createError" @submit="create" />
          </UiCard>
          </div>
          <UiCard eyebrow="Or" title="Join a team">
            <p class="text-sm text-muted">
              You're on the free agent list, so captains can find you and send an invite. Invites
              show up on your profile.
            </p>
            <UiButton to="/profile" variant="secondary" size="sm" class="mt-4">My invites</UiButton>
          </UiCard>
        </div>
      </template>

      <!-- Manage team -->
      <UiTabs v-else v-model="tab" :tabs="TABS" label="My team" hash-sync>
        <VodReviewPanel v-if="tab === 'vod-review'" :team-id="team.id" />
        <!-- Kept in the page while hidden so a half-filled form survives a look at the replays. -->
        <div v-show="tab === 'team'" class="flex flex-col gap-6">
          <div class="flex flex-wrap items-center gap-4">
            <TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logoUrl" size="lg" decorative />
            <div class="flex flex-wrap items-center gap-2">
              <UiBadge variant="outline">{{ team.tag }}</UiBadge>
              <UiBadge v-if="team.status === 'pending'" variant="accent">Awaiting approval</UiBadge>
              <UiBadge v-else-if="team.status === 'approved'" variant="win">Approved</UiBadge>
              <UiBadge v-else variant="loss">Removed</UiBadge>
            </div>
          </div>
          <p
            v-if="team.status === 'removed' && team.reviewNote"
            role="status"
            class="border border-loss/40 bg-loss-soft px-4 py-3 text-sm"
          >
            <strong class="text-loss">Note from league staff:</strong> {{ team.reviewNote }}
          </p>

          <TeamApplicationCard v-if="application && team.status === 'pending'" :application="application" />

          <TeamPaymentCard v-if="showPayment" :paid-at="paidAt" :approved="team.status === 'approved'" />

          <TeamDiscordAlert :status="discordStatus" :roster="team.roster" :can-manage="canManage" />

          <dl class="chamfer relative grid grid-cols-1 overflow-hidden border border-line bg-line sm:grid-cols-3" style="gap: 1px">
            <div class="bg-surface p-4">
              <dt class="eyebrow text-muted">Roster</dt>
              <dd class="tnum mt-1 font-heading text-2xl">{{ counts.total }} <span class="text-base text-muted">of {{ rules?.max_roster }}</span></dd>
            </div>
            <div class="bg-surface p-4">
              <dt class="eyebrow text-muted">Starters · Subs</dt>
              <dd class="tnum mt-1 font-heading text-2xl">
                {{ counts.starters }}/{{ rules?.max_starters }} <span class="text-muted">·</span> {{ counts.subs }}/{{ rules?.max_subs }}
              </dd>
            </div>
            <div class="bg-surface p-4">
              <dt class="eyebrow text-muted">Roster lock</dt>
              <dd class="mt-1 font-heading text-2xl">
                <span v-if="locked" class="text-loss">Locked</span>
                <span v-else-if="lockDate">{{ lockDate }}</span>
                <span v-else class="text-muted">Not set</span>
              </dd>
            </div>
          </dl>
          <p class="-mt-3 text-xs text-muted">
            Adds and drops have no limit until the roster lock. New players can play as soon as they join.
          </p>

          <div class="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_24rem]">
            <UiCard eyebrow="Roster" title="Players" :padded="true">
              <RosterList :players="team.roster" :caption="`${team.name} roster`" link-players>
                <template v-if="canManage" #actions="{ player }">
                  <UiButton
                    v-if="!player.isCaptain || isCaptain"
                    size="sm"
                    variant="ghost"
                    @click="manage(player)"
                  >
                    Manage<span class="sr-only"> {{ player.name }}</span>
                  </UiButton>
                </template>
              </RosterList>
              <div v-if="!isCaptain" class="mt-5 border-t border-line pt-4">
                <UiButton variant="danger" size="sm" @click="leaveOpen = true">Leave team</UiButton>
              </div>
              <div v-else class="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-4">
                <template v-if="team.status === 'approved'">
                  <p class="text-xs text-muted">
                    To leave, make another player captain first. Approved teams stay in the league with their record, so they
                    can't be disbanded; ask an Admin or Staff member if you need to step away.
                  </p>
                </template>
                <template v-else>
                  <p class="text-xs text-muted">To leave, make another player captain first, or disband the team.</p>
                  <UiButton variant="danger" size="sm" @click="disbandOpen = true">Disband team</UiButton>
                </template>
              </div>
            </UiCard>

            <div class="flex flex-col gap-6">
              <PreseasonCard v-if="canManage && team.status === 'approved'" :team-id="team.id" :season-id="team.seasonId" />
              <UiCard v-if="canManage" eyebrow="Matches" title="Requests">
                <TeamRequestsPanel :team-id="team.id" />
              </UiCard>
              <RecruitPostCard v-if="canManage" :team-id="team.id" :locked="locked" />
              <UiCard v-if="canManage" eyebrow="Recruit" title="Invite players">
                <InvitePanel :team-id="team.id" :open-spots="openSpots" :locked="locked" :can-invite-manager="isCaptain && !hasManager" />
              </UiCard>
              <UiCard v-if="canManage" eyebrow="Settings" title="Team identity">
                <TeamIdentityForm
                  :initial="{ name: team.name, tag: team.tag, logoUrl: team.logoUrl, description: team.description, roleColor: team.roleColor }"
                  submit-label="Save changes"
                  :busy="actions.busy.value"
                  :server-error="settingsError"
                  @submit="saveIdentity"
                />
              </UiCard>
              <UiCard v-if="canManage" eyebrow="Settings" title="Team banner">
                <TeamBannerField
                  :banner-url="team.bannerUrl"
                  :busy="actions.busy.value"
                  @upload="uploadBanner"
                  @remove="removeBanner"
                />
              </UiCard>
            </div>
          </div>

          <ManagePlayerModal
            v-model="manageOpen"
            :team-id="team.id"
            :player="managing"
            :viewer-is-captain="isCaptain"
            :starters-full="counts.starters >= (rules?.max_starters ?? 4)"
            :subs-full="counts.subs >= (rules?.max_subs ?? 3)"
            :roster-full="counts.total >= (rules?.max_roster ?? 7)"
            :has-manager="hasManager"
            :co-captains-full="team.coCaptainIds.length >= MAX_CO_CAPTAINS"
            :locked="locked"
            @changed="afterChange"
          />

          <UiModal v-model="leaveOpen" :title="`Leave ${team.name}?`" size="sm">
            <p class="text-sm text-muted">
              You'll go back on the free agent list.
              You can't join or create another team for 24 hours.
            </p>
            <template #footer>
              <UiButton variant="ghost" @click="leaveOpen = false">Stay</UiButton>
              <UiButton variant="danger" :loading="actions.busy.value" @click="leave">Leave team</UiButton>
            </template>
          </UiModal>

          <UiModal v-model="disbandOpen" :title="`Disband ${team.name}?`" size="sm">
            <div class="flex flex-col gap-3 text-sm text-muted">
              <p>
                Everyone on the roster, you included, leaves the team and goes back on the free agent list. The team's Discord role and
                channel are deleted.
              </p>
              <p>
                If the team has already been scheduled for matches, it stays on record as removed and an admin sorts out those matches.
                This can't be undone, and it's shown on the public audit log.
              </p>
            </div>
            <template #footer>
              <UiButton variant="ghost" @click="disbandOpen = false">Keep team</UiButton>
              <UiButton variant="danger" :loading="actions.busy.value" @click="disband">Disband team</UiButton>
            </template>
          </UiModal>
        </div>
      </UiTabs>
    </div>
  </div>
</template>
