<script setup lang="ts">
import { site } from '@/config/site'
import { computed, ref, watch } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import { useRouter } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import PickemBoard from '@/components/pickem/PickemBoard.vue'
import PickemBracket from '@/components/pickem/PickemBracket.vue'
import PickemEveryone from '@/components/pickem/PickemEveryone.vue'
import PickemWeek from '@/components/pickem/PickemWeek.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'
import { useSeasonSchedule } from '@/composables/useMatches'
import { usePickem } from '@/composables/usePickem'
import { usePlayoffBracket, usePlayoffSeason } from '@/composables/usePlayoffs'
import { useReady } from '@/composables/useReady'
import { useDivisionChoice } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { pickemPrizes } from '@/config/pickem'
import { roundOneStart } from '@/lib/bracket'
import { FINAL_MAPS, bracketScore, cleanPicks, crowdShare, picksLeft, weekToShow, type Picks } from '@/lib/pickem'
import { useAuthStore } from '@/stores/auth'

/** Pick'em: a full playoff bracket per person, and a winner per match in the regular season. Nothing is at stake. */
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()
const { season, loading: seasonLoading } = usePlayoffSeason()
const seasonId = computed(() => season.value?.id)
// With 2+ divisions there's a bracket to pick in each.
const { division, divisionId, tabs: divisionTabs, loading: divisionsLoading } = useDivisionChoice(seasonId)
const { bracket, matches: bracketMatches, loading: bracketLoading } = usePlayoffBracket(seasonId, divisionId)
const { matches, loading: scheduleLoading } = useSeasonSchedule(seasonId)
const week = ref<number | null>(null)
const { bracketOpen, myBracket, myPicks, playoffBoard, seasonBoard, weekBoard, crowd, loading, failed, saving, saveBracket, pickMatch, reload } = usePickem(seasonId, week, divisionId)
const ready = useReady(() => seasonLoading.value || (!!seasonId.value && (divisionsLoading.value || bracketLoading.value || scheduleLoading.value || loading.value)))

const now = ref(Date.now())
useIntervalFn(() => (now.value = Date.now()), 5_000)

// ---- Playoffs --------------------------------------------------------------------------------
const seeds = computed(() => bracket.value?.seeds ?? [])
const closesAt = computed(() => roundOneStart(bracketMatches.value, bracket.value?.times.start))
/** The clock closes it without a reload; the database decides. */
const open = computed(() => bracketOpen.value && now.value < Date.parse(closesAt.value))
const picks = ref<Picks>({})
const finalMaps = ref<number | null>(null)
const left = computed(() => picksLeft(picks.value) + (finalMaps.value ? 0 : 1))
const dirty = computed(() => {
  const saved = myBracket.value
  if (!saved) return Object.keys(picks.value).length > 0 || finalMaps.value !== null
  return finalMaps.value !== saved.finalMaps || Object.keys(saved.picks).some((k) => saved.picks[k] !== picks.value[k])
})

// A draft survives signing in (people arrive from Discord signed out) and closing the tab.
const draftKey = () => `hal:pickem-draft:${[seasonId.value, divisionId.value].filter(Boolean).join(':')}`
function readDraft(): { picks: Picks; finalMaps: number | null } | null {
  try {
    return JSON.parse(localStorage.getItem(draftKey()) ?? 'null')
  } catch {
    return null
  }
}
function storeDraft() {
  if (!open.value) return
  try {
    if (dirty.value) localStorage.setItem(draftKey(), JSON.stringify({ picks: picks.value, finalMaps: finalMaps.value }))
    else localStorage.removeItem(draftKey())
  } catch {
    // Private mode: no draft.
  }
}
let filledFor = ''
watch(
  [ready, seeds, () => myBracket.value?.savedAt, open, loading],
  () => {
    if (!ready.value || loading.value || !seeds.value.length) return
    // Once per saved version, so a realtime reload never wipes picks in progress.
    const key = `${auth.user?.id}:${myBracket.value?.savedAt}:${open.value}:${seeds.value.map((t) => t.id).join()}`
    if (key === filledFor) return
    filledFor = key
    const from = (open.value ? readDraft() : null) ?? myBracket.value
    picks.value = cleanPicks(from?.picks ?? {}, seeds.value)
    finalMaps.value = from?.finalMaps ?? null
  },
  { immediate: true },
)
watch([picks, finalMaps], () => {
  // Only for the bracket the picks belong to: not while another division's is still loading.
  if (!loading.value) storeDraft()
})

