<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { rarityLabel, type CallingCardRarity } from '@/config/callingCards'
import { useCallingCards } from '@/composables/useCallingCards'
import { useMyProfile } from '@/composables/useMyProfile'
import { useReady } from '@/composables/useReady'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
const toast = useToast()
const { save } = useMyProfile()
// Uploaded cards (Control center) first, newest first; then the built-in designs.
const { pickable, resolve, loading } = useCallingCards()
const ready = useReady(() => loading.value)

type Filter = 'all' | CallingCardRarity
const filter = ref<Filter>('all')
const tabs = computed(() => [
  { value: 'all', label: `All ${pickable.value.length}` },
  ...(['legendary', 'epic', 'rare', 'common'] as const).map((r) => ({ value: r, label: rarityLabel[r] })),
])
const shown = computed(() => pickable.value.filter((c) => filter.value === 'all' || c.rarity === filter.value))

const rarityBadge: Record<CallingCardRarity, 'accent' | 'win' | 'outline' | 'neutral'> = {
  legendary: 'accent',
  epic: 'win',
  rare: 'outline',
  common: 'neutral',
}

const equipped = computed(() => resolve(auth.profile?.calling_card))
/** The card being saved, so only its button spins. */
const busy = ref<string | null>(null)

async function equip(id: string | null) {
  busy.value = id ?? 'none'
  const ok = await save({ calling_card: id })
  busy.value = null
  // An uploaded card can be deactivated or deleted while the page is open; the database refuses it then.
  if (!ok) return toast.error('Could not save your calling card. It may no longer be available; refresh and try again.')
  toast.success(id ? `${resolve(id)?.name} equipped. It shows on your player page.` : 'Calling card removed.')
}
</script>

<template>
  <div>
    <PageHeader
      eyebrow="Your profile"
      title="Calling cards"
      description="Banners that show off who you are. Equip one and it shows at the top of your public player page, with your name and team tag."
    >
      <template v-if="auth.user" #actions>
        <UiButton :to="`/players/${auth.user.id}`" variant="secondary">View my page</UiButton>
      </template>
    </PageHeader>
    <div class="mx-auto flex max-w-7xl flex-col gap-10 px-4 py-8 sm:px-6">
      <section aria-labelledby="equipped-title" class="flex flex-col gap-3">
        <h2 id="equipped-title" class="eyebrow-line text-faint">Equipped</h2>
        <div v-if="equipped" class="flex flex-col gap-3 lg:max-w-[calc(50%-0.75rem)]">
          <CallingCard :card="equipped.id" :image="equipped.image" :label="equipped.name" :name="auth.displayName" :tag="auth.team?.tag" />
          <div class="flex flex-wrap items-center justify-between gap-2">
            <p class="font-heading text-lg">
              {{ equipped.name }}
              <span v-if="!equipped.active" class="ml-1 align-middle text-xs font-normal text-muted normal-case">(retired: you keep it, but it's no longer in the list)</span>
            </p>
            <UiButton size="sm" variant="ghost" :loading="busy === 'none'" :disabled="busy !== null" @click="equip(null)">Remove</UiButton>
          </div>
        </div>
        <p v-else class="text-sm text-muted">Nothing equipped yet. Pick a card below.</p>
      </section>

      <UiLoadGate :ready="ready" variant="cards">
      <UiTabs v-model="filter" :tabs="tabs" label="Filter by rarity" variant="pill">
        <ul class="grid grid-cols-1 gap-6 pt-2 lg:grid-cols-2">
          <li v-for="c in shown" :key="c.id" class="flex flex-col gap-3">
            <div class="relative">
              <CallingCard
                :card="c.id"
                :image="c.image"
                :label="c.name"
                :name="auth.displayName"
                :tag="auth.team?.tag"
                :class="equipped?.id === c.id ? 'outline-2 outline-offset-2 outline-text' : ''"
              />
            </div>
            <div class="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
              <div class="min-w-0 flex-1">
                <h3 class="flex flex-wrap items-center gap-2 font-heading text-lg">
                  {{ c.name }}
                  <UiBadge :variant="rarityBadge[c.rarity]">{{ rarityLabel[c.rarity] }}</UiBadge>
                </h3>
                <p v-if="c.description" class="text-sm text-muted">{{ c.description }}</p>
              </div>
              <UiButton v-if="equipped?.id === c.id" size="sm" variant="secondary" disabled>Equipped</UiButton>
              <UiButton v-else size="sm" :loading="busy === c.id" :disabled="busy !== null" @click="equip(c.id)">
                Equip<span class="sr-only"> {{ c.name }}</span>
              </UiButton>
            </div>
          </li>
        </ul>
      </UiTabs>
      </UiLoadGate>
    </div>
  </div>
</template>
