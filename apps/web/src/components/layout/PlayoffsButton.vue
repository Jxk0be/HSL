<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import { usePlayoffNav } from '@/composables/usePlayoffs'
import { isNavActive } from './navIcons'

/**
 * The nav's Playoffs button: a dark plate with a gold-foil edge that fills with foil on hover and on
 * the page itself. Only there while the running season has a bracket. In the headers it shrinks to
 * the bracket mark where space is tight; `block` is the full-width one in the phone More sheet.
 */
defineProps<{ block?: boolean }>()
const route = useRoute()
const { show, status } = usePlayoffNav()
const active = computed(() => isNavActive('/playoffs', route.path))
</script>

<template>
  <RouterLink
    v-if="show"
    to="/playoffs"
    class="pb rarity-legendary"
    :class="{ 'is-block': block, 'is-active': active }"
    :aria-current="active ? 'page' : undefined"
    :aria-label="status ? `Playoff bracket, ${status}` : 'Playoff bracket'"
  >
    <span class="pb-face">
      <!-- A little bracket: four lines in, one champion out. -->
      <svg viewBox="0 0 24 24" class="size-5 shrink-0" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
        <path d="M1 3h6v6H1M1 15h6v6H1M7 6h6v12H7M13 12h4" />
        <path d="m20 8.5 3.5 3.5-3.5 3.5-3.5-3.5z" fill="currentColor" stroke="none" />
      </svg>
      <span class="pb-label">Playoff bracket</span>
      <span v-if="status" class="pb-status">{{ status }}</span>
    </span>
  </RouterLink>
</template>

<style scoped>
/* The link is the foil edge and .pb-face the plate 1px inside it, both with the cut corner. */
.pb {
  --cut: 9px;
  --plate: polygon(0 0, calc(100% - var(--cut)) 0, 100% var(--cut), 100% 100%, 0 100%);
  position: relative;
  display: inline-flex;
  flex-shrink: 0;
  height: 2.5rem;
  min-width: 2.5rem;
  padding: 1px;
  clip-path: var(--plate);
  background: var(--edge);
}
.pb-face {
  position: relative;
  display: flex;
  flex: 1;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  overflow: hidden;
  clip-path: var(--plate);
  background: linear-gradient(180deg, #2a2010, #14110b);
  color: var(--color-accent-strong);
  font-family: var(--font-display);
  font-size: 1rem;
  font-weight: 800;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  white-space: nowrap;
}
/* The foil, faded in over the plate (a gradient can't transition). */
.pb-face::before {
  content: '';
  position: absolute;
  inset: 0;
  background: var(--face);
  opacity: 0;
  transition: opacity 180ms;
}
/* A light that crosses the plate now and then. */
.pb-face::after {
  content: '';
  position: absolute;
  inset: 0;
  background: linear-gradient(105deg, transparent 38%, rgb(255 236 180 / 0.35) 50%, transparent 62%);
  transform: translateX(-110%);
  animation: pb-shine 7s ease-in-out infinite;
  pointer-events: none;
}
.pb-face > * {
  position: relative;
  z-index: 1;
}
.pb:hover .pb-face,
.pb.is-active .pb-face {
  color: var(--ink);
}
.pb:hover .pb-face::before,
.pb.is-active .pb-face::before {
  opacity: 1;
}
/* The shape clips outside outlines: an ink gap inside the gold edge marks focus. */
.pb:focus-visible {
  outline: none;
  padding: 2px;
  background: var(--color-accent-strong);
}
.pb:focus-visible .pb-face {
  box-shadow: inset 0 0 0 2px var(--color-bg);
}
.pb:focus-visible .pb-face::before {
  inset: 2px;
}

.pb-label,
.pb-status {
  display: none;
}
.pb-status {
  border-left: 1px solid currentcolor;
  padding-left: 0.5rem;
  font-family: var(--font-sans);
  font-size: 0.6875rem;
  line-height: 1;
  letter-spacing: 0.06em;
}
.is-block {
  display: flex;
  height: 3.5rem;
}
.is-block .pb-face {
  justify-content: flex-start;
  padding: 0 1rem;
  font-size: 1.25rem;
}
.is-block .pb-label,
.is-block .pb-status {
  display: inline;
}
.is-block .pb-status {
  margin-left: auto;
  border: 0;
  font-size: 0.8125rem;
}
/* Headers: the name from sm to lg and again from xl; the status where the nav leaves room. */
@media (min-width: 40rem) and (max-width: 63.99rem), (min-width: 80rem) {
  .pb-face {
    padding: 0 0.875rem;
  }
  .pb-label {
    display: inline;
  }
}
@media (min-width: 48rem) and (max-width: 63.99rem), (min-width: 90rem) {
  .pb-status {
    display: inline;
  }
}
/* The smallest phones only have it in the More sheet. */
@media (max-width: 22.49rem) {
  .pb:not(.is-block) {
    display: none;
  }
}
@keyframes pb-shine {
  0%,
  70% {
    transform: translateX(-110%);
  }
  100% {
    transform: translateX(110%);
  }
}
@media (prefers-reduced-motion: reduce) {
  .pb-face::after {
    animation: none;
  }
}
</style>
