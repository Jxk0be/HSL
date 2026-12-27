<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import PostBody from '@/components/players/PostBody.vue'
import RecruitingTabs from '@/components/players/RecruitingTabs.vue'
import TakeDownModal from '@/components/players/TakeDownModal.vue'
import RecruitFlyer from '@/components/team/RecruitFlyer.vue'
import TeamBanner from '@/components/team/TeamBanner.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { useRecusal } from '@/composables/useAdmin'
import { removeFlyer, removeRecruitPost, useMyRecruitInterest, useRecruitBoard, type RecruitCard } from '@/composables/useRecruiting'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { LOOKING_FOR_LABEL, spotsSummary } from '@/lib/recruiting'

const auth = useAuthStore()
const toast = useToast()
const { posts, loading, error, reload } = useRecruitBoard()
const mine = useMyRecruitInterest(() => auth.user?.id)
// Wait for your own interest list too, so cards don't flip from "Interested" to "Interest sent".
const ready = useReady(() => loading.value || mine.loading.value)

// Players who could join a team can say they're interested.
const canJoin = computed(() => auth.isSignedIn && auth.canPlay && !auth.team && !auth.isBanned)
const myTeamId = computed(() => auth.team?.id ?? null)
const isCaptain = computed(() => Boolean(auth.team && (auth.team.isCaptain || auth.team.isCoCaptain)))

const updated = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })

async function interested(p: RecruitCard) {
  const r = await mine.interested(p.postId)
  if (!r.ok) return toast.error(r.message)
  toast.success(`${p.teamName}'s captains will get a ping in their team channel. Invites show up on your profile.`)
}

// With at least one picture on the page every card keeps the space for one, so they line up.
const pictures = computed(() => posts.value.some((p) => p.flyerUrl || p.bannerUrl))

// Staff taking a flyer off, with the post staying up.
const { isRecused } = useRecusal()
const removingFlyer = ref<RecruitCard | null>(null)
const flyerOpen = computed({ get: () => removingFlyer.value !== null, set: (v) => v || (removingFlyer.value = null) })
const flyerBusy = ref(false)
async function takeFlyerOff() {
  const p = removingFlyer.value
  if (!p || flyerBusy.value) return
  flyerBusy.value = true
  const r = await removeFlyer(p.postId)
  flyerBusy.value = false
  if (!r.ok) return toast.error(r.message)
  removingFlyer.value = null
  toast.show(`${p.teamName}'s flyer was removed.`)
  await reload()
}

// Staff taking down a team's post: asked to confirm first.
const removing = ref<RecruitCard | null>(null)
const removeBusy = ref(false)
async function takeDown() {
  const p = removing.value
  if (!p || removeBusy.value) return
  removeBusy.value = true
  const r = await removeRecruitPost(p.postId)
  removeBusy.value = false
  if (!r.ok) return toast.error(r.message)
  removing.value = null
  toast.show(`${p.teamName}'s post was taken down.`)
  await reload()
}
</script>

