<script setup lang="ts">
import { computed, watch } from 'vue'
import { useRoute } from 'vue-router'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import KdTrendChart from '@/components/players/KdTrendChart.vue'
import RecapBody from '@/components/recap/RecapBody.vue'
import ShareButton from '@/components/recap/ShareButton.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { usePlayer } from '@/composables/useDirectory'
import { useReady } from '@/composables/useReady'
import { usePlayerRecap } from '@/composables/useRecap'
import { site } from '@/config/site'

const route = useRoute()
const param = (k: string) => computed(() => (typeof route.params[k] === 'string' ? (route.params[k] as string) : null))
const seasonId = param('seasonId')
const userId = param('userId')
const { player, extras, loading: playerLoading } = usePlayer(userId)
const { recap, loading, failed } = usePlayerRecap(seasonId, userId)
const ready = useReady(() => loading.value || playerLoading.value, () => `${seasonId.value}|${userId.value}`)
const title = computed(() => (player.value && recap.value ? `${player.value.name}: ${recap.value.season.name} recap` : 'Season recap'))
watch(title, (t) => (document.title = `${t} · ${site.shortName}`), { immediate: true })
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading the recap…" />
    <div v-else-if="!player || !recap" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState
        title="No recap here"
        :description="failed ? 'The recap couldn\'t load. Refresh the page to try again.' : 'This player has no stats in that season.'"
      >
        <UiButton v-if="player" :to="`/players/${player.id}`" variant="secondary">Player page</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <CardBackdrop :card="extras?.callingCard ?? null" wash="soft" whole class="texture-crack relative isolate overflow-hidden border-b border-line bg-surface">
        <div class="relative mx-auto flex max-w-7xl flex-col gap-4 px-4 py-8 sm:flex-row sm:items-end sm:px-6 sm:py-10">
          <UiAvatar :src="player.avatarUrl" :name="player.name" size="xl" decorative />
          <div class="min-w-0 flex-1">
            <p class="eyebrow-line text-accent">{{ recap.season.name }} recap{{ recap.running ? ' · so far' : '' }}</p>
            <h1 class="mt-2 truncate font-heading text-4xl leading-none sm:text-6xl">{{ player.name }}</h1>
            <p class="mt-2 text-muted">
              <template v-if="recap.team">
                <RouterLink :to="`/teams/${recap.team.id}`" class="link">{{ recap.team.name }}</RouterLink>
                <template v-if="recap.champion"> · <span class="font-semibold text-accent">Champions</span></template>
              </template>
              <template v-else>Played as a sub</template>
            </p>
          </div>
          <div class="flex shrink-0 flex-wrap gap-2">
            <ShareButton :title="`${player.name}: ${recap.season.name} recap`" />
            <UiButton :to="`/players/${player.id}`" variant="secondary" size="sm">Player page</UiButton>
          </div>
        </div>
      </CardBackdrop>

      <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
        <RecapBody :tiles="recap.tiles" :highlights="recap.highlights" />
        <section v-if="recap.weeks.length > 1" aria-labelledby="recap-trend" class="chamfer relative border border-line bg-surface p-4">
          <h2 id="recap-trend" class="font-heading text-lg leading-tight">K/D by week</h2>
          <KdTrendChart class="mt-2" :weeks="recap.weeks" />
        </section>
        <p class="text-xs text-muted">Regular season numbers from caster stats; playoff numbers are listed on their own.</p>
      </div>
    </template>
  </div>
</template>
