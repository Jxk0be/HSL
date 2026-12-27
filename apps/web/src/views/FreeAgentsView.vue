<script setup lang="ts">
import { computed, ref } from 'vue'
import { Search } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import UiPagination from '@/components/ui/UiPagination.vue'
import FreeAgentPostForm from '@/components/players/FreeAgentPostForm.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import FreeAgentPost from '@/components/players/FreeAgentPost.vue'
import PlayerRow from '@/components/players/PlayerRow.vue'
import RecruitingTabs from '@/components/players/RecruitingTabs.vue'
import TakeDownModal from '@/components/players/TakeDownModal.vue'
import { useFreeAgentBoard, type FreeAgentCard } from '@/composables/useDirectory'
import { usePlayerFacts } from '@/composables/usePlayerFacts'
import { useFreeAgentModeration, useMyFreeAgentPost, useOpenSpots, type PostInput } from '@/composables/useFreeAgentPost'
import { useTeamInvites } from '@/composables/useInvites'
import { useTeamActions } from '@/composables/useTeamActions'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useDivisions } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { FREE_AGENT_ROLES } from '@/lib/players'
import { PLATFORM_OPTIONS, RANK_STATUS_TEXT, rankLabel } from '@/lib/validation/profile'

const auth = useAuthStore()
const toast = useToast()
const board = useFreeAgentBoard()
const { search, platform, role, division, page, pages, rows, total, loading, error } = board
const { season } = useActiveSeason()
// Season 2 on: tags and a filter by the division each player's rank belongs in (hidden with one division).
const { divisions } = useDivisions(() => season.value?.id)
const divisionTabs = computed(() =>
  divisions.value.length >= 2 ? [{ value: '', label: 'All divisions' }, ...divisions.value.map((d) => ({ value: d.id, label: d.name }))] : [],
)
const { facts, loading: factsLoading } = usePlayerFacts(computed(() => rows.value.map((p) => p.id)))
// Players who wrote a post get a card; the rest, listed without one, get a line each.
const posts = computed(() => rows.value.filter((p) => p.postId))
const others = computed(() => rows.value.filter((p) => !p.postId))
const PLATFORM_NAMES = { pc: 'PC', playstation: 'PlayStation', xbox: 'Xbox' } as const
const detail = (p: FreeAgentCard) => {
  const rank = facts.value.get(p.id)?.rank
  return [p.divisionName, rank ? rankLabel(rank) : null, p.platform ? PLATFORM_NAMES[p.platform] : null].filter(Boolean).join(' · ') || 'Free agent'
}
const rankNote = computed(() => (auth.rankStatus in RANK_STATUS_TEXT ? RANK_STATUS_TEXT[auth.rankStatus as keyof typeof RANK_STATUS_TEXT] : null))

// Your post
const myPost = useMyFreeAgentPost()
const postOpen = ref(false)
const postError = ref<string | null>(null)
const canPost = computed(() => auth.isSignedIn && auth.canPlay && !auth.team && !auth.isBanned)
async function savePost(v: PostInput) {
  postError.value = null
  const r = await myPost.save(v, season.value?.id ?? null)
  if (!r.ok) {
    postError.value = r.message
    return
  }
  postOpen.value = false
  toast.success('Your free agent post is live.')
  await board.reload()
}
async function takeDown() {
  const r = await myPost.takeDown()
  if (!r.ok) return toast.error(r.message)
  toast.show('Your post was taken down. You are still listed as a free agent.')
  await board.reload()
}

// Captains invite
const teamId = () => (auth.team && (auth.team.isCaptain || auth.team.isCoCaptain) ? auth.team.id : null)
const isCaptain = computed(() => teamId() !== null)
const spots = useOpenSpots(teamId)
const sent = useTeamInvites(teamId)
const invited = computed(() => new Set(sent.invites.value.map((i) => i.player.id)))
const actions = useTeamActions()
async function invite(p: FreeAgentCard) {
  const r = await actions.invite(auth.team!.id, p.id)
  if (!r.ok) return toast.error(r.message)
  toast.success(`Invite sent to ${p.name}.`)
  await sent.reload()
}

// Staff moderation: asked to confirm first
const mod = useFreeAgentModeration()
const removing = ref<FreeAgentCard | null>(null)
async function hide() {
  const p = removing.value
  if (!p?.postId || mod.busy.value) return
  const r = await mod.hide(p.postId)
  if (!r.ok) return toast.error(r.message)
  removing.value = null
  toast.show(`${p.name}'s post was taken down.`)
  await board.reload()
}

// Your post, the Invite buttons and the board all show together once loaded.
const ready = useReady(() => loading.value || factsLoading.value || myPost.loading.value || spots.loading.value || sent.loading.value)

const platformOptions = PLATFORM_OPTIONS.map((o) => ({ value: o.value, label: o.value === 'pc' ? 'PC' : o.label }))
const roleOptions = FREE_AGENT_ROLES.map((r) => ({ value: r, label: r }))
</script>

