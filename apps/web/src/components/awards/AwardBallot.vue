<script setup lang="ts">
import { computed, ref } from 'vue'
import { Check } from 'lucide-vue-next'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiInput from '@/components/ui/UiInput.vue'
import { factLine, togglePick, type AwardBlock, type AwardGroup, type AwardNominee } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'
import { normalize } from '@/lib/siteSearch'

/** The ballot: one section per award, tap to pick. Without `canVote` it's the list of nominees. */
const props = defineProps<{ groups: AwardGroup[]; blocked: Record<string, AwardBlock>; canVote: boolean }>()
const picks = defineModel<string[]>({ required: true })

/** Long lists (All-HSL) get a filter. */
const FILTER_FROM = 12
const search = ref<Record<string, string>>({})
function shown(g: AwardGroup): AwardNominee[] {
  const q = normalize(search.value[g.key] ?? '')
  return q ? g.nominees.filter((n) => normalize(`${n.name} ${n.team?.name ?? ''} ${n.team?.tag ?? ''}`).includes(q)) : g.nominees
}
const picked = computed(() => Object.fromEntries(props.groups.map((g) => [g.key, g.nominees.filter((n) => picks.value.includes(n.id)).length])))
const full = (g: AwardGroup) => g.spots > 1 && (picked.value[g.key] ?? 0) >= g.spots
const why = (n: AwardNominee) => ({ self: "That's you", teammate: 'Your teammate', division: 'Other division' })[props.blocked[n.id] ?? 'self']
</script>

<template>
  <div class="flex flex-col gap-10">
    <section v-for="g in groups" :key="g.key" :aria-labelledby="`award-${g.key}`">
      <div class="mb-3 flex flex-wrap items-end justify-between gap-x-6 gap-y-2">
        <div class="min-w-0">
          <h2 :id="`award-${g.key}`" class="font-heading text-3xl leading-none">
            {{ g.label }}<span v-if="g.divisionName" class="text-muted"> · {{ g.divisionName }}</span>
          </h2>
          <p class="mt-1.5 text-sm text-muted">{{ g.about }}</p>
        </div>
        <div v-if="g.nominees.length > FILTER_FROM" class="w-full sm:w-56">
          <UiInput v-model="search[g.key]" :label="`Find a nominee for ${g.label}`" hide-label placeholder="Find a player or team" />
        </div>
        <p v-if="canVote && g.spots > 1" class="text-sm text-muted" role="status">
          <span class="tnum font-bold text-text">{{ picked[g.key] }} of {{ g.spots }}</span> picked
        </p>
      </div>
      <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
        <li v-for="n in shown(g)" :key="n.id" class="min-w-0">
          <component
            :is="canVote && !blocked[n.id] ? 'button' : 'div'"
            :type="canVote && !blocked[n.id] ? 'button' : undefined"
            :aria-pressed="canVote && !blocked[n.id] ? picks.includes(n.id) : undefined"
            :disabled="canVote && !blocked[n.id] && full(g) && !picks.includes(n.id) ? true : undefined"
            class="chamfer relative flex min-h-16 w-full items-center gap-3 border px-3 py-2.5 text-left"
            :class="[
              picks.includes(n.id)
                ? 'border-text bg-surface-2 [--chamfer-line:var(--color-text)]'
                : 'border-line bg-surface',
              canVote && !blocked[n.id]
                ? 'ring-focus hover:border-muted hover:[--chamfer-line:var(--color-muted)] disabled:cursor-not-allowed disabled:opacity-50'
                : '',
              canVote && blocked[n.id] ? 'opacity-60' : '',
            ]"
            @click="canVote && !blocked[n.id] && (picks = togglePick(picks, g, n.id))"
          >
            <UiAvatar :src="n.avatar_url" :name="n.name" size="md" decorative />
            <span class="min-w-0 flex-1">
              <span class="block truncate font-semibold">{{ shortGamertag(n.name) }}</span>
              <span class="block truncate text-xs text-muted">
                <template v-if="canVote && blocked[n.id]">{{ why(n) }}</template>
                <template v-else><template v-if="n.team && n.category !== 'caster'">{{ n.team.tag }} · </template>{{ factLine(n) }}</template>
              </span>
            </span>
            <span
              v-if="canVote && !blocked[n.id]"
              class="grid size-6 shrink-0 place-items-center border"
              :class="picks.includes(n.id) ? 'border-brand bg-brand text-on-brand' : 'border-line-strong'"
              aria-hidden="true"
            ><Check v-if="picks.includes(n.id)" class="size-4" /></span>
          </component>
        </li>
      </ul>
      <p v-if="!shown(g).length" class="text-sm text-muted">Nobody here matches that.</p>
    </section>
  </div>
</template>
