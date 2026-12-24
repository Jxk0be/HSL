<script setup lang="ts">
import { computed } from 'vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useRulebook } from '@/composables/useRulebook'
import type { HubSeason } from '@/composables/useSeasonHub'
import { site } from '@/config/site'
import { playoffsStart } from '@/lib/seasonPhase'
import { zonedToUtc } from '@/lib/time'

/** How the season works: what it is, its dates, its settings and the rulebook's sections. */
const props = defineProps<{ season: HubSeason }>()
const { book } = useRulebook()

const nightNames: Record<string, string> = { mon: 'Mon', tue: 'Tue', wed: 'Wed', thu: 'Thu', fri: 'Fri', sat: 'Sat', sun: 'Sun' }
function to12h(t: string) {
  const [h = 0, m = 0] = t.split(':').map(Number)
  return `${((h + 11) % 12) + 1}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'} ET`
}
const facts = computed(() => {
  const s = props.season
  return [
    ['Game', site.gameShort],
    ['Format', `${site.teamSize} · Best of ${s.regular_best_of}`],
    ['Roster', `${s.max_starters} starters + ${s.max_subs} subs`],
    ['Regular season', `${s.regular_weeks} weeks, ${s.matches_per_week} matches a week`],
    s.team_scheduling
      ? ['Match times', `Set by the teams${s.regular_best_of === 5 ? ' by Wed 5:00 PM ET' : ''}, start by Sun ${to12h(s.play_by_time)}`]
      : ['Match nights', `${s.match_nights.map((n) => nightNames[n] ?? n).join(' & ')} · ${to12h(s.match_time)}`],
    ['Playoffs', site.playoffsTbd && s.status !== 'complete' ? 'TBD' : `Top ${s.playoff_teams}, one night`],
    ['Region', 'North America'],
    // Season 1 (best of 3) was free.
    ['Entry', s.regular_best_of === 3 ? 'Free' : `${site.entryFee}, paid before approval`],
  ] as const
})
const now = Date.now()
const dates = computed(() => {
  const s = props.season
  const out: { label: string; iso: string }[] = []
  if (s.signups_open_at) out.push({ label: 'Signups open', iso: s.signups_open_at })
  if (s.starts_on) {
    out.push({ label: 'Season starts', iso: zonedToUtc(s.starts_on, s.team_scheduling ? '00:00' : s.match_time.slice(0, 5), s.timezone).toISOString() })
  }
  if (s.roster_lock_at) out.push({ label: 'Roster lock', iso: s.roster_lock_at })
  const playoffs = playoffsStart(s)
  if (playoffs) out.push({ label: 'Playoffs', iso: playoffs.toISOString() })
  const known = out.sort((a, b) => Date.parse(a.iso) - Date.parse(b.iso)).map((d) => ({ ...d, past: Date.parse(d.iso) < now }))
  return playoffs ? known : [...known, { label: 'Playoffs', iso: null, past: false }]
})
</script>

<template>
  <div class="flex flex-col gap-8">
    <div class="grid grid-cols-1 gap-x-10 gap-y-6 lg:grid-cols-[1fr_22rem]">
      <section aria-labelledby="about-title">
        <h2 id="about-title" class="eyebrow-line mb-3 text-muted">About the season</h2>
        <p v-for="p in site.seasonAbout" :key="p" class="mt-2 max-w-prose text-muted first:mt-0">{{ p }}</p>
        <p class="mt-3 text-sm text-muted">
          Questions, disputes and match-day help all happen on <a :href="site.discordInviteUrl" target="_blank" rel="noopener noreferrer" class="link">our Discord</a>.
        </p>
      </section>
      <section v-if="dates.length" aria-labelledby="dates-title">
        <h2 id="dates-title" class="eyebrow-line mb-3 text-muted">Key dates</h2>
        <ol class="border-l border-line-strong">
          <li v-for="d in dates" :key="d.label" class="relative py-1.5 pl-5" :class="d.past ? 'text-muted' : ''">
            <span class="absolute top-1/2 -left-1 size-2 -translate-y-1/2 rotate-45" :class="d.past ? 'bg-line-strong' : 'bg-text'" aria-hidden="true" />
            <span class="flex flex-wrap justify-between gap-x-4 text-sm">
              <span class="font-semibold">{{ d.label }}</span><LeagueTime v-if="d.iso" :iso="d.iso" /><span v-else>TBD</span>
            </span>
          </li>
        </ol>
      </section>
    </div>

    <!-- gap-px over the line color draws the grid's rules. -->
    <dl class="chamfer relative grid grid-cols-1 gap-px border border-line bg-line sm:grid-cols-2 lg:grid-cols-4">
      <div v-for="[k, v] in facts" :key="k" class="bg-surface px-4 py-3">
        <dt class="text-xs text-muted">{{ k }}</dt>
        <dd class="mt-0.5 text-sm font-semibold">{{ v }}</dd>
      </div>
    </dl>

    <section aria-labelledby="rules-title">
      <div class="mb-3 flex items-center justify-between gap-3">
        <h2 id="rules-title" class="eyebrow-line text-muted">Rulebook</h2>
        <RouterLink to="/rules" class="link text-sm">Read it all</RouterLink>
      </div>
      <ol class="grid grid-cols-1 gap-2 sm:grid-cols-2 sm:gap-3 lg:grid-cols-4">
        <li v-for="sec in book.sections" :key="sec.number">
          <RouterLink
            :to="`/rules#${sec.number}`"
            class="chamfer chamfer-sm ring-focus relative flex h-full items-center gap-3 border border-line bg-surface px-4 py-3 hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
          >
            <span class="tnum w-6 font-bold text-accent">{{ sec.number }}</span>
            <span class="font-heading text-lg leading-tight">{{ sec.title }}</span>
          </RouterLink>
        </li>
      </ol>
    </section>
  </div>
</template>
