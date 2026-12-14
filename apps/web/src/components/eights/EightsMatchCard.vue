<script setup lang="ts">
import { computed } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import { TEAM_METHOD_LABELS, type EightsMatch } from '@/composables/useEights'
import type { EightsFace } from '@/lib/eightsFaces'
import { mapArt, slantedPanels } from '@/lib/mapArt'
import { shortGamertag } from '@/lib/players'
import { formatLocalDate, formatLocalTime } from '@/lib/time'

/** One 8s match: voting, drafting, live, or finished. The art is the maps being played. */
const props = defineProps<{
  match: EightsMatch
  face: (name: string) => EightsFace | null
  /** Uploaded map art by map name (bundled art otherwise). */
  mapImages?: ReadonlyMap<string, string>
  /** The Best of 3 modes, for the format vote. */
  bo3Order?: string
}>()

const m = computed(() => props.match)
const done = computed(() => m.value.winner != null)
const voting = computed(() => m.value.status === 'voting')
const maps = computed(() => {
  const list = m.value.best_of === 3 && m.value.maps?.length ? m.value.maps : m.value.map ? [{ mode: m.value.mode ?? '', map: m.value.map }] : []
  const panels = slantedPanels(list.length, 6)
  return list.map((x, i) => {
    const art = mapArt({ name: x.map, imageUrl: props.mapImages?.get(x.map) })
    return { ...x, ...panels[i]!, src: art ? (art.srcSm ?? art.src) : null }
  })
})
const format = computed(() =>
  [
    m.value.best_of ? `Best of ${m.value.best_of}` : null,
    m.value.team_method ? `${TEAM_METHOD_LABELS[m.value.team_method]} teams` : null,
    // No map recorded: the lobby picked it.
    !voting.value && !maps.value.length ? (m.value.mode ?? 'Their choice of mode') : null,
  ]
    .filter(Boolean)
    .join(' · '),
)
const status = computed(() => {
  if (m.value.status === 'drafting') return 'Captains draft'
  if (!voting.value) return 'Live'
  return m.value.vote_stage === 'format' ? 'Voting: format and teams' : 'Voting: mode and teams'
})
const signed = (n: number) => (n > 0 ? `+${n}` : n < 0 ? `−${Math.abs(n)}` : '±0')
const person = (name: string) => ({ name, face: props.face(name) })
const sides = computed(() =>
  (['a', 'b'] as const).map((t) => ({
    t,
    won: m.value.winner === t,
    people: (t === 'a' ? m.value.team_a : m.value.team_b).map(person),
    rating: t === 'a' ? m.value.rating_a : m.value.rating_b,
    change: t === 'a' ? m.value.change_a : m.value.change_b,
    captain: t === 'a' ? m.value.captain_a : m.value.captain_b,
    picking: m.value.status === 'drafting' && m.value.picking === t,
  })),
)
const pool = computed(() => (m.value.pool ?? []).map((p) => ({ ...person(p.name), rating: p.rating })))
</script>

