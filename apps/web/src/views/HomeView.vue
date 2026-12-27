<script setup lang="ts">
import { computed } from 'vue'
import mask from '@/assets/home/mask.avif'
import maskFallback from '@/assets/home/mask.webp'
import DiscordJoinButton from '@/components/home/DiscordJoinButton.vue'
import HomeHero from '@/components/home/HomeHero.vue'
import HomePanel from '@/components/home/HomePanel.vue'
import HomeRow from '@/components/home/HomeRow.vue'
import RecordTile from '@/components/home/RecordTile.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import TeamCard from '@/components/team/TeamCard.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useFreeAgentBoard } from '@/composables/useDirectory'
import { useSeasonSchedule } from '@/composables/useMatches'
import { useReady } from '@/composables/useReady'
import { useTeamHub } from '@/composables/useTeamHub'
import { useTeamList } from '@/composables/useTeams'
import { useDivisions, useHallOfChampions, useLeagueRecords, useSiteCounts } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { useTransactions } from '@/composables/useTransactions'
import { site } from '@/config/site'
import { homeContent as c } from '@/content/home'
import { copyText } from '@/lib/clipboard'
import { rangeLabel } from '@/lib/divisionRanks'
import { heroSlides, shortSeason } from '@/lib/homeSlides'
import { byPlay } from '@/lib/matchGroups'
import { shortGamertag } from '@/lib/players'
import { recordBoards, teamBoards } from '@/lib/records'
import { timeAgo } from '@/lib/schedulingDesk'
import { nextMilestone } from '@/lib/seasonPhase'
import { formatLeagueTime, toZoned } from '@/lib/time'
import { isArrival, transactionSentence } from '@/lib/transactions'
import { useAuthStore } from '@/stores/auth'

/** The league's ad: everything leads to linking a Discord account. Members get matches in place of the pitch. */
const auth = useAuthStore()
const toast = useToast()
const { season: activeSeason, loading: seasonLoading } = useActiveSeason()
const { season, matches, loading } = useSeasonSchedule()
const seasonId = computed(() => season.value?.id)
const { teams, loading: teamsLoading } = useTeamList()
const hub = useTeamHub(seasonId)
const { divisions, multi, loading: divisionsLoading } = useDivisions(seasonId)
const { records, loading: recordsLoading } = useLeagueRecords(null)
const { champions, loading: championsLoading } = useHallOfChampions()
const { counts, loading: countsLoading } = useSiteCounts()
const { total: freeAgents, loading: agentsLoading } = useFreeAgentBoard()
const { rows: moves, loading: movesLoading } = useTransactions(null, null, 20)

const ready = useReady(() =>
  [seasonLoading, loading, teamsLoading, hub.loading, divisionsLoading, recordsLoading, championsLoading, countsLoading, agentsLoading, movesLoading].some((l) => l.value),
)

const now = Date.now()
const signups = computed(() => activeSeason.value?.status === 'signups')
const seasonName = computed(() => (activeSeason.value ? shortSeason(activeSeason.value.name) : null))
const milestone = computed(() => (activeSeason.value ? nextMilestone(activeSeason.value, new Date(now)) : null))
const settled = computed(() => Boolean(auth.team) || !auth.isPlayer)

const slides = computed(() =>
  heroSlides({
    season: activeSeason.value,
    champion: champions.value[0] ?? null,
    freeAgents: freeAgents.value,
    recruiting: hub.postByTeam.value.size,
    settled: settled.value,
  }),
)

const stats = computed(() => [
  { label: 'Players signed up', value: counts.value?.players ?? 0 },
  { label: seasonName.value ? `Teams in ${seasonName.value}` : 'Teams', value: counts.value?.teams ?? 0 },
  { label: 'Matches played', value: counts.value?.matches ?? 0 },
  ...(milestone.value ? [] : [{ label: 'Free agents', value: freeAgents.value }]),
])

/** The season in short, like a spec sheet. */
const facts = computed(() => {
  const s = activeSeason.value
  const rows = divisions.value.length > 1
    // An open end stops at the league's own limits (rule 2.8).
    ? divisions.value.map((d) => ({ label: d.name, value: rangeLabel({ minRank: d.minRank ?? 'gold', maxRank: d.maxRank ?? 'iridescent' }) }))
    : [{ label: 'Ranks', value: 'Gold – Iridescent' }]
  return [
    ...rows.map((r) => ({ ...r, strong: true })),
    { label: 'Format', value: `${site.teamSize}, best of ${s?.regular_best_of ?? 5}`, strong: false },
    { label: 'Regular season', value: `${s?.regular_weeks ?? 6} weeks, 2 matches a week`, strong: false },
    { label: 'Roster', value: `${s?.max_starters ?? 4} starters, up to ${s?.max_subs ?? 3} subs`, strong: false },
    { label: 'Entry', value: site.entryFee, strong: false },
  ]
})

