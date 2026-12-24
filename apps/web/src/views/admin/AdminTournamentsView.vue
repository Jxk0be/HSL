<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRouter } from 'vue-router'
import TournamentForm from '@/components/admin/tournaments/TournamentForm.vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import TournamentTile from '@/components/tournaments/TournamentTile.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import { useTournamentList } from '@/composables/useTournaments'
import { splitTournaments } from '@/lib/tournaments'

/** Control center → Tournaments: every tournament, drafts included, and New tournament. */
const router = useRouter()
const { list, loading, failed, reload } = useTournamentList()
const ready = useReady(() => loading.value)
const groups = computed(() => {
  const { current, past } = splitTournaments(list.value)
  return [{ title: 'Current', items: current }, { title: 'Past', items: past }].filter((g) => g.items.length)
})
const creating = ref(false)
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Admin" title="Tournaments" description="Set one up, open registration, then make the bracket and settle the scores.">
      <template #actions><UiButton variant="accent" @click="creating = true">New tournament</UiButton></template>
    </PageHeader>
    <div class="flex flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed && !list.length" title="The tournaments didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState v-else-if="!groups.length" title="No tournaments yet" description="A new one starts as a draft that only Staff can see." />
      <template v-else>
        <section v-for="g in groups" :key="g.title" :aria-label="g.title">
          <h2 class="eyebrow-line mb-3 text-muted">{{ g.title }}</h2>
          <ul class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3">
            <li v-for="t in g.items" :key="t.id"><TournamentTile :tournament="t" :to="`/admin/tournaments/${t.id}`" /></li>
          </ul>
        </section>
      </template>
    </div>
    <TournamentForm v-model="creating" @saved="(id) => router.push(`/admin/tournaments/${id}`)" />
  </div>
</template>
