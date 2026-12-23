<script setup lang="ts">
import { computed } from 'vue'
import { Check, X } from 'lucide-vue-next'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import { SLOTS, isBye, type BracketMatchIn, type BracketTeam } from '@/lib/bracket'
import { crowdShare, sides, slotPoints, sourceName, verdict, withPick, type Picks } from '@/lib/pickem'
import type { PickemCrowd } from '@/composables/usePickem'

/**
 * The playoff pick'em bracket: tap a team to send it to the next round. Once picks close it shows
 * how each pick turned out and what share of everyone made it.
 */
const props = defineProps<{ seeds: BracketTeam[]; matches: BracketMatchIn[]; open: boolean; crowd: PickemCrowd[] }>()
const picks = defineModel<Picks>({ required: true })

const seedOf = computed(() => new Map(props.seeds.map((t, i) => [t.id, i + 1])))
const rounds = computed(() =>
  (['Quarterfinals', 'Semifinals', 'Final'] as const).map((title, i) => ({
    title,
    points: 2 ** i,
    slots: SLOTS.filter((d) => d.round === i + 1).map((def) => ({
      def,
      bye: isBye(def, props.seeds),
      bestOf: props.matches.find((m) => m.slot === def.slot && m.status !== 'cancelled')?.bestOf ?? def.bestOf,
      result: props.open || isBye(def, props.seeds) ? 'pending' : verdict(def.slot, picks.value[def.slot], props.matches),
      teams: sides(def, props.seeds, picks.value).map((team, side) => ({
        key: team?.id ?? `${def.slot}-${side}`,
        team,
        label: team?.name ?? (isBye(def, props.seeds) ? 'Bye' : sourceName(side ? def.away : def.home)),
        picked: !!team && picks.value[def.slot] === team.id,
        share: team ? crowdShare(props.crowd, def.slot, team.id) : null,
      })),
    })),
  })),
)

function choose(slot: string, team: BracketTeam | null) {
  if (props.open && team) picks.value = withPick(picks.value, slot, team.id, props.seeds)
}
</script>

<template>
  <ol class="grid grid-cols-1 gap-6 md:grid-cols-3 md:gap-4">
    <li v-for="r in rounds" :key="r.title" class="flex min-w-0 flex-col">
      <h3 class="mb-3 flex items-baseline justify-between gap-2">
        <span class="eyebrow-line text-base! text-text sm:text-lg!">{{ r.title }}</span>
        <span class="tnum text-xs text-muted">{{ r.points }} pt{{ r.points > 1 ? 's' : '' }}</span>
      </h3>
      <ol class="flex flex-1 flex-col justify-around gap-3">
        <li
          v-for="s in r.slots"
          :key="s.def.slot"
          role="group"
          :aria-label="s.bye ? `${s.def.name}, a bye` : `${s.def.name}, best of ${s.bestOf}`"
          class="chamfer chamfer-sm relative border bg-surface"
          :class="s.result === 'right' ? 'border-win/50 [--chamfer-line:var(--color-win)]' : 'border-line'"
        >
          <p class="flex items-center justify-between gap-2 border-b border-line py-1 pr-4 pl-3 text-xs text-muted">
            <span>{{ s.def.short }} · {{ s.bye ? 'No match to pick' : `Best of ${s.bestOf}` }}</span>
            <span v-if="s.result === 'right'" class="tnum flex items-center gap-1 font-semibold text-win">
              <Check class="size-3.5" aria-hidden="true" />+{{ slotPoints(s.def) }}<span class="sr-only"> points</span>
            </span>
            <span v-else-if="s.result === 'wrong'" class="flex items-center gap-1 text-loss"><X class="size-3.5" aria-hidden="true" />Missed</span>
          </p>
          <component
            :is="open ? 'button' : 'div'"
            v-for="(t, i) in s.teams"
            :key="t.key"
            v-bind="open ? { type: 'button', disabled: !t.team || s.bye, 'aria-pressed': t.picked } : {}"
            class="flex min-h-12 w-full items-center gap-2.5 px-3 py-1.5 text-left text-sm"
            :class="[
              i ? 'border-t border-line' : '',
              t.picked ? 'bg-brand font-semibold text-on-brand' : !t.team ? 'text-faint' : open ? 'cursor-pointer hover:bg-surface-2' : 'text-muted',
              open ? 'ring-focus' : '',
            ]"
            @click="choose(s.def.slot, t.team)"
          >
            <template v-if="t.team">
              <span class="tnum w-3 text-xs" :class="t.picked ? '' : 'text-muted'"><span class="sr-only">Seed </span>{{ seedOf.get(t.team.id) }}</span>
              <TeamLogo :tag="t.team.tag" :logo-url="t.team.logoUrl" size="sm" decorative />
            </template>
            <span class="min-w-0 flex-1 truncate">{{ t.label }}</span>
            <span v-if="!open && t.picked" class="sr-only">(picked)</span>
            <Check v-if="open && t.picked" class="size-4 shrink-0" aria-hidden="true" />
            <span v-if="t.share !== null" class="tnum text-xs" :title="`${t.share}% of brackets picked them here`">{{ t.share }}%</span>
          </component>
        </li>
      </ol>
    </li>
  </ol>
</template>
