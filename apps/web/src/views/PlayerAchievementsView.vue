<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { ChevronDown, ChevronUp, Pin, PinOff, X } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import AchievementCard from '@/components/achievements/AchievementCard.vue'
import AchievementMedal from '@/components/achievements/AchievementMedal.vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useAchievements, useXpRules } from '@/composables/useAchievements'
import { usePlayer } from '@/composables/useDirectory'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { site } from '@/config/site'
import { pageLoad } from '@/lib/pageLoad'
import { filterAchievements, MAX_PINS, movePin, RARITIES, RARITY_LABELS, unlockedCount, type Rarity, type StatusFilter } from '@/lib/achievements'
import { useAuthStore } from '@/stores/auth'

const route = useRoute()
const auth = useAuthStore()
const toast = useToast()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const own = computed(() => !!auth.user && auth.user.id === id.value)

const { player, loading: playerLoading } = usePlayer(id)
const { achievements, level, loading, failed, pins, savePins } = useAchievements(id)
const { rules, loading: rulesLoading } = useXpRules()
const ready = useReady(() => playerLoading.value || loading.value || rulesLoading.value)

watch(player, (p) => {
  if (p) document.title = `${p.name}'s achievements · ${site.shortName}`
})

const status = ref<StatusFilter>('all')
const rarity = ref<Rarity | 'all' | ''>('all')
const unlocked = computed(() => unlockedCount(achievements.value))
const tabs = computed(() => [
  { value: 'all' as const, label: 'All', count: achievements.value.length },
  { value: 'unlocked' as const, label: 'Unlocked', count: unlocked.value },
  { value: 'locked' as const, label: 'Locked', count: achievements.value.length - unlocked.value },
])
const rarityOptions = [{ value: 'all' as const, label: 'All rarities' }, ...RARITIES.map((r) => ({ value: r, label: RARITY_LABELS[r] }))]
const shown = computed(() => filterAchievements(achievements.value, status.value, rarity.value || 'all'))

// Arriving from a medal on the player page (#<achievement id>): go to its card and mark it.
const picked = computed(() => decodeURIComponent(route.hash.slice(1)))
watch(
  [ready, picked],
  async ([isReady, aid]) => {
    if (!isReady || !achievements.value.some((a) => a.id === aid)) return
    status.value = 'all'
    rarity.value = 'all'
    await nextTick()
    const card = document.getElementById(aid)
    card?.scrollIntoView({ block: 'center' })
    card?.focus({ preventScroll: true })
  },
  { immediate: true },
)

// The showcase (own page only). Changes show at once and save in the background.
const pinList = computed(() => pins())
const pinned = computed(() => pinList.value.map((p) => achievements.value.find((a) => a.id === p)!))
const full = computed(() => pinList.value.length >= MAX_PINS)
const announcement = ref('')

