<script setup lang="ts">
import { computed, ref } from 'vue'
import { ChevronRight } from 'lucide-vue-next'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import PlayerHero from '@/components/players/PlayerHero.vue'
import EmergencySubInvitesCard from '@/components/profile/EmergencySubInvitesCard.vue'
import ImportedClaimCard from '@/components/profile/ImportedClaimCard.vue'
import InvitesCard from '@/components/profile/InvitesCard.vue'
import ProfileCustomizeForm from '@/components/profile/ProfileCustomizeForm.vue'
import ProfileForm from '@/components/profile/ProfileForm.vue'
import NotificationDmsCard from '@/components/profile/NotificationDmsCard.vue'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useLevelInfo } from '@/composables/useAchievements'
import { resolveCallingCard } from '@/composables/useCallingCards'
import { useTeamDiscordPresence } from '@/composables/useDiscordPresence'
import { useMyEmergencySubRequests } from '@/composables/useEmergencySubs'
import { useMyImportedClaims } from '@/composables/useImportedClaims'
import { useMyInvites } from '@/composables/useInvites'
import { useReady } from '@/composables/useReady'
import { useTeam } from '@/composables/useTeams'
import { useToast } from '@/composables/useToast'
import { profileColorVar, SOCIALS } from '@/lib/profileExtras'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
/** Teams can only be created during signups (the database enforces it too). */
const { season: activeSeason } = useActiveSeason()
const toast = useToast()
const invites = useMyInvites()
const esubs = useMyEmergencySubRequests()
const claims = useMyImportedClaims()
// Captains and co-captains get a reminder about teammates who aren't in the Discord (rule 3.13).
const captainTeamId = computed(() => (auth.team && (auth.team.isCaptain || auth.team.isCoCaptain) ? auth.team.id : null))
const { team: myTeam, loading: teamLoading } = useTeam(captainTeamId)
const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(captainTeamId)
const { level, loading: levelLoading } = useLevelInfo(() => auth.user?.id)
// Invite cards sit above the forms; wait for them so the forms don't jump down.
const ready = useReady(
  () => invites.loading.value || esubs.loading.value || claims.loading.value || teamLoading.value || discordLoading.value || levelLoading.value,
)

const p = computed(() => auth.profile)
const roleLabel = computed(() => {
  const t = auth.team
  if (!t) return ''
  if (t.role === 'manager') return t.isCaptain ? 'Captain · Manager' : 'Manager'
  if (t.isCaptain) return 'Captain'
  if (t.isCoCaptain) return 'Co-captain'
  return t.role === 'starter' ? 'Starter' : 'Sub'
})
const team = computed(() =>
  auth.team ? { id: auth.team.id, name: auth.team.name, tag: auth.team.tag, logoUrl: auth.team.logo_url, role: roleLabel.value } : null,
)
/** Your page as everyone else sees it; null while there isn't one (non-playing or setup not finished). */
const publicPage = computed(() => (auth.user && auth.isPlayer && p.value?.activision_id ? `/players/${auth.user.id}` : null))
const equippedCard = computed(() => resolveCallingCard(p.value?.calling_card))
const accent = computed(() => profileColorVar(p.value?.profile_color))
const socials = computed(() => {
  const handles = {
    twitch: p.value?.twitch_handle,
    youtube: p.value?.youtube_handle,
    x: p.value?.x_handle,
    tiktok: p.value?.tiktok_handle,
  }
  return SOCIALS.flatMap((s) => {
    const handle = handles[s.key]
    return handle ? [{ key: s.key, label: s.label, handle, url: s.url(handle) }] : []
  })
})

type Tab = 'details' | 'page'
const tab = ref<Tab>('details')
const tabs = [
  { value: 'details' as const, label: 'Player details' },
  { value: 'page' as const, label: 'Public page' },
]
</script>

