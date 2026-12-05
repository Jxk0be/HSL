<script setup lang="ts">
import UiCard from '@/components/ui/UiCard.vue'
import EightsTierMark from './EightsTierMark.vue'
import { IRIDESCENT_MIN_GAMES, IRIDESCENT_SPOTS, PLACEMENT_GAMES, START_RATING, TIERS, tierById, tierRange, type TierId } from '@/lib/eightsTiers'

/** The 8s skill tiers explained: each band with its Elo range and how many players are in it. */
defineProps<{ counts: Record<TierId, number>; placing: number }>()

const gamesText = PLACEMENT_GAMES === 1 ? 'their first confirmed game' : `they've played ${PLACEMENT_GAMES} confirmed games`
</script>

<template>
  <UiCard accent="neutral" as="section" aria-labelledby="tiers8-title">
    <h2 id="tiers8-title" class="eyebrow-line text-faint">Skill tiers</h2>
    <p class="mt-2 max-w-3xl text-sm text-muted">
      Your 8s tier comes from your Elo. Everyone starts at <span class="tnum text-text">{{ START_RATING }}</span> (Platinum) and shows as
      Unranked until {{ gamesText }}<span v-if="placing" class="hidden sm:inline">
      ({{ placing }} {{ placing === 1 ? 'player is' : 'players are' }} still unranked)</span>.
    </p>

    <ol class="chamfer relative mt-4 grid grid-cols-2 gap-px overflow-hidden border border-line bg-line sm:grid-cols-4 lg:grid-cols-7">
      <li v-for="t in TIERS" :key="t.id" class="flex flex-col gap-2 bg-surface p-3" :class="t.id === 'iridescent' ? 'card-accent' : ''">
        <EightsTierMark :tier="t" bare :size="40" />
        <span class="font-heading text-lg" :style="{ color: t.color }">{{ t.name }}</span>
        <span class="tnum text-xs text-muted">{{ tierRange(t) }}</span>
        <span class="tnum text-xs text-faint">{{ counts[t.id] }} {{ counts[t.id] === 1 ? 'player' : 'players' }}</span>
      </li>
      <!-- Fills the last cell of the 2- and 4-column grids (7 tiers + this = 8); the 7-column row needs no filler. -->
      <li class="flex flex-col gap-2 bg-surface p-3 lg:hidden">
        <EightsTierMark :tier="null" bare :size="40" />
        <span class="font-heading text-lg text-muted">Unranked</span>
        <span class="text-xs text-muted">{{ PLACEMENT_GAMES === 1 ? 'No games yet' : `Under ${PLACEMENT_GAMES} games` }}</span>
        <span class="tnum text-xs text-faint">{{ placing }} {{ placing === 1 ? 'player' : 'players' }}</span>
      </li>
    </ol>

    <dl class="mt-4 grid grid-cols-1 gap-4 text-sm sm:grid-cols-3">
      <div>
        <dt class="eyebrow text-text">How Elo moves</dt>
        <dd class="mt-1 text-muted">
          Each team's rating is the average of its 4 players. Beat a stronger team and you gain more; lose to a weaker one and you
          drop more. Your first 10 games move your Elo faster (up to 48 points a game, then 32).
        </dd>
      </div>
      <div>
        <dt class="eyebrow text-text">Moving up</dt>
        <dd class="mt-1 text-muted">
          Tiers are 100 Elo apart, so about three wins in a row against an even lobby moves you up one. Only confirmed matches count.
        </dd>
      </div>
      <div>
        <dt class="eyebrow" :style="{ color: tierById('iridescent').color }">Iridescent</dt>
        <dd class="mt-1 text-muted">
          Held by the top {{ IRIDESCENT_SPOTS }} players by Elo with at least {{ IRIDESCENT_MIN_GAMES }} games. It's always someone's, and you
          have to keep winning to hold it.
        </dd>
      </div>
    </dl>
    <p class="mt-4 text-xs text-faint">8s tiers are for pick-ups only. League eligibility uses your Call of Duty rank (rules 2.8–2.10).</p>
  </UiCard>
</template>