<template>
  <div>
    <PageHeader
      art="lone"
      eyebrow="Recruiting"
      title="Free Agents"
      description="Players looking for a team. Captains can invite them while they have an open spot."
    >
      <template v-if="ready && canPost" #actions>
        <UiButton @click="postOpen = true">{{ myPost.post.value ? 'Edit my post' : 'Post as free agent' }}</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto flex max-w-7xl flex-col gap-5 px-4 py-5 sm:px-6">
      <RecruitingTabs />

      <UiLoadGate :ready="ready" class="flex flex-col gap-5" label="Loading free agents…">
      <!-- Your post -->
      <UiCard v-if="canPost && myPost.post.value" eyebrow="Your post" title="You're on the board">
        <p class="text-sm text-muted">
          <template v-if="myPost.post.value.preferred_role">{{ myPost.post.value.preferred_role }} · </template>
          {{ myPost.post.value.availability ?? 'No availability set' }}
        </p>
        <template #actions>
          <div class="flex gap-2">
            <UiButton size="sm" variant="secondary" @click="postOpen = true">Edit</UiButton>
            <UiButton size="sm" variant="ghost" :loading="myPost.saving.value" @click="takeDown">Take down</UiButton>
          </div>
        </template>
      </UiCard>
      <p v-else-if="auth.isSignedIn && !auth.isOnboarded" class="card-accent border border-line bg-surface px-4 py-3 text-sm">
        <RouterLink to="/onboarding" class="link">Finish your profile</RouterLink>
        to appear on the free agent board.
      </p>
      <p v-else-if="auth.isSignedIn && auth.isPlayer && !auth.canPlay && rankNote" class="card-accent border border-line bg-surface px-4 py-3 text-sm">
        {{ rankNote }}
      </p>
      <p v-else-if="!auth.isSignedIn" class="text-sm text-muted">
        <RouterLink to="/login" class="link">Log in with Discord</RouterLink>
        to see Discord names, post as a free agent or invite players.
      </p>

      <!-- Filters -->
      <UiTabs v-if="divisionTabs.length" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" />
      <div class="grid grid-cols-2 gap-3 sm:grid-cols-[1fr_12rem_10rem]" role="search">
        <UiInput v-model="search" class="col-span-2 sm:col-span-1" label="Search" :placeholder="auth.isSignedIn ? 'Discord name or Activision ID' : 'Activision ID'" hide-label>
          <template #prefix>
            <Search class="size-4" aria-hidden="true" />
          </template>
        </UiInput>
        <UiSelect v-model="platform" label="Platform" hide-label :options="[{ value: '', label: 'All platforms' }, ...platformOptions]" />
        <UiSelect v-model="role" label="Role" hide-label :options="[{ value: '', label: 'All roles' }, ...roleOptions]" />
      </div>

      <!-- Board -->
      <UiLoader v-if="loading && rows.length === 0" size="panel" />
      <p v-else-if="error" role="alert" class="text-loss">{{ error }}</p>
      <UiEmptyState
        v-else-if="rows.length === 0"
        :title="search || platform || role || division ? 'No free agents match' : 'No free agents yet'"
        :description="search || platform || role || division ? 'Try a different search or clear the filters.' : 'Players appear here once they log in and finish their profile.'"
      />
      <div v-else class="flex flex-col gap-8" :aria-busy="loading">
        <section v-if="posts.length" aria-labelledby="fa-posts">
          <h2 id="fa-posts" class="eyebrow-line mb-3 text-muted">Looking for a team</h2>
          <ul class="grid grid-cols-1 items-start gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <li v-for="p in posts" :key="p.id" class="min-w-0">
              <FreeAgentPost :player="p" :facts="facts.get(p.id)">
                <template #actions>
                  <UiButton v-if="auth.isAdmin" size="sm" variant="ghost" :disabled="mod.busy.value" @click="removing = p">
                    Take down<span class="sr-only"> {{ p.name }}'s post</span>
                  </UiButton>
                  <template v-if="isCaptain && p.id !== auth.user?.id">
                    <UiBadge v-if="invited.has(p.id)" variant="accent">Invited</UiBadge>
                    <UiButton v-else-if="spots.open.value > 0" size="sm" :disabled="actions.busy.value" @click="invite(p)">
                      Invite to team<span class="sr-only"> {{ p.name }}</span>
                    </UiButton>
                  </template>
                </template>
              </FreeAgentPost>
            </li>
          </ul>
        </section>
        <section v-if="others.length" aria-labelledby="fa-others">
          <h2 id="fa-others" class="eyebrow-line mb-3 text-muted">{{ posts.length ? 'Also available' : 'Available' }}</h2>
          <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2 sm:gap-3 lg:grid-cols-3">
            <li v-for="p in others" :key="p.id" class="min-w-0">
              <PlayerRow :id="p.id" :name="p.name" :avatar-url="p.avatarUrl" :card="p.callingCard" :detail="detail(p)" :facts="facts.get(p.id)">
                <template v-if="isCaptain && p.id !== auth.user?.id && (invited.has(p.id) || spots.open.value > 0)" #actions>
                  <UiBadge v-if="invited.has(p.id)" variant="accent">Invited</UiBadge>
                  <UiButton v-else size="sm" :disabled="actions.busy.value" @click="invite(p)">Invite<span class="sr-only"> {{ p.name }}</span></UiButton>
                </template>
              </PlayerRow>
            </li>
          </ul>
        </section>
      </div>

      <UiPagination v-model="page" :pages="pages" :total="total" label="Free agent pages" />
      </UiLoadGate>
    </div>

    <TakeDownModal
      :model-value="removing !== null"
      :name="removing?.name ?? ''"
      channel="#free-agents"
      :busy="mod.busy.value"
      @update:model-value="(v) => v || (removing = null)"
      @confirm="hide"
    />

    <UiModal
      v-model="postOpen"
      :title="myPost.post.value ? 'Edit your free agent post' : 'Post as a free agent'"
      description="Your Activision ID and platform come from your profile."
    >
      <FreeAgentPostForm
        :initial="myPost.post.value"
        :busy="myPost.saving.value"
        :error="postError"
        @submit="savePost"
        @cancel="postOpen = false"
      />
    </UiModal>
  </div>
</template>
