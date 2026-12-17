<script setup lang="ts">
import { computed, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeftRight, X } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import ComparePicker from '@/components/players/ComparePicker.vue'
import ComparePlayerList from '@/components/players/ComparePlayerList.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import MapRowArt from '@/components/maps/MapRowArt.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { usePlayer } from '@/composables/useDirectory'
import { useReady } from '@/composables/useReady'
import { usePlayerBreakdown, usePlayerStats } from '@/composables/useStats'
import { site } from '@/config/site'
import { compareLines, compareRows, headToHead, type Side } from '@/lib/comparePlayers'
import { formatKd } from '@/lib/playerStats'
import { shortGamertag } from '@/lib/players'

const route = useRoute()
const router = useRouter()
const q = (k: string) => (typeof route.query[k] === 'string' && route.query[k] ? (route.query[k] as string) : null)
const idA = computed(() => q('a'))
const idB = computed(() => q('b'))
/** A season id, or null for every season. */
const season = computed(() => q('season'))

const A = usePlayer(idA)
const B = usePlayer(idB)
const statsA = usePlayerStats(idA)
const statsB = usePlayerStats(idB)
const bdA = usePlayerBreakdown(idA, season)
const bdB = usePlayerBreakdown(idB, season)
const ready = useReady(() =>
  [A, B, statsA, statsB, bdA, bdB].some((x) => x.loading.value),
  () => `${idA.value}|${idB.value}`,
)

function set(patch: Record<string, string | null>) {
  const query = { ...route.query, ...patch }
  for (const k of Object.keys(query)) if (!query[k]) delete query[k]
  void router.replace({ query })
}
const swap = () => set({ a: idB.value, b: idA.value })
/** The list fills Player 1 first, then Player 2. */
const openSide = computed<Side>(() => (idA.value && A.player.value ? 'b' : 'a'))
const pickFromList = (id: string) => set({ [openSide.value]: id })

/** Seasons either player has played (regular season), newest first. */
const seasonOptions = computed(() => {
  const seen = new Map<string, string>()
  for (const r of [...statsA.rows.value, ...statsB.rows.value]) seen.set(r.season_id, r.season_name)
  return [{ value: '', label: 'Every season' }, ...[...seen].map(([value, label]) => ({ value, label }))]
})
const seasonModel = computed({ get: () => season.value ?? '', set: (v: string) => set({ season: v || null }) })

const both = computed(() => Boolean(A.player.value && B.player.value))
const rows = computed(() => compareRows(bdA.breakdown.value, bdB.breakdown.value))
const modes = computed(() => compareLines(bdA.breakdown.value.modes, bdB.breakdown.value.modes))
const maps = computed(() => compareLines(bdA.breakdown.value.maps, bdB.breakdown.value.maps))
/** Head to head covers their whole history (every season and the playoffs), whatever the season filter. */
const h2h = computed(() => headToHead(statsA.history.value, statsB.history.value))
const sides = computed(() =>
  ([['a', A, idA.value], ['b', B, idB.value]] as const).map(([side, p, id]) => ({ side: side as Side, player: p.player.value, card: p.extras.value?.callingCard ?? null, id })),
)

watch(
  () => [A.player.value?.name, B.player.value?.name],
  ([a, b]) => {
    document.title = a && b ? `${a} vs ${b} · ${site.shortName}` : `Compare players · ${site.shortName}`
  },
)

const lineKd = (l: { kills: number; deaths: number } | null) => (l ? formatKd(l.kills, l.deaths) : '—')
const kdWinner = (a: { kills: number; deaths: number } | null, b: { kills: number; deaths: number } | null): Side | null => {
  if (!a || !b) return null
  const x = a.kills / Math.max(a.deaths, 1)
  const y = b.kills / Math.max(b.deaths, 1)
  return x === y ? null : x > y ? 'a' : 'b'
}
</script>

