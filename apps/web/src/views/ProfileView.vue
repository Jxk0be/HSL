<script setup lang="ts">
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'
import { computed } from 'vue'
import { ChevronRight } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import ProfileForm from '@/components/profile/ProfileForm.vue'
import ProfileCustomizeForm from '@/components/profile/ProfileCustomizeForm.vue'
import InvitesCard from '@/components/profile/InvitesCard.vue'
import EmergencySubInvitesCard from '@/components/profile/EmergencySubInvitesCard.vue'
import ImportedClaimCard from '@/components/profile/ImportedClaimCard.vue'
import { useMyImportedClaims } from '@/composables/useImportedClaims'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import RankBadge from '@/components/players/RankBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import { useMyInvites } from '@/composables/useInvites'
import { useMyEmergencySubRequests } from '@/composables/useEmergencySubs'
import { useTeam } from '@/composables/useTeams'
import { useTeamDiscordPresence } from '@/composables/useDiscordPresence'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import { useAuthStore } from '@/stores/auth'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useToast } from '@/composables/useToast'
import { PLATFORM_OPTIONS } from '@/lib/validation/profile'

const auth = useAuthStore()
/** Teams can only be created during signups (the database enforces it too). */
const { season: activeSeason } = useActiveSeason()
const toast = useToast()
const invites = useMyInvites()
const esubs = useMyEmergencySubRequests()
const claims = useMyImportedClaims()
// Invite cards sit above the forms; wait for them so the forms don't jump down.
// Captains and co-captains get a reminder about teammates who aren't in the Discord (rule 3.13).
const captainTeamId = computed(() => (auth.team && (auth.team.isCaptain || auth.team.isCoCaptain) ? auth.team.id : null))
const { team: myTeam, loading: teamLoading } = useTeam(captainTeamId)
const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(captainTeamId)
const ready = useReady(() => invites.loading.value || esubs.loading.value || claims.loading.value || teamLoading.value || discordLoading.value)

const platformLabel = computed(
  () => PLATFORM_OPTIONS.find((o) => o.value === auth.profile?.platform)?.label ?? 'No platform yet',
)
const roleLabel = computed(() => {
  const t = auth.team
  if (!t) return ''
  if (t.isCaptain) return 'Captain'
  if (t.isCoCaptain) return 'Co-captain'
  return t.role === 'starter' ? 'Starter' : 'Sub'
})
/** Your page as everyone else sees it; null while there isn't one (staff-only or setup not finished). */
const publicPage = computed(() =>
  auth.user && auth.isPlayer && auth.profile?.activision_id ? `/players/${auth.user.id}` : null,
)
/** Stretches a link over its nearest positioned parent, so the whole card is clickable. */
const stretchedLink =
  'after:absolute after:inset-0 focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]'
const equippedCard = computed(() => resolveCallingCard(auth.profile?.calling_card))
</script>

