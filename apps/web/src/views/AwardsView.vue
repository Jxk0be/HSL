<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import { useRoute, useRouter } from 'vue-router'
import AwardAdminVotes from '@/components/awards/AwardAdminVotes.vue'
import AwardBallot from '@/components/awards/AwardBallot.vue'
import AwardResults from '@/components/awards/AwardResults.vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useAwardSeasons, useAwardWinners, useSeasonAwards } from '@/composables/useAwards'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { awardGroups, samePicks, validPicks } from '@/lib/awards'
import { useAuthStore } from '@/stores/auth'

/** Season awards: vote while it's open, then the winners. ?season= for an earlier one. */
const auth = useAuthStore()
const toast = useToast()
const route = useRoute()
const router = useRouter()

const { seasons, loading: seasonsLoading } = useAwardSeasons()
/** Drafts live in the Control center. */
const published = computed(() => seasons.value.filter((s) => s.status !== 'draft'))
const seasonId = computed(() => {
  const asked = route.query.season
  return published.value.find((s) => s.season_id === asked)?.season_id ?? published.value[0]?.season_id ?? null
})
const seasonModel = computed({ get: () => seasonId.value ?? '', set: (id: string) => void router.replace({ query: { season: id } }) })
const seasonOptions = computed(() => published.value.map((s) => ({ value: s.season_id, label: s.season_name })))

const { page, ballot, loading, failed, saving, save, reload } = useSeasonAwards(seasonId)
const { winners, loading: winnersLoading } = useAwardWinners({ seasonId })
const ready = useReady(() => seasonsLoading.value || (!!seasonId.value && (loading.value || winnersLoading.value)))

const now = ref(Date.now())
useIntervalFn(() => (now.value = Date.now()), 5_000)
/** The clock closes it without a reload; the database decides. */
const open = computed(() => page.value?.status === 'open' && now.value < Date.parse(page.value.closes_at ?? ''))
const canVote = computed(() => open.value && Boolean(ballot.value && !ballot.value.problem))

// Voters see their own division; everyone else can look through them all.
const division = ref('')
watch(page, (p) => (division.value = p?.divisions.some((d) => d.id === division.value) ? division.value : (p?.divisions[0]?.id ?? '')))
const divisionTabs = computed(() => (page.value?.divisions ?? []).map((d) => ({ value: d.id, label: d.name })))
const groups = computed(() => (page.value ? awardGroups(page.value, canVote.value ? ballot.value!.division_id : division.value) : []))
const allGroups = computed(() => (page.value ? awardGroups(page.value) : []))

const blocked = computed(() => ballot.value?.blocked ?? {})
const picks = ref<string[]>([])
const saved = computed(() => validPicks(ballot.value?.votes ?? [], page.value?.nominees ?? [], blocked.value))
watch([ballot, page], () => (picks.value = [...saved.value]))
const dirty = computed(() => !samePicks(picks.value, saved.value))
/** Awards with at least one pick. */
const done = computed(() => groups.value.filter((g) => g.nominees.some((n) => picks.value.includes(n.id))).length)

/** The bar at the bottom says when it's in. */
async function send() {
  const mine = [...picks.value]
  const r = await save(mine)
  if (!r.ok) {
    // Keep what they picked (minus anyone removed meanwhile).
    picks.value = validPicks(mine, page.value?.nominees ?? [], blocked.value)
    toast.error(r.message)
  }
}
</script>

<template>
  <div>
    <PageHeader
      art="spotlight"
      :eyebrow="page ? page.season_name : 'League'"
      title="Season awards"
      description="Voted by the players. One ballot each, and never for yourself or a teammate."
    >
      <template v-if="seasonOptions.length > 1" #actions>
        <div class="w-48"><UiSelect v-model="seasonModel" label="Season" hide-label :options="seasonOptions" /></div>
      </template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed" title="The awards didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState v-else-if="!page" title="No awards yet" description="Voting opens after the season's final. Everyone who played a map gets a ballot." />

      <template v-else-if="open">
        <div class="mb-8 flex flex-wrap items-end justify-between gap-x-8 gap-y-4">
          <div class="max-w-2xl text-sm text-muted">
            <p v-if="canVote">Tap your picks, then send your ballot. You can skip an award, and change your mind until voting closes. Nobody can see who you voted for. Admins only see the totals so far.</p>
            <p v-else-if="!auth.isSignedIn">Played a map this season? Sign in to vote. These are the nominees.</p>
            <p v-else>{{ ballot?.problem }} These are the nominees.</p>
            <p class="mt-1">Voting closes <LeagueTime :iso="page.closes_at!" />. <span class="tnum text-text">{{ page.ballots }}</span> {{ page.ballots === 1 ? 'ballot is' : 'ballots are' }} in.</p>
          </div>
          <div class="flex items-center gap-4">
            <p class="text-sm text-muted">Closes in <span class="tnum font-heading text-xl text-text"><UiCountdown :to="page.closes_at!" compact /></span></p>
            <UiButton v-if="!auth.isSignedIn" variant="accent" :to="{ path: '/login', query: { redirect: route.fullPath } }">Sign in to vote</UiButton>
          </div>
        </div>
        <UiTabs v-if="!canVote && divisionTabs.length" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" class="mb-6" />
        <AwardBallot v-model="picks" :groups="groups" :blocked="blocked" :can-vote="canVote" />
        <div
          v-if="canVote"
          class="sticky bottom-tabbar z-10 mt-8 flex items-center justify-between gap-3 border border-line-strong bg-rail px-4 pt-3 pb-7 lg:bottom-0 lg:pb-3"
        >
          <p class="text-sm" role="status">
            <template v-if="ballot?.saved_at && !dirty">Your ballot is in.</template>
            <template v-else><span class="tnum font-semibold">{{ done }} of {{ groups.length }}</span> awards picked</template>
          </p>
          <UiButton variant="accent" :loading="saving" :disabled="!picks.length || (!dirty && Boolean(ballot?.saved_at))" @click="send">
            {{ ballot?.saved_at ? 'Save changes' : 'Send my ballot' }}
          </UiButton>
        </div>
      </template>

      <!-- Closed while this page was open: the results need a reload. -->
      <UiEmptyState v-else-if="page.status === 'open'" title="Voting just closed" description="Reload the page to see who won.">
        <UiButton @click="router.go(0)">See the winners</UiButton>
      </UiEmptyState>
      <UiEmptyState v-else-if="!page.ballots" title="Nobody voted" description="No ballots came in, so there are no winners this season." />
      <AwardResults v-else :winners="winners" :groups="allGroups" />

      <AwardAdminVotes
        v-if="ready && !failed && page && page.status !== 'draft' && auth.isOwner"
        :key="page.season_id"
        :season-id="page.season_id"
        :groups="allGroups"
        :live="open"
        :saved-at="ballot?.saved_at ?? null"
        class="mt-12"
      />
    </div>
  </div>
</template>