<template>
  <div>
    <PageHeader eyebrow="Players" title="Compare" description="Two players side by side: their numbers, their modes and maps, and every match they've played against each other." />

    <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
      <!-- The two players -->
      <div class="grid grid-cols-1 items-stretch gap-3 md:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]">
        <template v-for="(s, i) in sides" :key="s.side">
          <div v-if="i === 1" class="flex items-center justify-center">
            <button
              type="button"
              class="ring-focus chamfer chamfer-sm relative flex size-11 items-center justify-center border border-line bg-surface text-muted hover:text-text disabled:opacity-40"
              :disabled="!idA && !idB"
              aria-label="Swap the players"
              @click="swap"
            >
              <ArrowLeftRight class="size-4" aria-hidden="true" />
            </button>
          </div>
          <section class="chamfer relative border border-line bg-surface" :aria-label="`Player ${i + 1}`">
            <CardBackdrop v-if="s.player" :card="s.card" still class="relative isolate flex min-h-28 items-center gap-4 overflow-hidden p-4">
              <UiAvatar :src="s.player.avatarUrl" :name="s.player.name" size="lg" decorative />
              <div class="min-w-0 flex-1">
                <RouterLink :to="`/players/${s.player.id}`" class="block truncate font-heading text-2xl leading-tight link-hover sm:text-3xl">{{ s.player.name }}</RouterLink>
                <p v-if="s.player.team" class="mt-1 flex items-center gap-2 text-sm text-muted">
                  <TeamLogo :tag="s.player.team.tag" :name="s.player.team.name" :logo-url="s.player.team.logoUrl" size="sm" decorative />
                  <span class="truncate">{{ s.player.team.name }}</span>
                </p>
                <p v-else class="mt-1 text-sm text-muted">Not on a team</p>
              </div>
              <button
                type="button"
                class="ring-focus chamfer chamfer-sm relative flex size-9 shrink-0 items-center justify-center border border-line-strong bg-bg/85 text-text shadow-pop backdrop-blur-sm transition-colors [--chamfer-line:var(--color-line-strong)] hover:border-text hover:bg-bg hover:[--chamfer-line:var(--color-text)]"
                :aria-label="`Remove ${s.player.name}`"
                title="Remove"
                @click="set({ [s.side]: null })"
              >
                <X class="size-4" stroke-width="2.5" aria-hidden="true" />
              </button>
            </CardBackdrop>
            <div v-else class="p-4">
              <ComparePicker :label="`Player ${i + 1}`" :exclude="s.side === 'a' ? idB : idA" @pick="(id) => set({ [s.side]: id })" />
              <p v-if="s.id && !ready" class="mt-2 text-xs text-muted">Loading…</p>
              <p v-else-if="s.id" class="mt-2 text-xs text-loss">That player couldn't be found. Pick someone else.</p>
            </div>
          </section>
        </template>
      </div>

      <UiLoader v-if="(idA || idB) && !ready" size="panel" label="Loading stats…" />
      <template v-else-if="!both">
        <p class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted sm:px-5">
          Pick two players to compare: search above, or choose from the list. You can also start from any player's page with <strong class="text-text">Compare</strong>.
        </p>
        <ComparePlayerList :picked="[idA, idB]" :target="openSide === 'a' ? 'Player 1' : 'Player 2'" @pick="pickFromList" />
      </template>

      <template v-else>
        <div class="flex flex-wrap items-end justify-between gap-3">
          <h2 class="eyebrow-line text-muted">{{ season ? seasonOptions.find((o) => o.value === season)?.label : 'Career' }}, regular season</h2>
          <div class="w-56"><UiSelect v-model="seasonModel" label="Season" hide-label :options="seasonOptions" /></div>
        </div>

        <div class="grid grid-cols-1 items-start gap-4 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
          <!-- Tale of the tape -->
          <section class="chamfer relative border border-line bg-surface" aria-label="Numbers side by side">
            <div class="grid grid-cols-[minmax(0,1fr)_7rem_minmax(0,1fr)] gap-3 border-b border-line px-4 py-3 text-sm sm:grid-cols-[minmax(0,1fr)_9rem_minmax(0,1fr)]">
              <span class="truncate font-heading text-lg">{{ A.player.value!.name }}</span>
              <span />
              <span class="truncate text-right font-heading text-lg">{{ B.player.value!.name }}</span>
            </div>
            <dl>
              <div v-for="r in rows" :key="r.label" class="border-b border-line px-4 py-2.5 last:border-b-0">
                <div class="grid grid-cols-[minmax(0,1fr)_7rem_minmax(0,1fr)] items-center gap-3 sm:grid-cols-[minmax(0,1fr)_9rem_minmax(0,1fr)]">
                  <dd class="tnum text-lg" :class="r.better === 'a' ? 'font-bold text-text' : 'text-text/70'">{{ r.a }}</dd>
                  <dt class="eyebrow text-center text-muted">{{ r.label }}</dt>
                  <dd class="tnum text-right text-lg" :class="r.better === 'b' ? 'font-bold text-text' : 'text-text/70'">{{ r.b }}</dd>
                </div>
                <div v-if="r.share != null" class="mt-1.5 flex h-1 gap-0.5" aria-hidden="true">
                  <span class="h-full" :class="r.better === 'a' ? 'bg-text' : 'bg-line-strong'" :style="{ width: `${r.share * 100}%` }" />
                  <span class="h-full flex-1" :class="r.better === 'b' ? 'bg-text' : 'bg-line-strong'" />
                </div>
              </div>
            </dl>
          </section>

          <!-- Head to head -->
          <section class="chamfer relative border border-line bg-surface p-4" aria-labelledby="h2h-title">
            <h3 id="h2h-title" class="font-heading text-xl leading-tight">Head to head</h3>
            <p class="mt-1 text-xs text-muted">Every match both have stats in, all seasons and the playoffs.</p>
            <template v-if="h2h.against.length">
              <div class="mt-3 grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-end gap-3">
                <p class="tnum font-heading text-5xl leading-none" :class="h2h.wins.a >= h2h.wins.b ? 'text-text' : 'text-faint'">{{ h2h.wins.a }}</p>
                <p class="eyebrow pb-1 text-muted">Series won</p>
                <p class="tnum text-right font-heading text-5xl leading-none" :class="h2h.wins.b >= h2h.wins.a ? 'text-text' : 'text-faint'">{{ h2h.wins.b }}</p>
              </div>
              <p class="mt-2 flex justify-between text-sm text-muted">
                <span>K/D <span class="tnum text-text">{{ lineKd(h2h.totals.a) }}</span></span>
                <span>K/D <span class="tnum text-text">{{ lineKd(h2h.totals.b) }}</span></span>
              </p>
              <ol class="mt-3 flex flex-col text-sm">
                <li v-for="m in h2h.against" :key="m.matchId" class="border-t border-line">
                  <RouterLink :to="`/matches/${m.matchId}`" class="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-3 py-2 link-hover">
                    <span class="tnum" :class="m.winner === 'a' ? 'font-semibold text-text' : 'text-muted'">{{ m.a.kills }}–{{ m.a.deaths }}</span>
                    <span class="text-xs text-muted"><LeagueTime :iso="m.scheduledAt" /></span>
                    <span class="tnum text-right" :class="m.winner === 'b' ? 'font-semibold text-text' : 'text-muted'">{{ m.b.kills }}–{{ m.b.deaths }}</span>
                  </RouterLink>
                </li>
              </ol>
              <p class="mt-1 text-xs text-muted">Kills–deaths in each match; the winner's side is bold.</p>
            </template>
            <p v-else class="mt-3 text-sm text-muted">They haven't played against each other yet.</p>
            <p v-if="h2h.together.length" class="mt-3 border-t border-line pt-3 text-sm text-muted">
              Teammates in <span class="tnum text-text">{{ h2h.together.length }}</span> {{ h2h.together.length === 1 ? 'match' : 'matches' }}.
            </p>
          </section>
        </div>

        <!-- Modes and maps -->
        <div class="grid grid-cols-1 items-start gap-4 lg:grid-cols-2">
          <section
            v-for="g in [{ title: 'Modes', lines: modes }, { title: 'Maps', lines: maps }]"
            :key="g.title"
            class="chamfer relative border border-line bg-surface p-4"
            :aria-label="`${g.title}: K/D side by side`"
          >
            <h3 class="font-heading text-xl leading-tight">{{ g.title }}</h3>
            <p v-if="!g.lines.length" class="mt-2 text-sm text-muted">No maps played yet.</p>
            <table v-else class="mt-3 w-full table-fixed text-sm">
              <colgroup>
                <col class="w-[34%]" />
                <col v-for="n in 4" :key="n" class="w-[16.5%]" />
              </colgroup>
              <thead>
                <tr>
                  <td />
                  <th
                    v-for="(p, i) in [A.player.value!, B.player.value!]"
                    :key="p.id"
                    scope="colgroup"
                    colspan="2"
                    class="truncate px-2 pb-1 text-center font-heading text-base leading-tight"
                    :class="i === 1 ? 'border-l border-line' : ''"
                    :title="p.name"
                  >{{ shortGamertag(p.name) }}</th>
                </tr>
                <tr class="border-b border-line-strong">
                  <th scope="col" class="eyebrow py-1.5 text-left text-muted" :class="g.title === 'Maps' ? 'pl-2' : ''">{{ g.title === 'Modes' ? 'Mode' : 'Map' }}</th>
                  <template v-for="side in ['a', 'b']" :key="side">
                    <th scope="col" class="eyebrow py-1.5 text-center text-muted" :class="side === 'b' ? 'border-l border-line' : ''">K/D</th>
                    <th scope="col" class="eyebrow py-1.5 text-center text-muted">Maps</th>
                  </template>
                </tr>
              </thead>
              <tbody>
                <!-- Map rows sit on the map's art, like the other map tables (the art fills the whole row). -->
                <tr
                  v-for="l in g.lines"
                  :key="l.name"
                  class="border-b border-line last:border-b-0"
                  :class="g.title === 'Maps' ? 'relative isolate [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]' : ''"
                >
                  <th
                    scope="row"
                    class="truncate pr-2 text-left"
                    :class="g.title === 'Maps' ? 'py-3.5 pl-2 font-heading text-lg leading-tight uppercase' : 'py-2 font-medium'"
                    :title="l.name"
                  >
                    <template v-if="g.title === 'Maps'">
                      <MapRowArt :name="l.name" />
                      <!-- Numbers run across the middle here, where the art's wash is lightest. -->
                      <span class="pointer-events-none absolute inset-0 -z-10 bg-bg/40" aria-hidden="true" />
                    </template>{{ l.name }}
                  </th>
                  <template v-for="(x, side) in { a: l.a, b: l.b }" :key="side">
                    <td class="tnum py-2 text-center" :class="[side === 'b' ? 'border-l border-line' : '', !x ? 'text-muted' : kdWinner(l.a, l.b) === side ? 'font-bold text-text' : 'text-text/80']">
                      {{ lineKd(x) }}
                    </td>
                    <td class="tnum py-2 text-center" :class="x ? 'text-text/70' : 'text-muted'">{{ x?.maps ?? '—' }}</td>
                  </template>
                </tr>
              </tbody>
            </table>
          </section>
        </div>
        <p class="text-xs text-muted">From caster stats: confirmed, counted regular-season matches. The better K/D in each row is bold.</p>
      </template>
    </div>
  </div>
</template>