// Best team first once series are played; before that approved teams, then by division and name.
const lineup = computed(() => {
  const tier = new Map(divisions.value.map((d) => [d.id, d.tier]))
  const place = (id: string) => hub.records.value.get(id)?.rank ?? 99
  return [...teams.value].sort(
    (a, b) => place(a.id) - place(b.id) || Number(a.status === 'pending') - Number(b.status === 'pending') || (tier.get(a.divisionId ?? '') ?? 99) - (tier.get(b.divisionId ?? '') ?? 99) || a.name.localeCompare(b.name),
  )
})

/** League records, each held by someone else, so it isn't one name four times. A team's record closes the row. */
const toBeat = computed(() => {
  const seen = new Set<string>()
  const players = recordBoards(records.value, true)
    .flatMap((b) => {
      const line = b.lines.find((l) => !seen.has(l.name))
      // Only a first place is a record.
      if (!line || line.rank !== 1) return []
      seen.add(line.name)
      return [{ key: b.key, title: b.title, line }]
    })
    .slice(0, 3)
  const team = teamBoards(records.value, true).find((b) => b.lines.length)
  return team ? [...players, { key: team.key, title: team.title, line: team.lines[0]! }] : players
})

const signings = computed(() => {
  const seen = new Set<string>()
  return moves.value
    .filter((t) => isArrival(t) && !seen.has(t.player?.id ?? t.team.id) && seen.add(t.player?.id ?? t.team.id))
    .slice(0, 5)
})

// The next league day with matches that have a time.
const nextNight = computed(() => {
  const upcoming = matches.value
    .filter((m) => !m.timeTbd && new Date(m.scheduledAt).getTime() > now - 3 * 3600_000 && !['confirmed', 'forfeit', 'cancelled'].includes(m.status))
    .sort((a, b) => a.scheduledAt.localeCompare(b.scheduledAt))
  const first = upcoming[0]
  if (!first) return null
  const day = (at: string) => toZoned(at, season.value?.timezone).date
  return { startsAt: first.scheduledAt, matches: upcoming.filter((m) => day(m.scheduledAt) === day(first.scheduledAt)).sort(byPlay).slice(0, 4) }
})
const latest = computed(() =>
  matches.value
    .filter((m) => (m.status === 'confirmed' || m.status === 'forfeit') && m.counted)
    .sort((a, b) => b.scheduledAt.localeCompare(a.scheduledAt))
    .slice(0, 5),
)

async function copyInvite() {
  if (await copyText(site.discordInviteUrl)) toast.success('Invite link copied')
  else toast.error(`Couldn't copy. The link is ${site.discordInviteUrl}`)
}
</script>

