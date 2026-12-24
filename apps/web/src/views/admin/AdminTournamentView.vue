<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import TournamentForm from '@/components/admin/tournaments/TournamentForm.vue'
import TournamentResultModal from '@/components/admin/tournaments/TournamentResultModal.vue'
import TournamentSeeds from '@/components/admin/tournaments/TournamentSeeds.vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import TournamentBracket from '@/components/tournaments/TournamentBracket.vue'
import TournamentTeams from '@/components/tournaments/TournamentTeams.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useTournament, type Result } from '@/composables/useTournaments'
import { bracketStarted, formatLines, PHASE_LABELS, rankText, sizeText, splitEntries, type TournamentEntry, type TournamentMatch } from '@/lib/tournaments'

/** Control center → one tournament: open registration, seed the teams, make the bracket, settle scores. */
const route = useRoute()
const router = useRouter()
const toast = useToast()
const store = useTournament(String(route.params.id))
const { page, loading, failed, busy, phase, entryById } = store
const ready = useReady(() => loading.value)

const t = computed(() => page.value?.tournament ?? null)
const can = computed(() => page.value?.can_staff ?? false)
const spots = computed(() => splitEntries(page.value?.entries ?? [], t.value?.max_teams ?? 0))
/** The current bracket's teams in seed order, else the ones with a spot. */
const seedable = computed(() => {
  const seeded = (page.value?.entries ?? []).filter((e) => e.seed).sort((a, b) => a.seed! - b.seed!)
  return seeded.length ? seeded : spots.value.inside
})
const canSeed = computed(() => can.value && (phase.value === 'open' || phase.value === 'closed' || (phase.value === 'live' && !bracketStarted(page.value?.matches ?? []))))
const next = computed(() => {
  switch (phase.value) {
    case 'draft': return 'Only Staff can see this. Open registration when it looks right.'
    case 'open': return 'Teams can enter. You can make the bracket early, which closes registration.'
    case 'closed': return 'Put the teams in seed order below and make the bracket.'
    case 'live': return 'Two matching reports settle a match by themselves. Settle the others here.'
    case 'complete': return 'The final is settled.'
    default: return t.value?.canceled_reason ?? ''
  }
})

const editing = ref(false)
const scoring = ref<TournamentMatch | null>(null)
async function run(action: Promise<Result>, done: string): Promise<boolean> {
  const r = await action
  if (r.ok) toast.success(done)
  else toast.error(r.message)
  return r.ok
}
async function saveResult(result: { score?: [number, number]; forfeit?: string }, reason: string) {
  if (await run(store.setResult(scoring.value!.id, result, reason), 'Saved.')) scoring.value = null
}