<template>
  <div>
    <PageHeader
      art="gap"
      eyebrow="Recruiting"
      title="Teams recruiting"
      description="Teams looking for a starter or a sub. Say you're interested and the captains get a ping."
    >
      <template v-if="isCaptain" #actions>
        <UiButton to="/my-team" variant="secondary">Post for my team</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
      <RecruitingTabs />

      <p v-if="!auth.isSignedIn" class="text-sm text-muted">
        <RouterLink to="/login" class="link">Log in with Discord</RouterLink>
        to tell a team you're interested.
      </p>
      <p v-else-if="!auth.isOnboarded" class="card-accent border border-line bg-surface px-4 py-3 text-sm">
        <RouterLink to="/onboarding" class="link">Finish your profile</RouterLink>
        to tell a team you're interested.
      </p>

      <UiLoader v-if="!ready" label="Loading recruiting posts…" />
      <p v-else-if="error" role="alert" class="text-loss">{{ error }}</p>
      <UiEmptyState
        v-else-if="posts.length === 0"
        title="No teams are recruiting right now"
        description="Captains post from My team. Meanwhile, put yourself on the free agent board."
      >
        <UiButton to="/free-agents" variant="secondary">Free agents</UiButton>
      </UiEmptyState>
      <ul v-else class="grid grid-cols-1 items-start gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <li v-for="p in posts" :key="p.postId" class="chamfer relative isolate flex flex-col border border-line bg-surface">
          <!-- Under the card's cut corner, which would lose its line otherwise. -->
          <div v-if="pictures" class="relative -z-1 border-b border-line" :class="p.flyerUrl || p.bannerUrl ? '' : 'hidden sm:block'">
            <RecruitFlyer v-if="p.flyerUrl" :src="p.flyerUrl" :team-name="p.teamName">
              <template v-if="auth.isAdmin && !isRecused(p.teamId)" #actions="{ close }">
                <UiButton variant="danger" size="sm" @click="(close(), (removingFlyer = p))">Remove flyer</UiButton>
              </template>
            </RecruitFlyer>
            <TeamBanner v-else-if="p.bannerUrl" :src="p.bannerUrl" lazy class="aspect-[4/3] w-full" />
            <div v-else class="texture-crack grid aspect-[4/3] w-full place-items-center">
              <TeamLogo :tag="p.teamTag" :name="p.teamName" :logo-url="p.logoUrl" size="lg" decorative />
            </div>
          </div>
          <div class="flex flex-col p-5">
            <div class="flex items-start gap-3">
              <TeamLogo :tag="p.teamTag" :name="p.teamName" :logo-url="p.logoUrl" size="md" decorative />
              <div class="min-w-0 flex-1">
                <RouterLink :to="`/teams/${p.teamId}`" class="block truncate font-medium link-hover">{{ p.teamName }}</RouterLink>
                <p class="mt-0.5 text-xs text-muted">
                  [{{ p.teamTag }}]<template v-if="p.division"> · {{ p.division }}</template><template v-if="p.pending"> · Awaiting approval</template>
                </p>
              </div>
              <UiBadge variant="accent">{{ LOOKING_FOR_LABEL[p.lookingFor] }}</UiBadge>
            </div>
            <PostBody :height="136" :date="`Updated ${updated(p.updatedAt)}`" :name="p.teamName">
              <dl class="flex flex-col gap-2">
                <div class="flex gap-6">
                  <div>
                    <dt class="eyebrow text-muted">{{ p.roles.length > 1 ? 'Roles' : 'Role' }}</dt>
                    <dd class="mt-0.5">{{ p.roles.length ? p.roles.join(', ') : 'Any' }}</dd>
                  </div>
                  <div>
                    <dt class="eyebrow text-muted">Open</dt>
                    <dd class="mt-0.5">{{ spotsSummary(p.spots) }}</dd>
                  </div>
                </div>
                <div v-if="p.availability">
                  <dt class="eyebrow text-muted">When they play</dt>
                  <dd class="mt-0.5">{{ p.availability }}</dd>
                </div>
                <div v-if="p.note">
                  <dt class="sr-only">About the spot</dt>
                  <dd class="whitespace-pre-line text-muted">{{ p.note }}</dd>
                </div>
              </dl>
              <template #actions>
                <UiButton v-if="auth.isAdmin" size="sm" variant="ghost" @click="removing = p">
                  Take down<span class="sr-only"> {{ p.teamName }}'s post</span>
                </UiButton>
                <UiBadge v-if="myTeamId === p.teamId" variant="outline">Your team</UiBadge>
                <template v-else-if="canJoin">
                  <UiBadge v-if="mine.postIds.value.has(p.postId)" variant="accent">Interest sent</UiBadge>
                  <span v-else-if="p.aboveDivision" class="text-xs text-muted">Your rank is above {{ p.division ?? 'this division' }}</span>
                  <UiButton v-else size="sm" :loading="mine.busy.value === p.postId" @click="interested(p)">
                    I'm interested<span class="sr-only"> in {{ p.teamName }}</span>
                  </UiButton>
                </template>
              </template>
            </PostBody>
          </div>
        </li>
      </ul>
    </div>
    <UiModal
      v-model="flyerOpen"
      size="sm"
      title="Remove this flyer?"
      :description="`${removingFlyer?.teamName ?? 'The team'}'s post stays up without it, here and in #teams-recruiting. This goes in the public audit log.`"
    >
      <template #footer>
        <UiButton variant="ghost" :disabled="flyerBusy" @click="removingFlyer = null">Keep it</UiButton>
        <UiButton variant="danger" :loading="flyerBusy" @click="takeFlyerOff">Remove flyer</UiButton>
      </template>
    </UiModal>
    <TakeDownModal
      :model-value="removing !== null"
      :name="removing?.teamName ?? ''"
      channel="#teams-recruiting"
      :busy="removeBusy"
      @update:model-value="(v) => v || (removing = null)"
      @confirm="takeDown"
    />
  </div>
</template>
