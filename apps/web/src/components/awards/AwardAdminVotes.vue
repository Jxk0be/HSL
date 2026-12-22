<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useDocumentVisibility, useIntervalFn } from '@vueuse/core'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { loadAwardBallots } from '@/composables/useAwards'
import { awardStandings, voteText, type AwardBallots, type AwardGroup } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'

/** Admins only (the database checks): who is ahead in each award and every ballot, also while voting is open. */
const props = defineProps<{ seasonId: string; groups: AwardGroup[]; live: boolean; savedAt: string | null }>()

/** null while loading or after a failed first load. */
const data = ref<AwardBallots | null>(null)
const failed = ref(false)
async function load() {
  const r = await loadAwardBallots(props.seasonId)
  failed.value = !r
  // A failed refresh keeps the last numbers.
  if (r) data.value = r
}
// Also right after the Admin's own ballot is saved, and when voting closes.
watch([() => props.savedAt, () => props.live], load, { immediate: true })
const visibility = useDocumentVisibility()
useIntervalFn(() => {
  if (props.live && visibility.value === 'visible') void load()
}, 20_000)

const title = (g: AwardGroup) => [g.divisionName, g.label].filter(Boolean).join(' ')
const awards = computed(() =>
  data.value ? props.groups.map((g) => ({ key: g.key, title: title(g), voted: data.value!.voted[g.key] ?? 0, rows: awardStandings(g, data.value!) })) : [],
)
const voters = computed(() => data.value?.voters ?? [])

const shownId = ref<string | null>(null)
const shown = computed(() => voters.value.find((v) => v.user_id === shownId.value))
const picks = computed(() => {
  const votes = shown.value?.votes
  return votes ? props.groups.map((g) => ({ key: g.key, title: title(g), names: g.nominees.filter((n) => votes.includes(n.id)).map((n) => shortGamertag(n.name)) })) : []
})
const modalOpen = computed({
  get: () => !!shown.value,
  set: (open) => {
    if (!open) shownId.value = null
  },
})
</script>

<template>
  <section id="admin" aria-labelledby="aw-admin" class="flex scroll-mt-20 flex-col gap-8 border-t border-line pt-8">
    <div>
      <h2 id="aw-admin" class="font-heading text-2xl">{{ live ? 'The vote so far' : 'Full vote' }}</h2>
      <p class="text-sm text-muted">Only Admins see this. Percentages are the share of people voting in that award.<template v-if="live"> Updates by itself.</template></p>
    </div>
    <p v-if="failed" role="alert" class="text-sm text-loss">{{ data ? "The latest votes didn't load. These may be out of date." : "The votes didn't load. Refresh the page." }}</p>
    <UiLoader v-if="!data && !failed" size="panel" />
    <template v-if="data">
      <div class="grid grid-cols-1 items-start gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <div v-for="a in awards" :key="a.key" class="chamfer relative min-w-0 border border-line bg-surface p-4">
          <h3 class="font-heading text-xl">{{ a.title }}</h3>
          <p class="text-xs text-muted"><span class="tnum">{{ a.voted }}</span> {{ a.voted === 1 ? 'person' : 'people' }} voted</p>
          <ol v-if="a.voted" class="mt-3 flex flex-col gap-2 text-sm">
            <li v-for="r in a.rows.filter((x) => x.votes)" :key="r.nominee.id">
              <span class="flex items-baseline justify-between gap-3">
                <span class="min-w-0 truncate" :class="r.leading ? 'font-semibold' : 'text-muted'">{{ shortGamertag(r.nominee.name) }}<span v-if="r.leading" class="sr-only"> (leading)</span></span>
                <span class="shrink-0 text-xs text-muted">{{ voteText(r.votes) }} <span class="tnum ml-1 text-sm" :class="r.leading ? 'font-bold text-text' : ''">{{ r.percent }}%</span></span>
              </span>
              <span class="mt-1 block h-1 bg-track" aria-hidden="true">
                <span class="block h-full" :class="r.leading ? 'bg-brand' : 'bg-line-strong'" :style="{ width: `${r.percent}%` }" />
              </span>
            </li>
          </ol>
        </div>
      </div>

      <div>
        <h3 class="eyebrow-line mb-3 text-muted">Everyone's ballots</h3>
        <p v-if="!voters.length" class="text-sm text-muted">Nobody has voted yet.</p>
        <ul v-else class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-4">
          <li v-for="v in voters" :key="v.user_id" class="min-w-0">
            <button
              type="button"
              class="ring-focus flex min-h-14 w-full cursor-pointer items-center gap-2.5 border border-line bg-surface px-3 py-2 text-left text-sm hover:border-line-strong hover:bg-surface-2"
              @click="shownId = v.user_id"
            >
              <UiAvatar :src="v.avatar_url" :name="shortGamertag(v.name)" size="sm" decorative />
              <span class="min-w-0 flex-1">
                <span class="block truncate font-semibold">{{ shortGamertag(v.name) }}</span>
                <span class="block truncate text-xs text-muted">{{ [v.team_tag, v.votes ? null : 'Votes not shown'].filter(Boolean).join(' · ') }}</span>
              </span>
            </button>
          </li>
        </ul>
      </div>
    </template>

    <UiModal v-model="modalOpen" :title="shown ? `${shortGamertag(shown.name)}'s ballot` : 'Ballot'">
      <template v-if="shown">
        <p class="text-sm text-muted">Sent <LeagueTime :iso="shown.saved_at" /></p>
        <dl v-if="shown.votes" class="mt-4 divide-y divide-line text-sm">
          <div v-for="p in picks" :key="p.key" class="flex justify-between gap-4 py-2.5">
            <dt class="shrink-0 text-muted">{{ p.title }}</dt>
            <dd class="min-w-0 text-right" :class="p.names.length ? 'font-semibold' : 'text-faint'">{{ p.names.join(', ') || 'Skipped' }}</dd>
          </div>
        </dl>
        <p v-else class="mt-4 text-sm">This ballot was sent while the page still said nobody could see votes, so its picks stay hidden. They count in the totals above, and show here if this person saves their ballot again.</p>
      </template>
    </UiModal>
  </section>
</template>
