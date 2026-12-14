<script setup lang="ts">
import { computed } from 'vue'
import { Check, ClipboardPen, Crosshair, Crown, Trophy } from 'lucide-vue-next'
import { stepStates } from '@/components/ui/stepper'
import type { SeasonStep } from '@/lib/seasonPhase'

/**
 * The season's progress as a row of slanted blades, signups to champion. Finished ones are ash with
 * a check; the current one is bigger, with a gold-foil edge and a light crossing it. Where there's
 * no room (phones) only the current blade keeps its name; the rest show a number or an icon.
 */
const props = defineProps<{
  steps: readonly SeasonStep[]
  currentKey: string | null
  /** The small line under a step's name, by key. */
  notes: Readonly<Record<string, string>>
}>()

const ICONS = { signups: ClipboardPen, preseason: Crosshair, playoffs: Trophy, complete: Crown } as const
const blades = computed(() => {
  const states = stepStates(props.steps.map((s) => s.key), props.currentKey)
  return props.steps.map((s, i) => ({
    key: s.key,
    label: s.key === 'complete' ? 'Champion' : s.label,
    state: states[i]!,
    note: props.notes[s.key] ?? '',
    icon: ICONS[s.key as keyof typeof ICONS] ?? null,
    week: s.key.startsWith('week-') ? s.key.slice(5) : null,
  }))
})
const SPOKEN = { done: 'done', current: 'now', upcoming: 'to come' } as const
</script>

<template>
  <ol class="track" aria-label="Season progress">
    <li v-for="b in blades" :key="b.key" class="blade" :class="`is-${b.state}`" :aria-current="b.state === 'current' ? 'step' : undefined">
      <span class="sr-only">{{ b.label }}{{ b.note ? `, ${b.note}` : '' }} ({{ SPOKEN[b.state] }})</span>
      <span class="edge rarity-legendary" aria-hidden="true">
        <span class="face">
          <component :is="b.icon" v-if="b.icon" class="icon" :stroke-width="2.25" />
          <span v-if="b.week" class="num tnum">{{ b.week }}</span>
          <span class="text">
            <span class="label">{{ b.label }}</span>
            <span v-if="b.note" class="note">{{ b.note }}</span>
          </span>
          <Check v-if="b.state === 'done'" class="tick" :stroke-width="3" />
        </span>
      </span>
    </li>
  </ol>
</template>

<style scoped>
.track {
  --slant: 9px;
  container-type: inline-size;
  display: flex;
  align-items: center;
}
.blade {
  position: relative;
  flex: 1 1 0;
  min-width: 0;
  /* Neighbours' slants overlap, leaving an even gap between blades. */
  margin-left: calc(4px - var(--slant));
}
.blade:first-child {
  margin-left: 0;
}
.edge {
  display: block;
  height: 2.75rem;
  padding: 1px;
  background: var(--color-line-strong);
}
.face {
  position: relative;
  display: flex;
  height: 100%;
  align-items: center;
  justify-content: center;
  overflow: hidden;
  background: var(--color-surface);
  color: var(--color-faint);
}
.edge,
.face {
  --shape: polygon(var(--slant) 0, 100% 0, calc(100% - var(--slant)) 100%, 0 100%);
  clip-path: var(--shape);
}
/* The row starts and ends square. */
.blade:first-child :is(.edge, .face) {
  --shape: polygon(0 0, 100% 0, calc(100% - var(--slant)) 100%, 0 100%);
}
.blade:last-child :is(.edge, .face) {
  --shape: polygon(var(--slant) 0, 100% 0, 100% 100%, 0 100%);
}
.icon {
  width: 1rem;
  height: 1rem;
  flex-shrink: 0;
}
.num {
  font-size: 0.9375rem;
  font-weight: 700;
}
.text,
.tick {
  display: none;
}
.label {
  overflow: hidden;
  font-family: var(--font-display);
  font-size: 1.0625rem;
  font-weight: 800;
  line-height: 1.1;
  letter-spacing: 0.04em;
  text-overflow: ellipsis;
  text-transform: uppercase;
  white-space: nowrap;
}
.note {
  overflow: hidden;
  font-size: 0.75rem;
  line-height: 1.3;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.is-done .edge {
  background: linear-gradient(180deg, var(--color-text), #8f8a81);
}
.is-done .face {
  background: linear-gradient(180deg, #545048, #3b3832);
  color: #d6d0c6;
}
.is-done :is(.label, .tick) {
  color: var(--color-text);
}
/* Still to come: an empty slot. */
.is-upcoming .edge {
  background: var(--color-line);
}
.is-upcoming .face {
  background: var(--color-bg);
}

.is-current {
  flex: 0 0 auto;
  z-index: 1;
  filter: drop-shadow(0 0 14px rgb(213 169 69 / 0.4));
}
.is-current .edge {
  height: 3.5rem;
  padding: 2px;
  background: var(--edge);
}
.is-current .face {
  gap: 0.625rem;
  padding: 0 calc(var(--slant) + 0.625rem);
  background: linear-gradient(180deg, #3a2b10, #17120a);
  color: var(--color-accent-strong);
}
.is-current .text {
  display: grid;
}
.is-current .num {
  display: none;
}
.is-current .label {
  font-size: 1.25rem;
}
.is-current .note {
  color: var(--color-text);
}
.is-current .face::after {
  content: '';
  position: absolute;
  inset: 0;
  background: linear-gradient(105deg, transparent 38%, rgb(255 236 180 / 0.35) 50%, transparent 62%);
  transform: translateX(-110%);
  animation: blade-shine 5s ease-in-out infinite;
}

/* Room for names: every blade gets its label, then its dates. */
@container (min-width: 44rem) {
  .blade:not(.is-current) .text {
    display: grid;
    min-width: 0;
  }
  .blade:not(.is-current) :is(.num, .icon, .note) {
    display: none;
  }
  .blade:not(.is-current) .face {
    padding: 0 calc(var(--slant) + 0.125rem);
  }
}
@container (min-width: 60rem) {
  .edge {
    height: 3.5rem;
  }
  .is-current .edge {
    height: 4.25rem;
  }
  .is-current .face {
    padding: 0 2.25rem;
  }
  .is-current .icon {
    width: 1.5rem;
    height: 1.5rem;
  }
  .is-current .label {
    font-size: 1.625rem;
  }
  .blade:not(.is-current) .face {
    justify-content: flex-start;
    padding: 0 1rem 0 1.25rem;
  }
  .blade:not(.is-current) .note {
    display: block;
  }
  .tick {
    display: block;
    width: 0.875rem;
    height: 0.875rem;
    flex-shrink: 0;
    margin-left: auto;
  }
}
@keyframes blade-shine {
  0%,
  65% {
    transform: translateX(-110%);
  }
  100% {
    transform: translateX(110%);
  }
}
@media (prefers-reduced-motion: reduce) {
  .is-current .face::after {
    animation: none;
  }
}
</style>
