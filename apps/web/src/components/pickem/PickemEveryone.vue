<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PickemBracket from './PickemBracket.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { loadAllBrackets, type PickemRow, type PlayerBracket } from '@/composables/usePickem'
import type { BracketMatchIn, BracketTeam } from '@/lib/bracket'
import { crowdOf } from '@/lib/pickem'

/** Admins only (the database checks): every playoff bracket, also while picks are still open. */
const props = defineProps<{ seasonId: string; divisionId: string | null; people: PickemRow[]; seeds: BracketTeam[]; matches: BracketMatchIn[] }>()
/** null while loading or after a failed load. */
const brackets = ref<PlayerBracket[] | null>(null)
const failed = ref(false)
watch(
  () => props.people,
  async () => {
    const rows = await loadAllBrackets(props.seasonId, props.divisionId)
    failed.value = !rows
    if (rows) brackets.value = rows
  },
  { immediate: true },
)

const crowd = computed(() => crowdOf((brackets.value ?? []).map((b) => b.picks)))
const list = computed(() =>
  (brackets.value ?? []).flatMap((b) => {
    const person = props.people.find((p) => p.user_id === b.userId)
    return person ? [{ ...b, name: person.name.split('#')[0]!, avatar: person.avatar_url, champion: props.seeds.find((t) => t.id === b.picks.F) }] : []
  }),
)
const shownId = ref<string | null>(null)
const shown = computed(() => list.value.find((b) => b.userId === shownId.value))
const modalOpen = computed({
  get: () => !!shown.value,
  set: (open) => {
    if (!open) shownId.value = null
  },
})
</script>

<template>
  <section aria-labelledby="pk-everyone" class="flex flex-col gap-3">
    <div>
      <h2 id="pk-everyone" class="font-heading text-2xl">Everyone's picks</h2>
      <p class="text-sm text-muted">Only Admins see this. Open a person to see their bracket and how everyone else picked each match.</p>
    </div>
    <p v-if="failed" role="alert" class="text-sm text-loss">Everyone's picks didn't load. Refresh the page.</p>
    <UiLoader v-else-if="!brackets" size="panel" />
    <p v-else-if="!list.length" class="text-sm text-muted">Nobody has sent in a bracket yet.</p>
    <ul v-else class="grid grid-cols-1 gap-2 sm:grid-cols-2">
      <li v-for="b in list" :key="b.userId" class="min-w-0">
        <button
          type="button"
          class="ring-focus flex min-h-14 w-full cursor-pointer items-center gap-2.5 border border-line bg-surface px-3 py-2 text-left text-sm hover:border-line-strong hover:bg-surface-2"
          @click="shownId = b.userId"
        >
          <UiAvatar :src="b.avatar" :name="b.name" size="sm" decorative />
          <span class="min-w-0 flex-1">
            <span class="block truncate font-semibold">{{ b.name }}</span>
            <span v-if="b.champion" class="block truncate text-xs text-muted">
              {{ b.champion.name }} in <span class="tnum">{{ b.finalMaps }}</span>
            </span>
          </span>
          <TeamLogo v-if="b.champion" :tag="b.champion.tag" :logo-url="b.champion.logoUrl" size="sm" decorative />
        </button>
      </li>
    </ul>

    <UiModal v-model="modalOpen" :title="shown ? `${shown.name}'s bracket` : 'Bracket'" size="lg">
      <template v-if="shown">
        <PickemBracket :model-value="shown.picks" :seeds="seeds" :matches="matches" :open="false" :crowd="crowd" />
        <p class="mt-4 text-sm text-muted">
          Tiebreaker: the final goes <span class="tnum text-text">{{ shown.finalMaps }}</span> maps. The percentages are the share of
          all brackets that picked that team there.
        </p>
      </template>
    </UiModal>
  </section>
</template>