<template>
  <div>
    <PlayerHero
      eyebrow="My profile"
      :name="auth.displayName"
      :avatar-url="auth.avatarUrl"
      :calling-card="equippedCard?.id ?? null"
      :accent="accent"
      :activision-id="p?.activision_id"
      :platform="p?.platform"
      :rank="auth.isPlayer ? p?.cod_rank : null"
      :rank-exception-at="p?.rank_exception_at"
      :main-role="p?.main_role"
      :team="team"
      :no-team="auth.isPlayer ? null : 'Doesn\'t play'"
      :bio="p?.bio"
      :socials="socials"
    >
      <template #badges>
        <UiBadge v-if="auth.isBanned" variant="loss">Banned</UiBadge>
        <UiBadge v-else-if="auth.isPlayer && !auth.isOnboarded" variant="accent">Setup needed</UiBadge>
        <template v-else-if="auth.isPlayer && !auth.team">
          <UiBadge v-if="p?.is_free_agent" variant="win">Free agent</UiBadge>
          <UiBadge v-else>Not listed as a free agent</UiBadge>
        </template>
      </template>
      <template #actions>
        <UiButton v-if="publicPage" :to="publicPage" variant="secondary" size="sm">View my page</UiButton>
        <UiButton to="/calling-cards" variant="secondary" size="sm">Calling cards</UiButton>
      </template>
      <div v-if="level" class="border-t border-line-strong/60 bg-bg/80">
        <div class="mx-auto max-w-7xl px-4 py-3 sm:px-6">
          <div class="sm:w-64"><LevelBadge :level="level.level" :progress="level" /></div>
        </div>
      </div>
    </PlayerHero>

    <UiLoadGate :ready="ready" class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6" label="Loading your profile…">
      <!-- Anything waiting on you comes first (Discord DMs link here). -->
      <TeamDiscordAlert v-if="myTeam" title="Reminder for your team" :status="discordStatus" :roster="myTeam.roster" can-manage />
      <InvitesCard :state="invites" />
      <EmergencySubInvitesCard :state="esubs" />
      <ImportedClaimCard :state="claims" />

      <UiTabs v-model="tab" :tabs="tabs" label="Profile sections" hash-sync>
        <template #default="{ active }">
          <div class="grid grid-cols-1 gap-8 lg:grid-cols-[1fr_22rem]">
            <div class="min-w-0">
              <UiCard v-if="active === 'details'" eyebrow="Player details" title="Edit profile">
                <ProfileForm v-if="p" :profile="p" :on-team="Boolean(auth.team)" @saved="toast.success('Profile saved.')" />
                <p v-else role="alert" class="text-sm text-loss">Your profile didn't load. Refresh the page to try again.</p>
              </UiCard>

              <div v-else class="flex flex-col gap-6">
                <section aria-labelledby="profile-card">
                  <div class="mb-3 flex items-baseline justify-between gap-3">
                    <h2 id="profile-card" class="eyebrow-line text-muted">Calling card</h2>
                    <RouterLink to="/calling-cards" class="link text-xs">{{ equippedCard ? 'Change' : 'Pick one' }}</RouterLink>
                  </div>
                  <CallingCard
                    v-if="equippedCard"
                    :card="equippedCard.id"
                    :image="equippedCard.image"
                    :label="equippedCard.name"
                    :name="auth.displayName"
                    :tag="auth.team?.tag"
                  />
                  <p v-else class="chamfer relative border border-line bg-surface p-4 text-sm text-muted">
                    No calling card yet. Pick one and it fills the top of your player page.
                  </p>
                </section>
                <UiCard eyebrow="Public page" title="Customize">
                  <p class="mb-4 text-sm text-muted">These show at the top of your player page, above your stats and match history.</p>
                  <ProfileCustomizeForm v-if="p" :profile="p" @saved="toast.success('Profile page updated.')" />
                  <p v-else role="alert" class="text-sm text-loss">Your profile didn't load. Refresh the page to try again.</p>
                </UiCard>
              </div>
            </div>

            <aside class="flex min-w-0 flex-col gap-8">
              <section aria-labelledby="profile-team">
                <h2 id="profile-team" class="eyebrow-line mb-3 text-muted">Team<template v-if="auth.team"> · {{ auth.team.seasonName }}</template></h2>
                <RouterLink
                  v-if="auth.team"
                  :to="`/teams/${auth.team.id}`"
                  class="chamfer group relative flex items-center gap-3 border border-line bg-surface p-4 hover:border-line-strong focus-visible:ring-focus focus-visible:outline-none"
                >
                  <TeamLogo :tag="auth.team.tag" :name="auth.team.name" :logo-url="auth.team.logo_url" decorative />
                  <span class="min-w-0 flex-1">
                    <span class="block truncate font-heading text-lg leading-tight">{{ auth.team.name }}</span>
                    <span class="eyebrow block text-faint">{{ roleLabel }}</span>
                  </span>
                  <ChevronRight class="size-5 shrink-0 text-muted transition-colors group-hover:text-text" aria-hidden="true" />
                </RouterLink>
                <div v-else class="chamfer relative border border-line bg-surface p-4 text-sm text-muted">
                  <p>You're not on a team yet.</p>
                  <div class="mt-4 flex flex-wrap gap-2">
                    <UiButton v-if="activeSeason?.status === 'signups'" to="/my-team" size="sm">Create a team</UiButton>
                    <UiButton to="/free-agents" size="sm" variant="secondary">Free agents</UiButton>
                  </div>
                </div>
              </section>

              <NotificationDmsCard />

              <section aria-labelledby="profile-discord">
                <h2 id="profile-discord" class="eyebrow-line mb-3 text-muted">Name and picture</h2>
                <p class="text-sm text-muted">
                  Your name and picture come from Discord and stay in sync automatically. Change them in Discord and the site catches up within a few minutes.
                </p>
              </section>
            </aside>
          </div>
        </template>
      </UiTabs>
    </UiLoadGate>
  </div>
</template>
