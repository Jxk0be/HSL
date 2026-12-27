<script setup lang="ts">
import { computed } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import TournamentTile from '@/components/tournaments/TournamentTile.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import { useTournamentList } from '@/composables/useTournaments'
import { splitTournaments } from '@/lib/tournaments'

/** /tournaments: what you can enter, what's being played, and past winners. Drafts are only in the Control center. */
const { list, loading, failed, reload } = useTournamentList()
const ready = useReady(() => loading.value)
const groups = computed(() => splitTournaments(list.value.filter((t) => t.status !== 'draft')))
</script>

<template>
  <div>
    <PageHeader art="formation" eyebrow="Play" title="Tournaments" description="One-off brackets apart from the season. Enter your league team or bring a new one." />
    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed && !list.length" title="The tournaments didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <template v-else>
        <ul v-if="groups.current.length" class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li v-for="t in groups.current" :key="t.id"><TournamentTile :tournament="t" :to="`/tournaments/${t.id}`" /></li>
        </ul>
        <UiEmptyState v-else title="No tournament coming up" description="New ones show up here as soon as Staff open registration." />
        <section v-if="groups.past.length" aria-labelledby="t-past">
          <h2 id="t-past" class="eyebrow-line mb-3 text-muted">Past tournaments</h2>
          <ul class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
            <li v-for="t in groups.past" :key="t.id"><TournamentTile :tournament="t" :to="`/tournaments/${t.id}`" /></li>
          </ul>
        </section>
      </template>
    </div>
  </div>
</template>
