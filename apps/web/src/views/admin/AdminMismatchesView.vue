<script setup lang="ts">
import { weekLabel } from '@/lib/preseason'
import PageHeader from '@/components/layout/PageHeader.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import { useReady } from '@/composables/useReady'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useMismatchQueue } from '@/composables/useAdmin'

const { items, loading } = useMismatchQueue()
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the skeleton.
const ready = useReady(() => loading.value)
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Admin" title="Mismatch queue" description="Fields where the two captains' reports disagree, oldest first. Map mismatches hold up the result; player stats don't." />
    <div class="px-4 py-8 sm:px-6">
      <div v-if="!ready" role="status" aria-busy="true"><span class="sr-only">Loading…</span><UiPageSkeleton variant="list" :count="5" /></div>
      <UiEmptyState v-else-if="!items.length" title="Nothing to settle" description="Every report matches its opponent's." />
      <ul v-else class="flex flex-col gap-3">
        <li v-for="q in items" :key="q.match_id">
          <component
            :is="q.recused ? 'div' : 'RouterLink'"
            :to="q.recused ? undefined : `/admin/mismatches/${q.match_id}`"
            class="flex flex-wrap items-center gap-x-4 gap-y-2 chamfer relative border border-line bg-surface p-4"
            :class="q.recused ? 'opacity-60' : 'transition-colors hover:border-line-strong focus-visible:outline-2 focus-visible:outline-accent'"
          >
            <span class="min-w-0 flex-1">
              <span class="block font-heading text-lg">{{ q.home.tag }} vs {{ q.away.tag }}</span>
              <span class="text-xs text-muted">{{ weekLabel(q.week) }} · <LeagueTime :iso="q.scheduled_at" /></span>
            </span>
            <UiBadge v-if="q.map_fields" variant="loss">{{ q.map_fields }} map {{ q.map_fields === 1 ? 'field' : 'fields' }}</UiBadge>
            <UiBadge v-if="q.player_fields" variant="accent">{{ q.player_fields }} player {{ q.player_fields === 1 ? 'stat' : 'stats' }}</UiBadge>
            <RecusedNotice v-if="q.recused" />
            <span v-else class="text-sm font-semibold text-text">Settle <span aria-hidden="true">→</span></span>
          </component>
        </li>
      </ul>
    </div>
  </div>
</template>
