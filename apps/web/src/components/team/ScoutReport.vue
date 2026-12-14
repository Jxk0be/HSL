<script setup lang="ts">
import { computed } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import MapRowArt from '@/components/maps/MapRowArt.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { formatKd } from '@/lib/leaderboard'
import { formatRecord } from '@/lib/scoutReport'
import type { TeamScout } from '@/composables/useScoutReport'

/** Scouting report on an opponent: map records next to yours, top players, last results and your last meeting. */
const props = defineProps<{ scout: TeamScout; opponent: { tag: string; name: string } }>()
const ROW = 'grid grid-cols-[minmax(0,1fr)_3.5rem_3.5rem] items-center pr-5 pl-4'
const empty = computed(() => !props.scout.modes.length && !props.scout.recent.length && !props.scout.players.length)
const hasAdvice = computed(() => props.scout.modes.some((m) => m.maps.some((r) => r.advice)))
const meeting = computed(() => props.scout.lastMeeting)
</script>

<template>
  <p v-if="empty" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted sm:px-5">
    Nothing to report on {{ opponent.name }} yet. Their numbers show up after their first confirmed match.
  </p>
  <div v-else class="flex flex-col gap-4">
    <div v-if="scout.modes.length" class="grid grid-cols-1 gap-4 md:grid-cols-3">
      <!-- A table built from grid rows (roles keep it one for screen readers) so the art can fill each row. -->
      <div
        v-for="mode in scout.modes"
        :key="mode.id"
        role="table"
        :aria-label="`${mode.name}: map wins and losses for ${opponent.name} and your team`"
        class="chamfer relative flex flex-col border border-line bg-surface text-sm"
      >
        <div role="row" :class="ROW" class="border-b border-line py-3">
          <span role="columnheader" class="font-heading text-xl leading-tight">{{ mode.name }}</span>
          <span role="columnheader" class="eyebrow text-right text-text">{{ opponent.tag }}</span>
          <span role="columnheader" class="eyebrow text-right text-muted">You</span>
        </div>
        <!-- Rows share the height of the tallest card, so a mode with two maps gets two big ones. -->
        <div
          v-for="r in mode.maps"
          :key="r.id"
          role="row"
          :class="ROW"
          class="group/map relative isolate min-h-14 flex-1 overflow-hidden border-b border-line [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]"
        >
          <MapRowArt :name="r.name" :image-url="r.imageUrl" :dim="!r.scouted" />
          <span v-if="r.advice" class="absolute inset-y-0 left-0 w-1" :class="r.advice === 'play' ? 'bg-win' : 'bg-loss'" aria-hidden="true" />
          <span role="rowheader" class="min-w-0 py-2">
            <span class="block truncate font-heading text-xl leading-tight uppercase" :class="r.scouted ? '' : 'text-muted'">{{ r.name }}</span>
            <span v-if="r.advice" class="flex items-center gap-1 text-xs leading-tight font-semibold" :class="r.advice === 'play' ? 'text-win' : 'text-loss'">
              <svg viewBox="0 0 12 12" class="size-2.5 shrink-0" :class="r.advice === 'play' ? '' : 'rotate-180'" fill="currentColor" aria-hidden="true"><path d="M6 2l5 8H1z" /></svg>
              {{ r.advice === 'play' ? 'Play this' : 'Avoid this' }}
            </span>
          </span>
          <span role="cell" class="tnum text-right text-base font-semibold">{{ formatRecord(r.theirs) }}</span>
          <span role="cell" class="tnum text-right text-base text-text/75">{{ formatRecord(r.mine) }}</span>
        </div>
        <div role="row" :class="ROW" class="py-3 font-semibold">
          <span role="rowheader">All maps</span>
          <span role="cell" class="tnum text-right text-base">{{ formatRecord(mode.theirs) }}</span>
          <span role="cell" class="tnum text-right text-base text-muted">{{ formatRecord(mode.mine) }}</span>
        </div>
      </div>
    </div>

    <div class="grid grid-cols-1 items-start gap-4 md:grid-cols-3">
      <section class="chamfer relative border border-line bg-surface p-4">
        <div class="flex items-baseline justify-between gap-3">
          <h4 class="font-heading text-lg leading-tight">Top players</h4>
          <span v-if="scout.players.length" class="eyebrow text-muted" aria-hidden="true">K/D</span>
        </div>
        <p v-if="!scout.players.length" class="mt-2 text-sm text-muted">No player stats yet.</p>
        <ol v-else class="mt-2 flex flex-col">
          <li v-for="p in scout.players" :key="p.player_key" class="flex items-center gap-2.5 border-b border-line py-2 text-sm last:border-b-0 last:pb-0">
            <UiAvatar :src="p.avatar_url" :name="p.name" size="xs" decorative />
            <RouterLink v-if="p.user_id" :to="`/players/${p.user_id}`" class="min-w-0 flex-1 truncate font-medium link-hover">{{ p.name }}</RouterLink>
            <span v-else class="min-w-0 flex-1 truncate font-medium">{{ p.name }}</span>
            <span class="shrink-0 text-xs text-muted"><span class="tnum">{{ p.maps_played }}</span> {{ p.maps_played === 1 ? 'map' : 'maps' }}</span>
            <span class="shrink-0"><span class="tnum font-semibold">{{ formatKd(p.kd) }}</span><span class="sr-only"> K/D</span></span>
          </li>
        </ol>
      </section>

      <section class="chamfer relative border border-line bg-surface p-4">
        <h4 class="font-heading text-lg leading-tight">Last results</h4>
        <p v-if="!scout.recent.length" class="mt-2 text-sm text-muted">No results yet.</p>
        <ol v-else class="mt-2 flex flex-col">
          <li v-for="r in scout.recent" :key="r.id" class="border-b border-line last:border-b-0">
            <RouterLink :to="`/matches/${r.id}`" class="flex items-center gap-2.5 py-2 text-sm link-hover">
              <span class="min-w-0 flex-1 truncate"><span class="text-muted">vs</span> {{ r.opponent.name }}</span>
              <span class="shrink-0 text-xs" :class="r.won ? 'text-win' : 'text-loss'">{{ r.label }}</span>
              <span class="tnum shrink-0 font-semibold">{{ r.score }}–{{ r.opponentScore }}</span>
            </RouterLink>
          </li>
        </ol>
      </section>

      <section class="chamfer relative border border-line bg-surface p-4">
        <h4 class="font-heading text-lg leading-tight">Your last meeting</h4>
        <p v-if="!meeting" class="mt-2 text-sm text-muted">You haven't played {{ opponent.name }} this season.</p>
        <template v-else>
          <p class="mt-2 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 border-b border-line pb-2 text-sm">
            <RouterLink :to="`/matches/${meeting.id}`" class="link"><LeagueTime :iso="meeting.scheduledAt" /></RouterLink>
            <span>
              <span class="text-xs" :class="meeting.won ? 'text-win' : 'text-loss'">{{ meeting.label }}</span>
              <span class="tnum ml-2 font-semibold">{{ meeting.score }}–{{ meeting.opponentScore }}</span>
            </span>
          </p>
          <!-- Edge to edge in the card, so the art runs its full width. -->
          <ol v-if="meeting.maps.length" class="-mx-4 -mb-4 flex flex-col">
            <li
              v-for="m in meeting.maps"
              :key="m.number"
              class="group/map relative isolate flex min-h-14 items-center gap-2.5 overflow-hidden border-b border-line px-4 text-sm [text-shadow:0_1px_8px_rgb(0_0_0/0.9)] last:border-b-0"
            >
              <MapRowArt :name="m.map" :image-url="m.imageUrl" />
              <span class="min-w-0 flex-1 leading-tight">
                <span class="block truncate font-heading text-xl leading-tight uppercase">{{ m.map }}</span>
                <span class="block truncate text-xs text-text/80">{{ m.mode }}</span>
              </span>
              <span class="shrink-0 text-xs font-semibold" :class="m.won ? 'text-win' : 'text-loss'">{{ m.won ? 'Won' : 'Lost' }}</span>
              <span class="tnum shrink-0 text-base font-semibold">{{ m.score ?? '–' }}–{{ m.opponentScore ?? '–' }}</span>
            </li>
          </ol>
          <p v-if="!meeting.maps.length" class="pt-2 text-sm text-muted">No maps were played.</p>
        </template>
      </section>
    </div>
    <p class="text-xs text-muted">Wins and losses per map this season. Forfeits and preseason have no map records.
      <template v-if="hasAdvice">
        “Play this” and “Avoid this” mark maps where one team wins at least two thirds of its games and the other loses as many, with 2 or more games each.
      </template>
    </p>
  </div>
</template>