// One dialog for the steps that ask first.
type Ask = { kind: 'build'; seeds: string[] } | { kind: 'cancel' } | { kind: 'remove'; entry: TournamentEntry }
const ask = ref<Ask | null>(null)
const askOpen = computed({ get: () => ask.value !== null, set: (v) => !v && (ask.value = null) })
const reason = ref('')
function start(a: Ask) {
  reason.value = ''
  ask.value = a
}
const draft = computed(() => t.value?.status === 'draft')
const needsReason = computed(() => ask.value?.kind === 'remove' || (ask.value?.kind === 'cancel' && !draft.value))
const askTitle = computed(() => {
  const a = ask.value
  if (a?.kind === 'remove') return `Remove ${a.entry.name}?`
  if (a?.kind === 'build') return `Make the bracket with ${a.seeds.length} teams?`
  return draft.value ? 'Delete this draft?' : 'Cancel the tournament?'
})
async function confirm() {
  const a = ask.value
  if (!a) return
  const wasDraft = draft.value
  const ok =
    a.kind === 'build' ? await run(store.build(a.seeds), 'The bracket is out.')
    : a.kind === 'remove' ? await run(store.removeEntry(a.entry.id, reason.value.trim()), 'Team removed.')
    : await run(store.cancel(wasDraft ? undefined : reason.value.trim()), wasDraft ? 'Draft deleted.' : 'Tournament canceled.')
  if (!ok) return
  ask.value = null
  if (a.kind === 'cancel' && wasDraft) await router.replace('/admin/tournaments')
}
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Tournaments" :title="t?.name ?? 'Tournament'">
      <template #actions>
        <UiButton v-if="t && t.status !== 'draft'" variant="secondary" :to="`/tournaments/${t.id}`">Public page</UiButton>
        <UiButton variant="ghost" to="/admin/tournaments">All tournaments</UiButton>
      </template>
    </PageHeader>
    <div class="flex flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed" title="The tournament didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="store.reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState v-else-if="!page || !t || !phase" title="Tournament not found" description="It may have been deleted." />
      <template v-else>
        <div class="chamfer relative flex flex-wrap items-center justify-between gap-4 border border-line bg-surface p-4" :class="phase === 'draft' || phase === 'closed' ? 'card-accent' : ''">
          <div class="min-w-0 text-sm">
            <p class="flex flex-wrap items-center gap-2">
              <UiBadge :variant="phase === 'open' ? 'win' : phase === 'live' ? 'accent' : 'neutral'">{{ PHASE_LABELS[phase] }}</UiBadge>
              <span>Starts <LeagueTime :iso="t.starts_at" /></span>
              <span v-if="phase === 'draft' || phase === 'open'" class="text-muted">Registration closes <LeagueTime :iso="t.registration_closes_at" /></span>
            </p>
            <p class="mt-1.5">{{ sizeText(t) }} · {{ rankText(t) }} · up to {{ t.max_teams }} teams</p>
            <p v-for="f in formatLines(t)" :key="f.label" class="mt-1"><span class="text-muted">{{ f.label }}:</span> {{ f.text }}</p>
            <p class="mt-1 break-words"><span class="text-muted">Entry:</span> {{ t.entry_fee ?? 'Free' }} · <span class="text-muted">Prize pool:</span> {{ t.prize_pool ?? 'None' }}</p>
            <p class="mt-1.5 text-muted">{{ next }}</p>
          </div>
          <div v-if="can && phase !== 'canceled'" class="flex flex-wrap gap-2">
            <UiButton v-if="phase === 'draft'" variant="accent" :loading="busy" @click="run(store.open(), 'Registration is open.')">Open registration</UiButton>
            <UiButton variant="secondary" @click="editing = true">Edit</UiButton>
            <UiButton v-if="phase !== 'complete'" variant="danger" @click="start({ kind: 'cancel' })">{{ draft ? 'Delete' : 'Cancel it' }}</UiButton>
          </div>
        </div>
        <RecusedNotice v-if="!can" />

        <section v-if="page.matches.length" aria-labelledby="at-bracket">
          <h2 id="at-bracket" class="mb-4 font-heading text-2xl">Bracket</h2>
          <TournamentBracket :matches="page.matches" :entries="entryById" :can-staff="can && (phase === 'live' || phase === 'complete')" @score="scoring = $event" />
        </section>

        <section v-if="canSeed && seedable.length" aria-labelledby="at-seeds" class="max-w-2xl">
          <h2 id="at-seeds" class="font-heading text-2xl">Seeds</h2>
          <p class="mt-1 mb-4 text-sm text-muted">
            Seed 1 is the strongest. Top seeds get a bye when the bracket isn't full.
            <template v-if="phase === 'live'">You can make the bracket again until the first score comes in.</template>
          </p>
          <TournamentSeeds :entries="seedable" :remake="phase === 'live'" :busy="busy" @build="start({ kind: 'build', seeds: $event })" />
        </section>

        <section v-if="phase !== 'draft'" aria-labelledby="at-teams">
          <h2 id="at-teams" class="mb-4 font-heading text-2xl">Teams</h2>
          <TournamentTeams v-if="page.entries.length" :tournament="t" :entries="page.entries" :has-bracket="page.matches.length > 0">
            <template v-if="can && t.status === 'open'" #actions="{ entry }">
              <UiButton size="sm" variant="ghost" @click="start({ kind: 'remove', entry })">Remove<span class="sr-only"> {{ entry.name }}</span></UiButton>
            </template>
          </TournamentTeams>
          <UiEmptyState v-else title="No teams yet" description="They show up here as captains enter them." />
        </section>
      </template>
    </div>

    <TournamentForm v-model="editing" :tournament="t" :has-teams="Boolean(page?.entries.length)" @saved="store.reload()" />
    <TournamentResultModal :match="scoring" :entries="entryById" :busy="busy" @close="scoring = null" @save="saveResult" />
    <UiModal v-model="askOpen" :title="askTitle">
      <form class="flex flex-col gap-4" @submit.prevent="confirm">
        <p class="text-sm text-muted">
          <template v-if="ask?.kind === 'build'">
            Registration ends and every player gets a notification.
            <template v-if="spots.waitlist.length || spots.short.length">Teams on the waitlist or still short of players are left out.</template>
          </template>
          <template v-else-if="ask?.kind === 'remove'">Its players get a notification with your reason, and can enter with another team.</template>
          <template v-else-if="draft">Nobody has seen it, so it's gone for good.</template>
          <template v-else>It stays on the site as canceled, and every player gets a notification with your reason. This can't be undone.</template>
        </p>
        <UiInput v-if="needsReason" v-model="reason" label="Reason" required hint="Everyone can see it. 3 to 300 characters." autocomplete="off" />
        <PublicLogNotice v-if="!draft" />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="ask = null">Go back</UiButton>
          <UiButton type="submit" :variant="ask?.kind === 'build' ? 'primary' : 'danger'" :loading="busy" :disabled="needsReason && reason.trim().length < 3">
            {{ ask?.kind === 'build' ? 'Make the bracket' : ask?.kind === 'remove' ? 'Remove the team' : draft ? 'Delete the draft' : 'Cancel the tournament' }}
          </UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