const signIn = () => router.push({ path: '/login', query: { redirect: router.currentRoute.value.fullPath } })
async function save() {
  if (!auth.isSignedIn) return void signIn()
  if (left.value || !finalMaps.value) return
  const first = !myBracket.value
  const r = await saveBracket(picks.value, finalMaps.value)
  if (!r.ok) return void toast.error(r.message)
  storeDraft()
  toast.success(first ? "You're in. You can change your bracket until round 1 starts." : 'Bracket updated.')
}
const score = computed(() => (myBracket.value ? bracketScore(myBracket.value.picks, bracketMatches.value, seeds.value) : null))
const championVotes = computed(() =>
  seeds.value
    .map((team) => ({ team, share: crowdShare(crowd.value, 'F', team.id) ?? 0 }))
    .filter((c) => c.share)
    .sort((a, b) => b.share - a.share),
)
const prize = computed(() => resolveCallingCard(pickemPrizes[season.value?.name ?? '']))

// ---- Weekly ----------------------------------------------------------------------------------
const weekly = computed(() => matches.value.filter((m) => m.stage === 'regular' && m.counted))
/** Season 1's regular season was over before pick'em existed: no tab unless there's something in it. */
const hasWeekly = computed(
  () => seasonBoard.value.length > 0 || Object.keys(myPicks.value).length > 0 || weekly.value.some((m) => m.status === 'scheduled' || m.status === 'checkin_open'),
)
watch(weekly, (list) => (week.value ??= weekToShow(list)), { immediate: true })
const weekTabs = computed(() =>
  [...new Set(weekly.value.map((m) => m.week))].sort((a, b) => a - b).map((w) => ({ value: String(w), label: `Week ${w}` })),
)
const weekModel = computed({ get: () => String(week.value ?? ''), set: (w: string) => (week.value = Number(w)) })
const weekMatches = computed(() => weekly.value.filter((m) => m.week === week.value))
async function pick(matchId: string, teamId: string) {
  if (!auth.isSignedIn) return void signIn()
  const r = await pickMatch(matchId, teamId)
  if (!r.ok) toast.error(r.message)
}

type Tab = 'playoffs' | 'weekly'
const tab = ref<Tab>('playoffs')
const tabs = computed<{ value: Tab; label: string }[]>(() => [
  ...(seeds.value.length || !hasWeekly.value ? [{ value: 'playoffs' as const, label: 'Playoffs' }] : []),
  ...(hasWeekly.value ? [{ value: 'weekly' as const, label: 'Weekly' }] : []),
])
watch(tabs, (list) => {
  if (!list.some((t) => t.value === tab.value)) tab.value = list[0]!.value
})
</script>