<template>
  <article class="chamfer relative flex h-full flex-col border bg-surface" :class="done ? 'border-line' : 'border-line-strong [--chamfer-line:var(--color-line-strong)]'">
    <div class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 px-3 pt-3 pb-2.5 sm:px-4">
      <h3 class="flex items-baseline gap-2 font-heading text-xl">
        <span><span class="sr-only">8s match </span>#{{ m.number }}</span>
        <span v-if="format" class="font-sans text-xs font-normal tracking-normal text-muted normal-case">{{ format }}</span>
      </h3>
      <time v-if="done && m.resolved_at" :datetime="m.resolved_at" :title="formatLocalTime(m.resolved_at)" class="pr-2 text-xs text-muted">{{ formatLocalDate(m.resolved_at) }}</time>
      <UiBadge v-else-if="!done" :variant="m.status === 'live' ? 'live' : 'accent'" class="mr-2">{{ status }}</UiBadge>
    </div>

    <ol v-if="maps.length" class="relative isolate h-14 overflow-hidden border-y border-line bg-bg" aria-label="Maps">
      <li v-for="(x, i) in maps" :key="i" class="absolute inset-y-0 overflow-hidden bg-surface-2" :style="{ left: `${x.left}%`, width: `${x.width}%`, clipPath: x.clip }">
        <img v-if="x.src" :src="x.src" alt="" loading="lazy" decoding="async" class="absolute inset-0 size-full object-cover grayscale-[0.25]" />
        <span class="absolute inset-0 bg-bg/55" aria-hidden="true" />
        <span class="absolute inset-0 flex flex-col items-center justify-center px-3 text-center [text-shadow:0_1px_4px_rgb(0_0_0/0.9)]">
          <span class="font-heading text-lg leading-none">{{ x.map }}</span>
          <span class="mt-1 text-[0.6875rem] leading-tight font-semibold">{{ x.mode }}</span>
        </span>
      </li>
    </ol>

    <p v-if="voting && m.vote_ends_at" class="px-3 pb-3 text-sm text-muted sm:px-4">
      Vote closes in <span class="text-text"><UiCountdown :to="m.vote_ends_at" compact ended-label="now" /></span>.
      <template v-if="m.vote_stage === 'format' && bo3Order">Best of 3 plays {{ bo3Order }}.</template>
    </p>

    <div v-if="!voting" class="grid flex-1 grid-cols-2 divide-x divide-line">
      <div v-for="s in sides" :key="s.t" class="min-w-0 p-3 sm:px-4" :class="s.picking ? 'bg-surface-2' : ''">
        <p class="mb-2 flex items-baseline justify-between gap-2">
          <span v-if="done" class="font-heading text-lg" :class="s.won ? 'text-win' : 'text-loss'">{{ s.won ? 'Won' : 'Lost' }}</span>
          <span v-else class="font-heading text-lg whitespace-nowrap">Team {{ s.t.toUpperCase() }}</span>
          <span v-if="done && s.change != null" class="tnum text-xs" :class="s.won ? 'text-text' : 'text-muted'" :title="`Average Elo going in: ${s.rating}`">{{ signed(s.change) }} Elo</span>
          <span v-else-if="s.rating" class="tnum text-xs text-muted">{{ s.rating }} Elo</span>
        </p>
        <ul class="flex flex-col gap-1.5" :class="done && !s.won ? 'text-muted' : ''">
          <li v-for="p in s.people" :key="p.name" class="flex min-w-0 items-center gap-2 text-sm">
            <UiAvatar :src="p.face?.avatarUrl" :name="p.name" size="xs" decorative :class="done && !s.won ? 'opacity-60' : ''" />
            <RouterLink v-if="p.face" :to="`/players/${p.face.id}`" :title="p.name" class="link-hover truncate">{{ shortGamertag(p.name) }}</RouterLink>
            <span v-else class="truncate" :title="p.name">{{ shortGamertag(p.name) }}</span>
            <span v-if="p.name === s.captain" class="shrink-0 text-xs text-muted" title="Captain">(C)</span>
          </li>
        </ul>
        <p v-if="s.picking" class="mt-2 text-xs font-semibold">Picking now<template v-if="m.pick_ends_at"> · <UiCountdown :to="m.pick_ends_at" compact ended-label="now" /></template></p>
      </div>
    </div>

    <div v-if="pool.length" class="border-t border-line p-3 sm:p-4">
      <p class="mb-2 text-sm text-muted">{{ voting ? 'Players' : 'Still to pick' }}</p>
      <ul class="grid grid-cols-2 gap-x-4 gap-y-1.5 text-sm">
        <li v-for="p in pool" :key="p.name" class="flex min-w-0 items-center gap-2">
          <UiAvatar :src="p.face?.avatarUrl" :name="p.name" size="xs" decorative />
          <span class="truncate" :title="p.name">{{ shortGamertag(p.name) }}</span>
          <span class="tnum ml-auto text-xs text-muted">{{ p.rating }}</span>
        </li>
      </ul>
    </div>
  </article>
</template>
