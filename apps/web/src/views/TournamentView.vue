<script setup lang="ts">
import { computed, watch } from 'vue'
import { useRoute } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import TournamentBracket from '@/components/tournaments/TournamentBracket.vue'
import TournamentMyMatch from '@/components/tournaments/TournamentMyMatch.vue'
import TournamentMyTeam from '@/components/tournaments/TournamentMyTeam.vue'
import TournamentRegister from '@/components/tournaments/TournamentRegister.vue'
import TournamentTeams from '@/components/tournaments/TournamentTeams.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { site } from '@/config/site'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useTournament, type Result } from '@/composables/useTournaments'
import { formatLines, nextMatchOf, PHASE_LABELS, rankText, sizeText } from '@/lib/tournaments'
import { useAuthStore } from '@/stores/auth'

/** One tournament: enter a team, answer an invite, follow the bracket, report your match. */
const route = useRoute()
const auth = useAuthStore()
const toast = useToast()
const store = useTournament(String(route.params.id))
const { page, loading, failed, busy, phase, started, entryById } = store
const ready = useReady(() => loading.value)

const t = computed(() => page.value?.tournament ?? null)
watch(t, (x) => x && (document.title = `${x.name} · ${site.shortName}`))
const myEntry = computed(() => entryById.value.get(page.value?.my_entry_id ?? '') ?? null)
const myMatch = computed(() => (phase.value === 'live' ? nextMatchOf(page.value?.matches ?? [], page.value?.my_entry_id ?? null) : null))
const invites = computed(() => (phase.value === 'open' && !myEntry.value ? (page.value?.my_invites ?? []).flatMap((id) => entryById.value.get(id) ?? []) : []))
const winner = computed(() => entryById.value.get(t.value?.winner_entry_id ?? '') ?? null)
const facts = computed(() => (t.value ? [
  { label: 'Teams', value: `Up to ${t.value.max_teams}, single elimination` },
  { label: 'Team size', value: sizeText(t.value) },
  { label: 'Ranks', value: rankText(t.value) },
  ...formatLines(t.value).map((f) => ({ label: f.label, value: f.text })),
] : []))

async function run(action: Promise<Result>, done: string) {
  const r = await action
  if (r.ok) toast.success(done)
  else toast.error(r.message)
}
</script>

