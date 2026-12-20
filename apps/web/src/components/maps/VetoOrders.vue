<script setup lang="ts">
import { useVetoTemplates } from '@/composables/useVeto'
import { stepText, VETO_FORMATS } from '@/lib/veto'

/** The public explanation of the map veto, with each format's order. Shown only while the running season uses it. */
const props = defineProps<{ modeNames: ReadonlyMap<number, string> }>()
const t = useVetoTemplates()
const name = (slot: number) => props.modeNames.get(slot) ?? 'mode'
const formats = () => VETO_FORMATS.flatMap((f) => {
  const saved = t.templates.value.find((x) => x.key === f.key)
  return saved ? [{ ...f, ...saved }] : []
})
</script>

<template>
  <section v-if="t.inUse.value && t.templates.value.length" class="mt-10" aria-labelledby="veto-how">
    <h2 id="veto-how" class="eyebrow-line mb-3 text-muted">Map veto</h2>
    <p class="max-w-3xl text-sm text-muted">
      Before every league match the two captains ban and pick maps and choose lobby sides on the match page or in Discord. It starts
      once both teams check in. A coin flip decides who chooses Team A or Team B; in the playoffs the higher seed chooses.
      When a turn’s time runs out, the choice is random.
    </p>
    <div class="mt-4 grid grid-cols-1 items-start gap-3 md:grid-cols-2">
      <details v-for="f in formats()" :key="f.key" class="chamfer relative border border-line bg-surface px-4 py-3">
        <summary class="cursor-pointer font-heading text-lg">{{ f.label }} <span class="font-sans text-sm font-normal text-muted normal-case">· {{ f.hint }} · <span class="tnum">{{ f.seconds }}</span> seconds a turn</span></summary>
        <ol class="mt-3 flex list-decimal flex-col gap-1 pl-6 text-sm">
          <li v-for="(s, i) in f.steps" :key="i">{{ stepText(s, f.order, name) }}</li>
        </ol>
      </details>
    </div>
  </section>
</template>