<template>
  <div>
    <PageHeader
      art="backs"
      eyebrow="Play along"
      title="Pick'em"
      description="Call the winners and climb the board. It's free, and open to anyone with a Discord account: you don't need a team."
    >
      <template #actions><UiButton to="/playoffs" variant="secondary">Bracket</UiButton></template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="!season" title="No season yet" description="Pick'em opens with the next season's schedule." />
      <UiEmptyState v-else-if="failed" title="Pick'em didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <UiTabs v-else v-model="tab" :tabs="tabs" label="Pick'em" hash-sync hide-single>
        <!-- Playoffs -->
        <template v-if="tab === 'playoffs'">
          <UiTabs v-if="divisionTabs.length" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" class="mb-6" />
          <UiEmptyState
            v-if="!seeds.length"
            title="Bracket picks aren't open yet"
            :description="site.playoffsTbd ? 'The playoffs are TBD. Bracket picks open once there\'s a bracket.' : 'They open as soon as the regular season ends and the top 8 are set.'"
          />
          <div v-else class="grid grid-cols-1 gap-8 lg:grid-cols-[minmax(0,1fr)_20rem]">
            <section aria-labelledby="pk-bracket" class="flex min-w-0 flex-col gap-4">
              <div class="flex flex-wrap items-end justify-between gap-x-6 gap-y-2">
                <div>
                  <h2 id="pk-bracket" class="font-heading text-2xl">
                    {{ open ? 'Your bracket' : myBracket ? 'How your bracket did' : 'Picks are closed' }}
                  </h2>
                  <p class="text-sm text-muted">
                    <template v-if="open">
                      Tap the team you think wins each match. Picks close when round 1 starts: <LeagueTime :iso="closesAt" />.
                    </template>
                    <template v-else-if="score">
                      <span class="tnum font-semibold text-text">{{ score.points }}</span> points so far,
                      <span class="tnum">{{ score.possible }}</span> still possible. The percentages show how everyone picked.
                    </template>
                    <template v-else>Round 1 has started and you didn't send in a bracket. Follow the board to see who calls it best.</template>
                  </p>
                </div>
                <p v-if="open" class="text-sm text-muted">
                  Closes in <span class="tnum font-heading text-xl text-text"><UiCountdown :to="closesAt" compact /></span>
                </p>
              </div>

              <PickemBracket v-if="open || myBracket" v-model="picks" :seeds="seeds" :matches="bracketMatches" :open="open" :crowd="crowd" />

              <fieldset v-if="open" class="chamfer relative border border-line bg-surface px-4 py-3">
                <legend class="sr-only">How many maps does the final go?</legend>
                <div class="flex flex-wrap items-center gap-x-6 gap-y-3">
                  <p class="min-w-0 flex-1 basis-64 text-sm">
                    <span class="font-semibold">How many maps does the final go?</span>
                    <span class="text-muted"> Breaks ties: the closest guess is ahead.</span>
                  </p>
                  <span class="flex gap-2">
                    <label
                      v-for="n in FINAL_MAPS"
                      :key="n"
                      class="tnum relative grid size-11 cursor-pointer place-items-center border text-lg font-bold has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
                      :class="finalMaps === n ? 'border-brand bg-brand text-on-brand' : 'border-line-strong hover:bg-surface-2'"
                    >
                      <input v-model="finalMaps" type="radio" name="final-maps" :value="n" class="sr-only" />{{ n }}<span class="sr-only"> maps</span>
                    </label>
                  </span>
                </div>
              </fieldset>
              <p v-else-if="myBracket" class="text-sm text-muted">
                Your tiebreaker: the final goes <span class="tnum text-text">{{ myBracket.finalMaps }}</span> maps.
              </p>

              <div
                v-if="open"
                class="sticky bottom-tabbar z-10 flex flex-wrap items-center justify-between gap-3 border border-line-strong bg-rail px-4 py-3 lg:bottom-0"
              >
                <p class="text-sm" role="status">
                  <template v-if="left"><span class="tnum font-semibold">{{ left }}</span> {{ left === 1 ? 'pick' : 'picks' }} to go</template>
                  <template v-else-if="dirty">{{ myBracket ? 'You have changes to save' : 'Your bracket is ready' }}</template>
                  <template v-else>Saved. You can change it until round 1 starts.</template>
                </p>
                <UiButton variant="accent" :loading="saving" :disabled="auth.isSignedIn && (left > 0 || !dirty)" @click="save">
                  {{ !auth.isSignedIn ? 'Sign in to play' : myBracket ? 'Save changes' : 'Lock in my bracket' }}
                </UiButton>
              </div>

              <PickemEveryone v-if="auth.isOwner && seasonId" class="mt-6" :season-id="seasonId" :division-id="divisionId" :people="playoffBoard" :seeds="seeds" :matches="bracketMatches" />
            </section>

            <aside class="flex min-w-0 flex-col gap-8">
              <section v-if="prize" aria-labelledby="pk-prize" class="flex flex-col gap-3">
                <h2 id="pk-prize" class="eyebrow-line text-muted">For the winner</h2>
                <CallingCard :card="prize.id" :image="prize.image" :label="prize.name" :name="auth.isSignedIn ? auth.displayName : 'You?'" />
                <p class="text-sm text-muted">
                  <span class="font-semibold text-text">{{ prize.name }}</span>, a one-of-a-kind calling card only the winner can equip.
                </p>
              </section>
              <section aria-labelledby="pk-board" class="flex flex-col gap-3">
                <h2 id="pk-board" class="eyebrow-line text-muted">{{ open ? 'Brackets in' : 'Leaderboard' }}</h2>
                <p v-if="open && !playoffBoard.length" class="text-sm text-muted">Nobody is in yet. Be the first.</p>
                <p v-else-if="open" class="text-sm text-muted">
                  <span class="tnum text-2xl font-bold text-text">{{ playoffBoard.length }}</span>
                  {{ playoffBoard.length === 1 ? 'person is' : 'people are' }} in so far. Everyone's picks show here once round 1 starts.
                </p>
                <PickemBoard v-else :rows="playoffBoard" :teams="seeds" empty="Nobody sent in a bracket this season." />
              </section>
              <section v-if="championVotes.length" aria-labelledby="pk-crowd" class="flex flex-col gap-3">
                <h2 id="pk-crowd" class="eyebrow-line text-muted">Picked to win it all</h2>
                <ul class="flex flex-col gap-2">
                  <li v-for="c in championVotes" :key="c.team.id" class="flex items-center gap-2.5 text-sm">
                    <TeamLogo :tag="c.team.tag" :logo-url="c.team.logoUrl" size="sm" decorative />
                    <span class="min-w-0 flex-1 truncate">{{ c.team.name }}</span>
                    <span class="tnum font-bold">{{ c.share }}%</span>
                  </li>
                </ul>
              </section>
              <section aria-labelledby="pk-rules" class="flex flex-col gap-2 text-sm text-muted">
                <h2 id="pk-rules" class="eyebrow-line">How it works</h2>
                <p>
                  Quarterfinals are worth <span class="tnum">1</span> point, semifinals <span class="tnum">2</span> and the final
                  <span class="tnum">4</span>. Most points wins.
                </p>
              </section>
            </aside>
          </div>
        </template>

        <!-- Weekly -->
        <div v-else class="grid grid-cols-1 gap-8 lg:grid-cols-[minmax(0,1fr)_20rem]">
          <section aria-label="Weekly picks" class="min-w-0">
            <UiTabs v-model="weekModel" :tabs="weekTabs" label="Week" variant="pill">
              <div class="flex flex-col gap-4 pt-2">
                <p class="text-sm text-muted">Tap the winner of each match. Picks save by themselves and close when the match starts.</p>
                <PickemWeek :matches="weekMatches" :picks="myPicks" :crowd="crowd" :now="now" @pick="pick" />
              </div>
            </UiTabs>
          </section>
          <aside class="flex min-w-0 flex-col gap-8">
            <section aria-labelledby="pk-week" class="flex flex-col gap-3">
              <h2 id="pk-week" class="eyebrow-line text-muted">Week {{ week }}</h2>
              <PickemBoard :rows="weekBoard" empty="No picked match has a result yet." />
            </section>
            <section aria-labelledby="pk-season" class="flex flex-col gap-3">
              <h2 id="pk-season" class="eyebrow-line text-muted">Season</h2>
              <PickemBoard :rows="seasonBoard" empty="The season board fills in with the first results." />
              <p class="text-sm text-muted">One point per right pick. If people tie, fewer misses is ahead.</p>
            </section>
          </aside>
        </div>
      </UiTabs>
    </div>
  </div>
</template>