<template>
  <div>
    <PageHeader eyebrow="Account" title="My Profile" />

    <div class="mx-auto grid grid-cols-1 max-w-7xl gap-6 px-4 py-6 sm:px-6 lg:grid-cols-[20rem_1fr]">
      <!-- Identity -->
      <aside class="flex flex-col gap-6">
        <UiCard>
          <CardBackdrop :card="auth.profile?.calling_card" wash="soft" class="group -m-2 flex items-center gap-4 p-2">
            <UiAvatar :src="auth.avatarUrl" :name="auth.displayName" size="lg" decorative />
            <div class="min-w-0 flex-1">
              <p class="truncate font-heading text-2xl">
                <RouterLink v-if="publicPage" :to="publicPage" class="link-hover" :class="stretchedLink">
                  {{ auth.displayName }}<span class="sr-only"> (view your public page)</span>
                </RouterLink>
                <template v-else>{{ auth.displayName }}</template>
              </p>
              <p class="truncate text-sm text-muted">
                {{ auth.profile?.activision_id ?? 'No Activision ID yet' }}
              </p>
            </div>
            <ChevronRight v-if="publicPage" class="size-5 shrink-0 text-muted transition-colors group-hover:text-text" aria-hidden="true" />
          </CardBackdrop>
          <dl class="mt-5 grid grid-cols-2 gap-3 border-t border-line pt-4 text-sm">
            <div>
              <dt class="eyebrow text-muted">Platform</dt>
              <dd class="mt-1">{{ platformLabel }}</dd>
            </div>
            <div v-if="auth.isPlayer">
              <dt class="eyebrow text-muted">Rank</dt>
              <dd class="mt-1"><RankBadge :rank="auth.profile?.cod_rank" :exception-at="auth.profile?.rank_exception_at" /><span v-if="!auth.profile?.cod_rank">Not set</span></dd>
            </div>
            <div>
              <dt class="eyebrow text-muted">Status</dt>
              <dd class="mt-1 flex flex-wrap gap-1">
                <UiBadge v-if="auth.isBanned" variant="loss">Banned</UiBadge>
                <UiBadge v-else-if="!auth.isPlayer" variant="accent">Staff only</UiBadge>
                <UiBadge v-else-if="!auth.isOnboarded" variant="outline">Setup needed</UiBadge>
                <UiBadge v-else-if="auth.team" variant="accent">{{ roleLabel }}</UiBadge>
                <UiBadge v-else-if="auth.profile?.is_free_agent" variant="win">Free agent</UiBadge>
                <UiBadge v-else>Not listed</UiBadge>
              </dd>
            </div>
          </dl>
          <p class="mt-4 text-xs text-muted">
            Your name and picture come from Discord and stay in sync automatically. Change them in Discord and the site catches up within a few minutes.
          </p>
        </UiCard>

        <UiCard eyebrow="This season" title="Team" :interactive="Boolean(auth.team)" class="group">
          <div v-if="auth.team" class="flex items-center gap-3">
            <TeamLogo :tag="auth.team.tag" :name="auth.team.name" :logo-url="auth.team.logo_url" decorative />
            <div class="min-w-0 flex-1">
              <p class="truncate font-medium">
                <RouterLink :to="`/teams/${auth.team.id}`" class="link-hover" :class="stretchedLink">{{ auth.team.name }}</RouterLink>
              </p>
              <p class="text-xs text-muted">{{ roleLabel }} · {{ auth.team.seasonName }}</p>
            </div>
            <ChevronRight class="size-5 shrink-0 text-muted transition-colors group-hover:text-text" aria-hidden="true" />
          </div>
          <div v-else class="text-sm text-muted">
            <p>You're not on a team yet.</p>
            <div class="mt-4 flex flex-wrap gap-2">
              <UiButton v-if="activeSeason?.status === 'signups'" to="/my-team" size="sm">Create a team</UiButton>
              <UiButton to="/free-agents" size="sm" variant="secondary">Free agents</UiButton>
            </div>
          </div>
        </UiCard>
      </aside>

      <!-- Edit -->
      <UiLoadGate :ready="ready" class="flex flex-col gap-6" label="Loading your profile…">
        <TeamDiscordAlert
          v-if="myTeam"
          title="Reminder for your team"
          :status="discordStatus"
          :roster="myTeam.roster"
          can-manage
        />
        <InvitesCard :state="invites" />
        <EmergencySubInvitesCard :state="esubs" />
        <ImportedClaimCard :state="claims" />
        <UiCard eyebrow="Player details" title="Edit profile">
          <ProfileForm
            v-if="auth.profile"
            :profile="auth.profile"
            :on-team="Boolean(auth.team)"
            @saved="toast.success('Profile saved.')"
          />
          <p v-else role="alert" class="text-sm text-loss">Your profile didn't load. Refresh the page to try again.</p>
        </UiCard>

        <UiCard eyebrow="Public page" title="Calling card">
          <template #actions>
            <UiButton to="/calling-cards" size="sm" variant="secondary">{{ equippedCard ? 'Change' : 'Pick one' }}</UiButton>
          </template>
          <CallingCard
            v-if="equippedCard"
            :card="equippedCard.id"
            :image="equippedCard.image"
            :label="equippedCard.name"
            :name="auth.displayName"
            :tag="auth.team?.tag"
          />
          <p v-else class="text-sm text-muted">No calling card yet. Pick one and it shows at the top of your public player page.</p>
        </UiCard>

        <UiCard eyebrow="Public page" title="Customize">
          <template v-if="auth.user" #actions>
            <UiButton :to="`/players/${auth.user.id}`" size="sm" variant="secondary">View my page</UiButton>
          </template>
          <p class="mb-4 text-sm text-muted">
            These show on your public player page next to your stats: match history, K/D trend, best maps and modes.
          </p>
          <ProfileCustomizeForm v-if="auth.profile" :profile="auth.profile" @saved="toast.success('Profile page updated.')" />
          <p v-else role="alert" class="text-sm text-loss">Your profile didn't load. Refresh the page to try again.</p>
        </UiCard>
      </UiLoadGate>
    </div>
  </div>
</template>
