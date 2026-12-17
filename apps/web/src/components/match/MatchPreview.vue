<script setup lang="ts">
import { computed } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LastFive from '@/components/stats/LastFive.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useReady } from '@/composables/useReady'
import { useMatchPreview } from '@/composables/useScoutReport'
import type { MatchTeam } from '@/composables/useMatches'
import { formatKd } from '@/lib/leaderboard'
import { ordinal } from '@/lib/ordinal'
import { formatRecord } from '@/lib/scoutReport'
import { streak, type PreviewStanding } from '@/lib/matchPreview'

/**
 * Match page, before the match, for everyone who isn't on either team (they get the full scouting
 * report): the tale of the tape, talking points, mode records, best players and the last meeting.
 */
const props = defineProps<{ match: { id: string; seasonId: string; home: MatchTeam; away: MatchTeam } }>()
const { preview, loading, failed } = useMatchPreview(() => props.match)
const ready = useReady(() => loading.value)

const sides = computed(() => (['home', 'away'] as const).map((s) => ({ side: s, team: props.match[s], data: preview.value?.[s] })))
const played = (s: PreviewStanding | null | undefined) => Boolean(s && s.wins + s.losses > 0)
const anyPlayed = computed(() => sides.value.some((s) => played(s.data?.standing)))

function streakText(s: PreviewStanding | null | undefined) {
  const x = s ? streak(s.last5) : null
  return x ? `${x.kind}${x.count}` : '–'
}
const signed = (n: number) => (n > 0 ? `+${n}` : String(n))

/** Rows of the tale of the tape; `better` says which side the number favors (bolded). */
const tape = computed(() => {
  const [h, a] = sides.value.map((s) => s.data?.standing ?? null)
  const cmp = (x: number | undefined, y: number | undefined, high = true) =>
    x == null || y == null || x === y ? null : (x > y) === high ? 'home' : 'away'
  return [
    { label: 'Standing', home: h && played(h) ? ordinal(h.rank) : '–', away: a && played(a) ? ordinal(a.rank) : '–', better: played(h) && played(a) ? cmp(h?.rank, a?.rank, false) : null },
    { label: 'Series', home: h ? `${h.wins}–${h.losses}` : '–', away: a ? `${a.wins}–${a.losses}` : '–', better: null },
    { label: 'Win %', home: played(h) ? `${h!.winPct}%` : '–', away: played(a) ? `${a!.winPct}%` : '–', better: played(h) && played(a) ? cmp(h?.winPct, a?.winPct) : null },
    { label: 'Map diff', home: played(h) ? signed(h!.mapDiff) : '–', away: played(a) ? signed(a!.mapDiff) : '–', better: played(h) && played(a) ? cmp(h?.mapDiff, a?.mapDiff) : null },
    { label: 'Streak', home: streakText(h), away: streakText(a), better: null },
  ]
})
const meeting = computed(() => preview.value?.lastMeeting ?? null)
</script>