<template>
  <div>
    <PageHeader art="formation" eyebrow="Tournament" :title="t?.name ?? 'Tournament'">
      <template v-if="t" #actions>
        <UiButton v-if="auth.isAdmin" variant="secondary" :to="`/admin/tournaments/${t.id}`">Run this tournament</UiButton>
        <UiButton variant="ghost" to="/tournaments">All tournaments</UiButton>
      </template>
    </PageHeader>
    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed" title="The tournament didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="store.reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState v-else-if="!page || !t || !phase" title="Tournament not found" description="It may have been removed.">
        <UiButton variant="secondary" to="/tournaments">All tournaments</UiButton>
      </UiEmptyState>

      <div v-else class="flex flex-col gap-8">
        <!-- The bracket needs the full width; what the viewer has to do comes before it. -->
        <div v-if="phase === 'canceled'" class="chamfer relative border border-line-strong bg-surface p-4" role="status">
          <p class="font-semibold">This tournament is canceled.</p>
          <p class="mt-1 text-sm text-muted">{{ t.canceled_reason }}</p>
        </div>
        <div
          v-if="winner"
          class="chamfer texture-crack card-accent relative flex items-center gap-4 border border-line-strong bg-surface px-5 py-4 [--card-accent:var(--color-text)] [--chamfer-line:var(--color-line-strong)]"
          role="status"
        >
          <TeamLogo :tag="winner.tag" :name="winner.name" :logo-url="winner.logo_url" size="lg" decorative />
          <div class="min-w-0">
            <p class="eyebrow-line text-muted">Winner</p>
            <p class="font-heading text-3xl break-words">{{ winner.name }}</p>
          </div>
        </div>
        <TournamentMyMatch
          v-if="myMatch && myEntry"
          class="w-full max-w-xl"
          :tournament="t"
          :match="myMatch"
          :entry="myEntry"
          :entries="entryById"
          :started="started"
          :busy="busy"
          @report="(h, a) => run(store.report(myMatch!.id, h, a), 'Score sent.')"
        />
        <section v-if="page.matches.length" aria-labelledby="t-bracket">
          <h2 id="t-bracket" class="mb-4 font-heading text-2xl">Bracket</h2>
          <TournamentBracket :matches="page.matches" :entries="entryById" :my-entry-id="page.my_entry_id" />
        </section>
        <div class="grid grid-cols-1 items-start gap-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
          <aside class="flex flex-col gap-4 lg:order-2">
            <UiCard v-for="e in invites" :key="e.id" accent="red" eyebrow="Invite" :title="e.name">
              <p class="text-sm text-muted">They want you on the team. You can only play for one team in this tournament.</p>
              <p v-if="page.my_problem" class="mt-2 text-sm text-loss">{{ page.my_problem }}</p>
              <div class="mt-4 flex gap-2">
                <UiButton variant="accent" :disabled="Boolean(page.my_problem)" :loading="busy" @click="run(store.answer(e.id, true), `You're on ${e.name}.`)">Accept</UiButton>
                <UiButton variant="secondary" :disabled="busy" @click="run(store.answer(e.id, false), 'Invite declined.')">Decline</UiButton>
              </div>
            </UiCard>
            <TournamentMyTeam
              v-if="myEntry && phase !== 'canceled'"
              :tournament="t"
              :entry="myEntry"
              :entries="page.entries"
              :phase="phase"
              :busy="busy"
              @invite="(id) => run(store.invite(myEntry!.id, id), 'Invite sent.')"
              @remove="(id) => run(store.removePlayer(myEntry!.id, id), id === auth.user?.id ? 'You left the team.' : 'Taken off the team.')"
              @withdraw="run(store.withdraw(myEntry!.id), 'Your team is out of the tournament.')"
            />
            <TournamentRegister
              v-else-if="phase === 'open'"
              :tournament="t"
              :problem="page.my_problem"
              :busy="busy"
              @register="(name, tag) => run(store.register(name, tag), 'Your team is entered.')"
              @league="(id) => run(store.registerLeagueTeam(id), 'Your team is entered.')"
            />
            <UiCard title="Entry and prize">
              <dl class="grid grid-cols-2 gap-3">
                <div class="min-w-0"><dt class="eyebrow text-muted">Entry</dt><dd class="mt-0.5 text-lg font-semibold break-words">{{ t.entry_fee ?? 'Free' }}</dd></div>
                <div class="min-w-0"><dt class="eyebrow text-muted">Prize pool</dt><dd class="mt-0.5 text-lg font-semibold break-words">{{ t.prize_pool ?? 'None' }}</dd></div>
              </dl>
              <p v-if="t.entry_fee || t.prize_pool" class="mt-3 text-sm text-muted">
                {{ site.tournamentMoney }}
                <a :href="site.discordInviteUrl" target="_blank" rel="noopener" class="link">Open Discord</a>
              </p>
            </UiCard>
            <UiCard title="Format">
              <p class="mb-3"><UiBadge :variant="phase === 'open' ? 'win' : phase === 'live' ? 'accent' : 'neutral'">{{ PHASE_LABELS[phase] }}</UiBadge></p>
              <dl class="flex flex-col gap-3 text-sm">
                <div><dt class="eyebrow text-muted">Starts</dt><dd class="mt-0.5"><LeagueTime :iso="t.starts_at" /></dd></div>
                <div v-if="phase === 'open' || phase === 'closed'">
                  <dt class="eyebrow text-muted">{{ phase === 'open' ? 'Registration closes' : 'Registration closed' }}</dt>
                  <dd class="mt-0.5"><LeagueTime :iso="t.registration_closes_at" /></dd>
                </div>
                <div v-for="f in facts" :key="f.label"><dt class="eyebrow text-muted">{{ f.label }}</dt><dd class="mt-0.5">{{ f.value }}</dd></div>
              </dl>
            </UiCard>
          </aside>

          <div class="flex min-w-0 flex-col gap-8">
            <section v-if="t.description" aria-labelledby="t-details">
              <h2 id="t-details" class="mb-3 font-heading text-2xl">Details</h2>
              <p class="max-w-3xl text-sm leading-6 break-words whitespace-pre-line text-muted">{{ t.description }}</p>
            </section>
            <section aria-labelledby="t-teams">
              <h2 id="t-teams" class="mb-4 font-heading text-2xl">Teams</h2>
              <TournamentTeams v-if="page.entries.length" :tournament="t" :entries="page.entries" :has-bracket="page.matches.length > 0" />
              <UiEmptyState v-else title="No teams yet" :description="phase === 'open' ? 'Be the first to enter one.' : undefined" />
            </section>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>