async function save(ids: string[], said: string) {
  announcement.value = said
  const problem = await savePins(ids)
  if (problem) toast.error(problem)
}
function toggle(aid: string, name: string) {
  if (pinList.value.includes(aid)) return save(pinList.value.filter((p) => p !== aid), `${name} unpinned`)
  if (full.value) return toast.error(`You can pin up to ${MAX_PINS}. Unpin one first.`)
  return save([...pinList.value, aid], `${name} pinned`)
}
async function move(aid: string, name: string, by: -1 | 1) {
  const next = movePin(pinList.value, aid, by)
  const place = next.indexOf(aid)
  void save(next, `${name} is now number ${place + 1}`)
  // Keep the keyboard on the row that moved; at an end, on the button that still works.
  await nextTick()
  const dir = place === 0 ? 'down' : place === next.length - 1 ? 'up' : by === -1 ? 'up' : 'down'
  document.getElementById(`pin-${dir}-${aid}`)?.focus()
}
/** Unpinning from the list removes the focused button, so focus goes to the list's heading. */
async function remove(aid: string, name: string) {
  void toggle(aid, name)
  await nextTick()
  document.getElementById('showcase-title')?.focus()
}
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading achievements…" />
    <div v-else-if="!player" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="Player not found" description="This player doesn't exist or hasn't set up their profile.">
        <UiButton to="/players" variant="secondary">All players</UiButton>
      </UiEmptyState>
    </div>
    <template v-else>
      <PageHeader art="spotlight" eyebrow="Achievements" :title="player.name">
        <template #actions>
          <UiButton :to="`/players/${player.id}`" variant="secondary">{{ own ? 'My player page' : 'Player page' }}</UiButton>
        </template>
      </PageHeader>

      <!-- Phones: level and showcase, the list, then how to earn XP. Wide: the list, with the rest beside it. -->
      <div class="mx-auto grid max-w-7xl grid-cols-1 gap-6 px-4 py-6 sm:px-6 lg:grid-cols-[1fr_20rem] lg:grid-rows-[auto_1fr]">
        <div class="flex min-w-0 flex-col gap-6 lg:col-start-2">
          <UiCard v-if="level" aria-label="Level">
            <LevelBadge :level="level.level" :progress="level" />
          </UiCard>
          <UiCard v-if="own" as="section" aria-labelledby="showcase-title">
            <h2 id="showcase-title" tabindex="-1" class="font-heading text-2xl leading-tight outline-none">
              Your showcase <span class="tnum text-sm text-muted">{{ pinned.length }}/{{ MAX_PINS }}</span>
            </h2>
            <p class="mt-1 text-sm text-muted">Pin up to {{ MAX_PINS }} for your player page. Empty spots fill with your latest.</p>
            <ol v-if="pinned.length" class="mt-4 flex flex-col divide-y divide-line border-y border-line">
              <li v-for="(a, i) in pinned" :key="a.id" class="flex items-center gap-2 py-2">
                <AchievementMedal :rarity="a.rarity" :icon="a.icon" :image-url="a.imageUrl" :size="40" />
                <span class="min-w-0 flex-1 text-sm">{{ a.name }}</span>
                <button :id="`pin-up-${a.id}`" type="button" class="pin-button" :disabled="i === 0" :aria-label="`Move ${a.name} up`" @click="move(a.id, a.name, -1)">
                  <ChevronUp class="size-4" aria-hidden="true" />
                </button>
                <button :id="`pin-down-${a.id}`" type="button" class="pin-button" :disabled="i === pinned.length - 1" :aria-label="`Move ${a.name} down`" @click="move(a.id, a.name, 1)">
                  <ChevronDown class="size-4" aria-hidden="true" />
                </button>
                <button type="button" class="pin-button" :aria-label="`Unpin ${a.name}`" @click="remove(a.id, a.name)">
                  <X class="size-4" aria-hidden="true" />
                </button>
              </li>
            </ol>
            <p class="sr-only" role="status">{{ announcement }}</p>
          </UiCard>
        </div>

        <div class="min-w-0 lg:col-start-1 lg:row-span-2 lg:row-start-1">
          <UiEmptyState v-if="failed" title="Couldn't load achievements" description="Please refresh the page to try again." />
          <div v-else class="relative">
            <UiSelect v-model="rarity" label="Rarity" hide-label :options="rarityOptions" class="mb-4 sm:absolute sm:top-0 sm:right-0 sm:mb-0 sm:w-40" />
            <UiTabs v-model="status" :tabs="tabs" label="Filter achievements" variant="pill">
              <ul v-if="shown.length" class="grid grid-cols-1 gap-3 pt-2 md:grid-cols-2">
                <li v-for="a in shown" :id="a.id" :key="a.id" tabindex="-1" class="grid outline-none">
                  <AchievementCard :achievement="a" :class="a.id === picked && ['picked', { 'picked-pulse': !pageLoad.covered.value }]">
                    <button
                      v-if="own && a.unlockedAt"
                      type="button"
                      class="inline-flex min-h-8 shrink-0 items-center gap-1.5 border px-2.5 text-xs font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
                      :class="a.pinned ? 'border-text bg-surface-2 text-text' : 'border-line-strong text-muted hover:border-muted hover:text-text'"
                      :aria-label="`${a.pinned ? 'Unpin' : 'Pin'} ${a.name}`"
                      @click="toggle(a.id, a.name)"
                    >
                      <component :is="a.pinned ? PinOff : Pin" class="size-3.5" aria-hidden="true" />{{ a.pinned ? 'Unpin' : 'Pin' }}
                    </button>
                  </AchievementCard>
                </li>
              </ul>
              <p v-else class="pt-4 text-sm text-muted">{{ status === 'unlocked' ? 'Nothing unlocked here yet.' : 'Nothing here.' }}</p>
            </UiTabs>
          </div>
        </div>

        <UiCard v-if="rules.length" title="How to earn XP" class="self-start lg:col-start-2">
          <dl class="flex flex-col divide-y divide-line text-sm">
            <div v-for="r in rules" :key="r.key" class="flex items-baseline justify-between gap-3 py-2">
              <dt class="text-muted">{{ r.label }}</dt>
              <dd class="tnum shrink-0">+{{ r.points.toLocaleString('en-US') }}</dd>
            </div>
          </dl>
          <p class="mt-3 text-xs text-muted">Levels and achievements update a few minutes after a result is confirmed or a stat sheet is saved.</p>
        </UiCard>
      </div>
    </template>
  </div>
</template>

<style scoped>
/* The gold edge stays; the glow pulses twice once the loading screen is gone. Inset, because the cut corner clips. */
.picked {
  --chamfer-line: var(--color-accent);
  border-color: var(--color-accent);
}
@media (prefers-reduced-motion: no-preference) {
  .picked-pulse {
    animation: picked 1.1s ease-out 0.25s 2;
  }
}
@keyframes picked {
  30% {
    background-color: var(--color-surface-3);
    box-shadow: inset 0 0 28px rgb(213 169 69 / 0.45);
  }
}
.pin-button {
  display: grid;
  width: 2rem;
  height: 2rem;
  flex-shrink: 0;
  place-items: center;
  border: 1px solid var(--color-line-strong);
  color: var(--color-muted);
}
.pin-button:hover:not(:disabled) {
  border-color: var(--color-muted);
  color: var(--color-text);
}
.pin-button:focus-visible {
  outline: 2px solid var(--color-accent);
  outline-offset: 2px;
}
.pin-button:disabled {
  opacity: 0.35;
}
</style>