<template>
  <UiLoadGate :ready="ready" label="Loading the home page…" class="overflow-x-clip">
    <div class="mx-auto flex max-w-7xl flex-col gap-4 px-4 pt-4 sm:px-6 sm:pt-6">
      <h1 class="sr-only">{{ c.heading }}</h1>

      <HomeHero :slides="slides">
        <template #actions="{ slide }">
          <DiscordJoinButton v-if="!auth.isSignedIn" class="w-full sm:w-auto" />
          <UiButton v-else :to="slide.member.to" variant="accent" size="lg" class="flex-1 px-3! sm:flex-none sm:px-7!">{{ slide.member.label }}</UiButton>
          <!-- A button sets its own display, so hiding it on phones takes a wrapper. -->
          <span v-if="slide.more.to !== slide.member.to || !auth.isSignedIn" :class="auth.isSignedIn ? 'flex flex-1 sm:flex-none' : 'hidden sm:flex'">
            <UiButton :to="slide.more.to" variant="secondary" size="lg" class="w-full px-3! sm:px-7!" :class="auth.isSignedIn ? '' : 'h-16!'">{{ slide.more.label }}</UiButton>
          </span>
        </template>
        <template v-if="!auth.isSignedIn" #note>
          <p class="mt-3 text-sm text-muted">{{ c.small }}</p>
        </template>
      </HomeHero>

      <!-- The league in numbers. gap-px over the line color draws the rules. -->
      <dl class="grid grid-cols-2 gap-px border border-line bg-line lg:grid-cols-4">
        <div v-for="s in stats" :key="s.label" class="bg-surface px-4 py-3.5 sm:px-6 sm:py-5">
          <dt class="text-sm text-muted">{{ s.label }}</dt>
          <dd class="mt-1 font-heading text-4xl leading-none sm:text-5xl">{{ s.value.toLocaleString('en-US') }}</dd>
        </div>
        <div v-if="milestone" class="bg-surface px-4 py-3.5 sm:px-6 sm:py-5">
          <dt class="text-sm text-muted">{{ milestone.label }} in</dt>
          <dd class="mt-2"><UiCountdown :to="milestone.at.toISOString()" precision="minutes" /></dd>
        </div>
      </dl>

      <section v-if="nextNight" class="mt-6" aria-labelledby="next-title">
        <div class="mb-4 flex flex-wrap items-end justify-between gap-x-4 border-b border-line">
          <h2 id="next-title" class="-mb-px border-b-2 border-accent pb-2.5 font-heading text-2xl leading-none sm:text-3xl">Next matches</h2>
          <p class="pb-2 text-sm text-muted">{{ formatLeagueTime(nextNight.startsAt, season?.timezone) }}</p>
        </div>
        <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <li v-for="m in nextNight.matches" :key="m.id" class="min-w-0"><MatchCard :match="m" /></li>
        </ul>
      </section>

      <div class="grid grid-cols-1 gap-4 lg:grid-cols-[1.7fr_1fr]">
        <HomePanel v-if="!auth.isSignedIn" :title="c.join.title" :link="{ label: 'Full guide', to: '/guides/start-here' }">
          <ol class="flex flex-1 flex-col gap-3">
            <li v-for="(s, i) in c.join.steps" :key="s.title" class="flex flex-1 items-center gap-4 border border-line border-l-2 border-l-accent bg-bg px-4 py-4 sm:gap-6 sm:px-6">
              <span class="w-6 shrink-0 text-center font-heading text-4xl leading-none text-accent sm:w-8 sm:text-5xl" aria-hidden="true">{{ i + 1 }}</span>
              <div class="min-w-0">
                <h3 class="font-heading text-xl leading-tight">{{ s.title }}</h3>
                <p class="mt-1 text-sm leading-relaxed text-muted sm:text-base">{{ s.body }}</p>
              </div>
            </li>
          </ol>
        </HomePanel>
        <HomePanel v-else-if="latest.length" title="Latest results" :link="{ label: 'All matches', to: '/matches' }">
          <ul class="grid grid-cols-1 gap-2">
            <li v-for="m in latest" :key="m.id" class="min-w-0"><MatchCard :match="m" layout="row" /></li>
          </ul>
        </HomePanel>
        <HomePanel v-else title="New signings" :link="{ label: 'All moves', to: '/transactions' }">
          <ul class="flex flex-1 flex-col gap-2">
            <li v-for="t in signings" :key="t.id" class="flex flex-1 items-center gap-3 border border-line bg-bg px-3 py-2.5 sm:px-4">
              <TeamLogo :tag="t.team.tag" :name="t.team.name" :logo-url="t.team.logoUrl" size="sm" decorative />
              <UiAvatar v-if="t.player && t.kind !== 'approved'" :src="t.player.avatarUrl" :name="t.player.name" size="sm" decorative />
              <p class="min-w-0 flex-1 text-sm leading-snug">
                <template v-for="(p, i) in transactionSentence(t)" :key="i">
                  <RouterLink v-if="p.kind !== 'text'" :to="`/${p.kind === 'player' ? 'players' : 'teams'}/${p.id}`" class="font-semibold link-hover">{{ p.kind === 'player' ? shortGamertag(p.text) : p.text }}</RouterLink>
                  <span v-else>{{ p.text }}</span>
                </template>
              </p>
              <span class="shrink-0 text-xs text-muted">{{ timeAgo(t.createdAt, now) }}</span>
            </li>
            <li v-if="!signings.length" class="text-muted">Roster moves show up here as they happen.</li>
          </ul>
        </HomePanel>

        <HomePanel :title="seasonName ? `${seasonName} at a glance` : 'At a glance'" :link="{ label: 'Season hub', to: '/season' }">
          <dl class="flex flex-1 flex-col gap-2">
            <div
              v-for="f in facts"
              :key="f.label"
              class="flex flex-1 flex-wrap items-center justify-between gap-x-4 border border-l-2 border-line bg-bg px-4 py-2.5"
              :class="f.strong ? 'border-l-accent' : 'border-l-muted'"
            >
              <dt class="text-sm text-muted">{{ f.label }}</dt>
              <dd class="font-semibold" :class="f.strong ? 'text-accent' : ''">{{ f.value }}</dd>
            </div>
          </dl>
        </HomePanel>
      </div>

      <HomeRow v-if="lineup.length" class="mt-6" :title="seasonName ? `Teams in ${seasonName}` : 'Teams'" :link="{ label: 'All rosters', to: '/teams' }">
        <li v-for="t in lineup" :key="t.id">
          <TeamCard
            :team="t"
            :record="hub.records.value.get(t.id) ?? null"
            :mine="auth.team?.id === t.id"
            :recruit-post-id="hub.postByTeam.value.get(t.id) ?? null"
            :caption="multi ? t.division : null"
          />
        </li>
        <li v-if="signups && !auth.team">
          <RouterLink to="/my-team" class="ring-focus flex h-full flex-col items-center justify-center gap-2 border-2 border-dashed border-line-strong p-4 text-center hover:border-text">
            <span class="font-heading text-6xl leading-none text-accent" aria-hidden="true">?</span>
            <span class="font-heading text-xl leading-tight">Your team</span>
            <span class="text-sm text-muted">Start one while signups are open</span>
          </RouterLink>
        </li>
      </HomeRow>

      <section v-if="toBeat.length" class="mt-6" aria-labelledby="records-title">
        <div class="mb-4 flex items-end justify-between gap-4 border-b border-line">
          <h2 id="records-title" class="-mb-px border-b-2 border-accent pb-2.5 font-heading text-2xl leading-none sm:text-3xl">Records to beat</h2>
          <RouterLink to="/records" class="pb-2 text-sm link">All records</RouterLink>
        </div>
        <ul class="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <li v-for="r in toBeat" :key="r.key" class="min-w-0"><RecordTile :title="r.title" :line="r.line" /></li>
        </ul>
      </section>

      <section v-if="!auth.isSignedIn" class="mt-6" aria-labelledby="answers-title">
        <h2 id="answers-title" class="sr-only">Before you join</h2>
        <dl class="grid grid-cols-1 gap-px border border-line bg-line sm:grid-cols-2 lg:grid-cols-4">
          <div v-for="a in c.answers" :key="a.q" class="flex flex-col bg-surface p-4 sm:p-6">
            <dt class="font-heading text-xl leading-tight">{{ a.q }}</dt>
            <dd class="mt-2 flex flex-1 flex-col items-start gap-3 text-sm leading-relaxed text-muted">
              {{ a.a }}
              <RouterLink :to="a.link.to" class="mt-auto link">{{ a.link.label }}</RouterLink>
            </dd>
          </div>
        </dl>
      </section>

      <!-- Last call -->
      <section class="relative isolate overflow-hidden border border-line-strong" :class="auth.isSignedIn ? 'mt-6' : ''" aria-labelledby="closing-title">
        <picture aria-hidden="true">
          <source :srcset="mask" type="image/avif" />
          <img :src="maskFallback" alt="" width="2464" height="560" loading="lazy" decoding="async" class="absolute inset-0 -z-10 size-full object-cover object-[78%_50%] max-sm:h-52 max-sm:object-[80%_50%]" />
        </picture>
        <div class="absolute inset-0 -z-10 bg-gradient-to-b from-transparent via-bg/80 via-35% to-bg to-55% sm:bg-gradient-to-r sm:from-bg/90 sm:via-bg/60 sm:via-45% sm:to-transparent sm:to-65%" aria-hidden="true" />
        <div class="flex flex-col items-start px-5 pt-44 pb-6 sm:px-10 sm:py-16 lg:px-12">
          <h2 id="closing-title" class="max-w-xl font-heading text-4xl leading-[0.95] text-balance sm:text-6xl">{{ auth.isSignedIn ? c.closing.member : c.closing.title }}</h2>
          <p v-if="auth.isSignedIn" class="mt-3 max-w-md text-pretty">{{ c.closing.memberBody }}</p>
          <DiscordJoinButton v-if="!auth.isSignedIn" class="mt-6 w-full sm:w-auto" />
          <UiButton v-else class="mt-6" size="lg" @click="copyInvite">Copy invite link</UiButton>
        </div>
      </section>
    </div>
  </UiLoadGate>
</template>
