<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { useLiveBroadcasts } from '@/composables/useBroadcasts'

/**
 * Slim gold live bar under the header. Shows every match being streamed; with several,
 * rotates every 6 seconds (paused while hovered or focused, or with the pause button).
 */
const { live } = useLiveBroadcasts()
const index = ref(0)
const paused = ref(false)
const hovering = ref(false)
const current = computed(() => live.value[index.value % Math.max(1, live.value.length)] ?? null)

watch(() => live.value.length, (n) => {
  if (index.value >= n) index.value = 0
})

const timer = setInterval(() => {
  if (live.value.length > 1 && !paused.value && !hovering.value) index.value = (index.value + 1) % live.value.length
}, 6000)
onUnmounted(() => clearInterval(timer))
</script>

<template>
  <div
    v-if="current"
    class="bg-accent text-on-accent print:hidden"
    role="region"
    aria-label="Live broadcasts"
    @mouseenter="hovering = true"
    @mouseleave="hovering = false"
    @focusin="hovering = true"
    @focusout="hovering = false"
  >
    <div class="mx-auto flex h-8 max-w-[90rem] items-center gap-3 px-4 text-sm sm:px-6">
      <span class="eyebrow flex shrink-0 items-center gap-1.5">
        <span class="size-1.5 animate-pulse rounded-full bg-on-accent motion-reduce:animate-none" aria-hidden="true" />
        Live
      </span>
      <p class="min-w-0 flex-1 truncate">
        <RouterLink
          :to="`/matches/${current.matchId}`"
          class="font-heading tracking-[0.06em] underline-offset-4 hover:underline focus-visible:outline-on-accent"
        >
          {{ current.homeTag }} <span class="opacity-60">vs</span> {{ current.awayTag }}
        </RouterLink>
        <span class="hidden opacity-75 sm:inline"> · cast by {{ current.caster }}</span>
      </p>
      <span v-if="live.length > 1" class="tnum shrink-0 text-xs opacity-75">{{ (index % live.length) + 1 }}/{{ live.length }}</span>
      <button
        v-if="live.length > 1"
        type="button"
        class="shrink-0 px-1.5 text-xs opacity-75 hover:opacity-100 focus-visible:outline-2 focus-visible:outline-on-accent"
        :aria-label="paused ? 'Resume rotating live matches' : 'Pause rotating live matches'"
        @click="paused = !paused"
      >
        <span aria-hidden="true">{{ paused ? '▶' : '❚❚' }}</span>
      </button>
      <RouterLink
        :to="{ path: '/watch', query: { match: current.matchId } }"
        class="eyebrow shrink-0 border border-on-accent/60 px-2.5 py-0.5 hover:bg-on-accent hover:text-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-on-accent"
      >
        Watch<span class="sr-only"> {{ current.homeName }} vs {{ current.awayName }}</span>
      </RouterLink>
    </div>
  </div>
</template>