<template>
  <section id="preview" aria-labelledby="preview-title" class="scroll-mt-24">
    <h2 id="preview-title" class="eyebrow-line mb-3 text-muted">Match preview</h2>
    <UiLoader v-if="!ready" size="panel" label="Loading the preview…" />
    <p v-else-if="failed || !preview" class="text-sm text-muted">Couldn't load the preview. Refresh the page to try again.</p>
    <div v-else class="flex flex-col gap-4">
      <div class="grid grid-cols-1 items-start gap-4 md:grid-cols-2">
        <!-- Tale of the tape -->
        <section class="chamfer relative border border-line bg-surface" aria-label="Season so far">
          <div class="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-3 border-b border-line px-4 py-3">
            <span class="flex min-w-0 items-center gap-2">
              <TeamLogo :tag="match.home.tag" :name="match.home.name" :logo-url="match.home.logoUrl" size="sm" decorative />
              <span class="truncate font-heading text-lg leading-tight">{{ match.home.tag }}</span>
            </span>
            <span class="eyebrow text-faint">Season</span>
            <span class="flex min-w-0 items-center justify-end gap-2">
              <span class="truncate font-heading text-lg leading-tight">{{ match.away.tag }}</span>
              <TeamLogo :tag="match.away.tag" :name="match.away.name" :logo-url="match.away.logoUrl" size="sm" decorative />
            </span>
          </div>
          <dl class="flex flex-col">
            <div v-for="r in tape" :key="r.label" class="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-3 border-b border-line px-4 py-2 text-sm">
              <dd class="tnum text-base" :class="r.better === 'home' ? 'font-bold text-text' : 'text-text/80'">{{ r.home }}</dd>
              <dt class="eyebrow w-20 text-center text-muted">{{ r.label }}</dt>
              <dd class="tnum text-right text-base" :class="r.better === 'away' ? 'font-bold text-text' : 'text-text/80'">{{ r.away }}</dd>
            </div>
            <div class="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-3 px-4 py-2.5 text-sm">
              <dd><LastFive :results="preview.home.standing?.last5 ?? []" /><span v-if="!preview.home.standing?.last5.length" class="text-faint">–</span></dd>
              <dt class="eyebrow w-20 text-center text-muted">Last 5</dt>
              <dd class="text-right"><LastFive :results="preview.away.standing?.last5 ?? []" /><span v-if="!preview.away.standing?.last5.length" class="text-faint">–</span></dd>
            </div>
          </dl>
        </section>

        <div class="flex flex-col gap-4">
          <!-- Talking points -->
          <section v-if="preview.facts.length" class="chamfer relative border border-line bg-surface p-4" aria-labelledby="preview-facts">
            <h3 id="preview-facts" class="font-heading text-lg leading-tight">Storylines</h3>
            <ul class="mt-2 flex flex-col gap-1.5 text-sm">
              <li v-for="f in preview.facts" :key="f" class="flex gap-2">
                <span class="mt-2 size-1.5 shrink-0 rounded-full bg-accent" aria-hidden="true" />
                <span>{{ f }}</span>
              </li>
            </ul>
          </section>
          <p v-else-if="!anyPlayed" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted">
            Neither team has a result yet, so there's nothing to compare. Numbers show up after their first confirmed match.
          </p>

          <!-- Last meeting -->
          <section v-if="meeting" class="chamfer relative border border-line bg-surface p-4" aria-labelledby="preview-meeting">
            <h3 id="preview-meeting" class="font-heading text-lg leading-tight">Last meeting</h3>
            <p class="mt-2 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 text-sm">
              <RouterLink :to="`/matches/${meeting.id}`" class="link"><LeagueTime :iso="meeting.scheduledAt" /></RouterLink>
              <span>
                <span class="font-semibold">{{ meeting.won ? match.home.tag : match.away.tag }}</span> won
                <span class="tnum ml-1 font-semibold">{{ Math.max(meeting.score, meeting.opponentScore) }}–{{ Math.min(meeting.score, meeting.opponentScore) }}</span>
              </span>
            </p>
            <ol v-if="meeting.maps.length" class="mt-2 flex flex-col text-sm">
              <li v-for="m in meeting.maps" :key="m.number" class="flex items-center gap-2 border-t border-line py-1.5">
                <span class="min-w-0 flex-1 truncate">{{ m.map }} <span class="text-xs text-muted">{{ m.mode }}</span></span>
                <span class="eyebrow shrink-0" :class="m.won ? 'text-text' : 'text-muted'">{{ m.won ? match.home.tag : match.away.tag }}</span>
                <span class="tnum shrink-0 font-semibold">{{ m.score ?? '–' }}–{{ m.opponentScore ?? '–' }}</span>
              </li>
            </ol>
          </section>
        </div>
      </div>

      <div v-if="preview.modes.length || preview.home.players.length || preview.away.players.length" class="grid grid-cols-1 items-start gap-4 md:grid-cols-3">
        <!-- Map records per mode -->
        <section v-if="preview.modes.length" class="chamfer relative border border-line bg-surface p-4" aria-labelledby="preview-modes">
          <h3 id="preview-modes" class="font-heading text-lg leading-tight">Maps by mode</h3>
          <table class="mt-2 w-full text-sm">
            <thead>
              <tr class="border-b border-line">
                <th scope="col" class="py-1.5 text-left font-normal"><span class="sr-only">Mode</span></th>
                <th scope="col" class="eyebrow py-1.5 text-right text-text">{{ match.home.tag }}</th>
                <th scope="col" class="eyebrow py-1.5 text-right text-text">{{ match.away.tag }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="m in preview.modes" :key="m.id" class="border-b border-line last:border-b-0">
                <th scope="row" class="py-2 text-left font-medium">{{ m.name }}</th>
                <td class="tnum py-2 text-right">{{ formatRecord(m.home) }}</td>
                <td class="tnum py-2 text-right">{{ formatRecord(m.away) }}</td>
              </tr>
            </tbody>
          </table>
          <p class="mt-2 text-xs text-muted">Map wins and losses this season.</p>
        </section>

        <!-- Best players -->
        <section
          v-for="s in sides"
          :key="s.side"
          class="chamfer relative border border-line bg-surface p-4"
          :aria-label="`Players to watch: ${s.team.name}`"
        >
          <div class="flex items-baseline justify-between gap-3">
            <h3 class="font-heading text-lg leading-tight">{{ s.team.tag }} to watch</h3>
            <span v-if="s.data?.players.length" class="eyebrow text-muted" aria-hidden="true">K/D</span>
          </div>
          <p v-if="!s.data?.players.length" class="mt-2 text-sm text-muted">No player stats yet.</p>
          <ol v-else class="mt-2 flex flex-col">
            <li v-for="p in s.data.players" :key="p.key" class="flex items-center gap-2.5 border-b border-line py-2 text-sm last:border-b-0 last:pb-0">
              <UiAvatar :src="p.avatarUrl" :name="p.name" size="xs" decorative />
              <RouterLink v-if="p.userId" :to="`/players/${p.userId}`" class="min-w-0 flex-1 truncate font-medium link-hover">{{ p.name }}</RouterLink>
              <span v-else class="min-w-0 flex-1 truncate font-medium">{{ p.name }}</span>
              <span class="shrink-0 text-xs text-muted"><span class="tnum">{{ p.maps }}</span> {{ p.maps === 1 ? 'map' : 'maps' }}</span>
              <span class="shrink-0"><span class="tnum font-semibold">{{ formatKd(p.kd) }}</span><span class="sr-only"> K/D</span></span>
            </li>
          </ol>
        </section>
      </div>
    </div>
  </section>
</template>
