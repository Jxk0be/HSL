<script setup lang="ts">
import { computed, ref } from 'vue'
import { Lock } from 'lucide-vue-next'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import RarityTag from '@/components/cards/RarityTag.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { rarityLabel, type CallingCardRarity } from '@/config/callingCards'
import { useLevelInfo } from '@/composables/useAchievements'
import { useCallingCards } from '@/composables/useCallingCards'
import { useMyProfile } from '@/composables/useMyProfile'
import { useReady } from '@/composables/useReady'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { isLocked, nameList, nextUnlock } from '@/lib/callingCardLevels'

const auth = useAuthStore()
const toast = useToast()
const { save, error: saveError } = useMyProfile()
const { pickable, resolve, loading, reload } = useCallingCards()
const { level, loading: levelLoading, reload: reloadLevel } = useLevelInfo(() => auth.user?.id)
const ready = useReady(() => loading.value || levelLoading.value)
const myLevel = computed(() => level.value?.level ?? null)
const next = computed(() => (level.value ? nextUnlock(pickable.value, level.value.level) : null))

// The filter chips wear the colors of the rarity tags on the cards.
const RARITY_CHIP: Record<CallingCardRarity, string> = {
  legendary: 'rarity-chip rarity-legendary',
  epic: 'rarity-chip rarity-epic',
  rare: 'border-win/40 bg-win-soft text-win',
  common: 'border-line-strong bg-surface-3 text-muted',
}
type Filter = 'all' | 'unlocked' | CallingCardRarity
const filter = ref<Filter>('all')
const tabs = computed(() => [
  { value: 'all', label: 'All', count: pickable.value.length },
  { value: 'unlocked', label: 'Unlocked', count: pickable.value.filter((c) => !isLocked(c, myLevel.value)).length },
  ...(['legendary', 'epic', 'rare', 'common'] as const).map((r) => ({ value: r, label: rarityLabel[r], chip: RARITY_CHIP[r] })),
])
const shown = computed(() => 
  pickable.value.filter((c) => filter.value === 'all' || (filter.value === 'unlocked' ? !isLocked(c, myLevel.value) : c.rarity === filter.value)),
)


const equipped = computed(() => resolve(auth.profile?.calling_card))
/** The card being saved, so only its button spins. */
const busy = ref<string | null>(null)

async function equip(id: string | null) {
  busy.value = id ?? 'none'
  const ok = await save({ calling_card: id })
  busy.value = null
  if (!ok) {
    // The card was retired, deleted or had its level raised while the page was open: show why, and what's true now.
    toast.error(saveError.value ?? 'Could not save your calling card. Please try again.')
    void reload()
    void reloadLevel()
    return
  }
  toast.success(id ? `${resolve(id)?.name} equipped. It shows on your player page.` : 'Calling card removed.')
}
</script>

<template>
  <div>
    <PageHeader
      art="heads"
      eyebrow="Your profile"
      title="Calling cards"
      description="Banners that show off who you are. Equip one and it shows at the top of your public player page, with your name and team tag."
    >
      <template v-if="auth.user" #actions>
        <UiButton :to="`/players/${auth.user.id}`" variant="secondary">View my page</UiButton>
      </template>
    </PageHeader>
    <UiLoadGate :ready="ready" class="mx-auto flex max-w-7xl flex-col gap-10 px-4 py-6 sm:px-6">
      <section v-if="level" aria-label="Your level" class="chamfer relative flex flex-col gap-4 border border-line bg-surface p-4 sm:flex-row sm:items-center sm:gap-8 sm:p-5">
        <div class="sm:w-72"><LevelBadge :level="level.level" :progress="level" /></div>
        <p class="text-sm">
          <template v-if="next">
            <span class="font-semibold">Level {{ next.level }}</span> unlocks {{ nameList(next.names) }}.
          </template>
          <template v-else>You've unlocked every calling card levels can open.</template>
          {{ ' ' }}<RouterLink v-if="auth.user" :to="`/players/${auth.user.id}/achievements`" class="link">How to earn XP</RouterLink>
        </p>
      </section>
      <section aria-labelledby="equipped-title" class="flex flex-col gap-3">
        <h2 id="equipped-title" class="eyebrow-line text-faint">Equipped</h2>
        <div v-if="equipped" class="flex flex-col gap-3 lg:max-w-[calc(50%-0.75rem)]">
          <CallingCard :card="equipped.id" :image="equipped.image" :label="equipped.name" :name="auth.displayName" :tag="auth.team?.tag" />
          <div class="flex flex-wrap items-center justify-between gap-2">
            <p class="font-heading text-lg">
              {{ equipped.name }}
              <span v-if="!equipped.active" class="ml-1 align-middle text-xs font-normal text-muted normal-case">(retired: you keep it, but it's no longer in the list)</span>
              <span v-else-if="equipped.exclusive && !equipped.owned" class="ml-1 align-middle text-xs font-normal text-muted normal-case">(exclusive now: you keep it until you switch)</span>
              <span v-else-if="isLocked(equipped, myLevel)" class="ml-1 align-middle text-xs font-normal text-muted normal-case">(needs level {{ equipped.minLevel }} now: you keep it until you switch)</span>
            </p>
            <UiButton size="sm" variant="ghost" :loading="busy === 'none'" :disabled="busy !== null" @click="equip(null)">Remove</UiButton>
          </div>
        </div>
        <p v-else class="text-sm text-muted">Nothing equipped yet. Pick a card below.</p>
      </section>

      <UiTabs v-model="filter" :tabs="tabs" label="Filter calling cards" variant="pill">
        <ul class="grid grid-cols-1 gap-6 pt-2 lg:grid-cols-2">
          <li v-for="c in shown" :key="c.id" class="flex flex-col gap-3">
            <div class="relative">
              <CallingCard
                :card="c.id"
                :image="c.image"
                :label="c.name"
                :name="auth.displayName"
                :tag="auth.team?.tag"
                :class="equipped?.id === c.id ? 'outline-2 outline-offset-2 outline-text' : isLocked(c, myLevel) ? 'opacity-35 grayscale' : ''"
              />
              <p v-if="equipped?.id !== c.id && isLocked(c, myLevel)" class="pointer-events-none absolute inset-0 grid place-items-center">
                <span class="flex items-center gap-2 border border-line-strong bg-bg/90 px-3 py-1.5 text-sm font-semibold">
                  <Lock class="size-4" aria-hidden="true" /><span class="sr-only">{{ c.exclusive ? 'Locked: ' : 'Locked: needs ' }}</span>{{ c.exclusive ? 'Exclusive' : `Level ${c.minLevel}` }}
                </span>
              </p>
            </div>
            <div class="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
              <div class="min-w-0 flex-1">
                <h3 class="flex flex-wrap items-center gap-2 font-heading text-lg">
                  {{ c.name }}
                  <RarityTag :rarity="c.rarity" />
                </h3>
                <p v-if="c.description" class="text-sm text-muted">{{ c.description }}</p>
              </div>
              <UiButton v-if="equipped?.id === c.id" size="sm" variant="secondary" disabled>Equipped</UiButton>
              <UiButton v-else-if="!isLocked(c, myLevel)" size="sm" :loading="busy === c.id" :disabled="busy !== null" @click="equip(c.id)">
                Equip<span class="sr-only"> {{ c.name }}</span>
              </UiButton>
            </div>
          </li>
        </ul>
      </UiTabs>
    </UiLoadGate>
  </div>
</template>
