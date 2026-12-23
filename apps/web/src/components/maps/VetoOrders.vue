<script setup lang="ts">
import { useVetoTemplates } from '@/composables/useVeto'
import { site } from '@/config/site'
import { stepText, VETO_FORMATS } from '@/lib/veto'

/** The public explanation of the map veto, with each format's order. Shown only while the running season uses it. */
const props = defineProps<{ modeNames: ReadonlyMap<number, string> }>()
const t = useVetoTemplates()
const name = (slot: number) => props.modeNames.get(slot) ?? 'mode'
const formats = () => VETO_FORMATS.flatMap((f) => {
  if (site.playoffsTbd && (f.key === 'bo5' || f.key === 'bo7')) return []
  const saved = t.templates.value.find((x) => x.key === f.key)
  return saved ? [{ ...f, ...saved }] : []
})
</script>

<template>
  <section v-if="t.inUse.value && t.templates.value.length" class="mt-10" aria-labelledby="veto-how">
    <h2 id="veto-how" class="eyebrow-line mb-3 text-muted">Map veto</h2>
    <p class="max-w-3xl text-sm text-muted">
      Before every league match the two teams’ captains ban and pick maps and choose lobby sides on the match page or in Discord.
      The higher seed chooses to be Team A or Team B. Until both teams have played a match that counts, a coin flip decides who chooses.
    </p>
    <p class="mt-3 max-w-3xl text-sm text-muted">
      <strong class="text-text">Regular season:</strong> it opens as soon as the match has a time and has to be finished 8 hours before the
      match. If the time was set less than 16 hours ahead, it’s halfway between then and the match. Each team’s turn time is counted.
      If the veto isn’t finished, the team that used more loses its remaining turns and the other team chooses every map and side that’s
      left. Anything not chosen 30 minutes before the match is random.
    </p>
    <p class="mt-3 max-w-3xl text-sm text-muted">
      <strong class="text-text">{{ site.playoffsTbd ? 'Preseason' : 'Preseason and playoffs' }}:</strong> it starts once both teams check in, with a short clock for every turn. When
      a turn’s time runs out, the choice is random.
    </p>
    <p v-if="site.playoffsTbd" class="mt-3 text-sm text-muted"><strong class="text-text">Playoffs:</strong> TBD.</p>
    <div class="mt-4 grid grid-cols-1 items-start gap-3 md:grid-cols-2">
      <details v-for="f in formats()" :key="f.key" class="chamfer relative border border-line bg-surface px-4 py-3">
        <summary class="cursor-pointer font-heading text-lg">{{ f.label }} <span class="font-sans text-sm font-normal text-muted normal-case">· {{ f.hint }}<template v-if="f.key !== 'bo5_regular'"> · <span class="tnum">{{ f.seconds }}</span> seconds a turn</template></span></summary>
        <ol class="mt-3 flex list-decimal flex-col gap-1 pl-6 text-sm">
          <li v-for="(s, i) in f.steps" :key="i">{{ stepText(s, f.order, name) }}</li>
        </ol>
      </details>
    </div>
  </section>
</template>
