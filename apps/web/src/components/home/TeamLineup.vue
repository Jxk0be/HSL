<script setup lang="ts">
import { computed } from 'vue'
import { Plus } from 'lucide-vue-next'
import type { StandingRow } from '@/composables/useStats'
import { useAuthStore } from '@/stores/auth'
import { lineupRows } from '@/lib/lineup'

/**
 * A division's teams as a row of tall slanted blades, each lit by its own logo. The one you point at
 * or tab to opens up. Phones get three across. Order follows the standings.
 */
const props = defineProps<{
  teams: StandingRow[]
  label: string
  /** Adds an open blade that leads to signing up a team. */
  open?: boolean
}>()
const auth = useAuthStore()
const rows = computed(() => lineupRows([...props.teams.map((team) => ({ key: team.team_id, team })), ...(props.open ? [{ key: 'open', team: null }] : [])]))
</script>

<template>
  <ul class="lineup" :aria-label="label">
    <li v-for="(row, r) in rows" :key="r" class="row" role="presentation">
      <ul class="blades" role="presentation">
        <li v-for="{ key, team } in row" :key="key" class="blade" :class="{ mine: team && auth.team?.id === team.team_id, empty: !team }">
          <RouterLink v-if="team" :to="`/teams/${team.team_id}`" class="edge">
            <span class="panel">
              <img v-if="team.logo_url" :src="team.logo_url" alt="" loading="lazy" decoding="async" class="glow" />
              <span class="shade" />
              <img v-if="team.logo_url" :src="team.logo_url" alt="" loading="lazy" decoding="async" class="logo" />
              <span v-else class="font-heading text-4xl text-muted sm:text-6xl" aria-hidden="true">{{ team.tag }}</span>
              <span class="name">
                <span class="line-clamp-3 font-heading text-base leading-none text-balance sm:text-xl xl:text-2xl">{{ team.name }}</span>
                <span v-if="team.played" class="tnum mt-1 block text-sm text-muted sm:text-base">{{ team.wins }}–{{ team.losses }}</span>
                <span v-else-if="auth.team?.id === team.team_id" class="mt-1 block text-xs text-muted sm:text-sm">Your team</span>
              </span>
            </span>
          </RouterLink>
          <RouterLink v-else to="/my-team" class="edge">
            <span class="panel">
              <Plus class="size-8 sm:size-10" :stroke-width="1.5" aria-hidden="true" />
              <span class="name font-heading text-base leading-none sm:text-xl xl:text-2xl">Your team here</span>
            </span>
          </RouterLink>
        </li>
      </ul>
    </li>
  </ul>
</template>

<style scoped>
.lineup {
  --slant: 12px;
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 6px;
}
.row,
.blades {
  display: contents;
}
.blade {
  min-width: 0;
}
.edge {
  display: block;
  height: 11rem;
  padding: 1px;
  background: var(--color-line-strong);
}
.edge,
.panel {
  clip-path: polygon(var(--start, var(--slant)) 0, 100% 0, calc(100% - var(--end, var(--slant))) 100%, 0 100%);
}
.panel {
  position: relative;
  isolation: isolate;
  display: grid;
  height: 100%;
  place-items: center;
  padding-bottom: 2.5rem;
  overflow: hidden;
  background: var(--color-surface);
}
.glow {
  position: absolute;
  inset: 0;
  z-index: -2;
  width: 100%;
  height: 100%;
  scale: 1.6;
  object-fit: cover;
  opacity: 0.6;
  filter: blur(32px) saturate(2.2);
  transition: opacity 300ms;
}
.shade {
  position: absolute;
  inset: 0;
  z-index: -1;
  background: linear-gradient(to top, var(--color-bg) 8%, rgb(10 10 11 / 0.55) 45%, transparent);
}
/* Soft edges and "lighten", so a logo on a solid black square doesn't read as a box. */
.logo {
  width: 5rem;
  height: 5rem;
  object-fit: contain;
  mix-blend-mode: lighten;
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
.name {
  position: absolute;
  inset: auto calc(var(--slant) + 0.25rem) 0.875rem;
  text-align: center;
  /* The slant puts the middle further left down here. */
  translate: calc(var(--slant) * -0.35) 0;
}

.mine .edge {
  background: var(--color-text);
}
.empty .edge {
  background: var(--color-line-strong);
}
.empty .panel {
  background: var(--color-bg);
  color: var(--color-muted);
}
.edge:hover {
  background: var(--color-text);
}
.edge:hover .glow,
.edge:focus-visible .glow {
  opacity: 0.95;
}
.empty .edge:hover .panel {
  color: var(--color-text);
}
/* The clip hides an outline, so focus thickens the edge in gold. */
.edge:focus-visible {
  outline: none;
  padding: 3px;
  background: var(--color-accent);
}

@media (min-width: 48rem) {
  .lineup {
    --slant: 36px;
    grid-template-columns: minmax(0, 1fr);
    gap: 8px;
  }
  .row {
    display: block;
    min-width: 0;
  }
  .blades {
    display: flex;
  }
  .blade {
    flex: 1 1 0;
    transition: flex-grow 380ms cubic-bezier(0.22, 1, 0.36, 1);
  }
  /* A row starts and ends square. */
  .blade:first-child {
    --start: 0px;
  }
  .blade:last-child {
    --end: 0px;
  }
  /* Neighbors' slants overlap, leaving an even gap between blades. */
  .blade + .blade {
    margin-left: calc(8px - var(--slant));
  }
  .blade:is(:hover, :focus-within) {
    flex-grow: 1.35;
  }
  .edge {
    height: 19rem;
  }
  .panel {
    padding-bottom: 3.5rem;
  }
  .logo {
    width: min(10rem, 74%);
    height: auto;
    aspect-ratio: 1;
  }
  .name {
    inset-block-end: 1.25rem;
  }
}
</style>
