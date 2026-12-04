<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import { useReady } from '@/composables/useReady'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiPagination from '@/components/ui/UiPagination.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import { useAuditLog } from '@/composables/useStats'
import { roleLabel, STAFF_ROLE_ORDER } from '@/lib/roles'

const log = useAuditLog()
const { rows, page, total, table, actor, role, loading } = log
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the skeleton.
const ready = useReady(() => loading.value)

const tableOptions = [
  { value: '', label: 'Everything' },
  { value: 'matches', label: 'Matches' },
  { value: 'match_maps', label: 'Map results' },
  { value: 'caster_stat_sheets', label: 'Stats' },
  { value: 'stat_mismatches', label: 'Mismatch decisions' },
  { value: 'roster_requests', label: 'Roster requests' },
  { value: 'teams', label: 'Teams' },
  { value: 'team_members', label: 'Rosters' },
  { value: 'penalties', label: 'Penalties' },
  { value: 'disputes', label: 'Disputes' },
  { value: 'staff_roles', label: 'Staff roles' },
  { value: 'seasons', label: 'Seasons' },
]

// Filter by role: Admin, Staff, Caster (labels over the stored roles) or the bot.
const roleOptions = [
  { value: '', label: 'Everyone' },
  ...STAFF_ROLE_ORDER.map((r) => ({ value: r, label: roleLabel(r) })),
  { value: 'system', label: roleLabel('system') },
]
const when = (iso: string | null) =>
  iso ? new Date(iso).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' }) : ''
</script>

<template>
  <div>
    <PageHeader
      eyebrow="Transparency"
      title="Audit Log"
      description="Every action taken by league staff or the league bot, in public. Private details are never shown."
    />
    <div class="mx-auto flex max-w-5xl flex-col gap-6 px-4 py-10 sm:px-6">
      <div class="flex flex-wrap gap-3">
        <div class="w-full sm:w-56"><UiSelect v-model="table" label="Show" :options="tableOptions" /></div>
        <div class="w-full sm:w-44"><UiSelect v-model="role" label="Role" :options="roleOptions" /></div>
        <div class="w-full sm:w-56"><UiInput v-model="actor" label="By" placeholder="Name, or bot" autocomplete="off" /></div>
      </div>
      <div v-if="!ready" role="status" aria-busy="true"><span class="sr-only">Loading…</span><UiPageSkeleton variant="list" :count="10" /></div>
      <UiEmptyState v-else-if="rows.length === 0" title="Nothing logged yet" description="Staff actions appear here as they happen." />
      <ol v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
        <li v-for="r in rows" :key="r.id ?? 0" class="flex flex-col gap-1 px-4 py-3 sm:flex-row sm:items-start sm:gap-4">
          <time :datetime="r.created_at ?? undefined" class="tnum shrink-0 text-xs text-muted sm:w-40 sm:pt-0.5">{{ when(r.created_at) }}</time>
          <p class="min-w-0 flex-1 text-sm break-words">{{ r.summary }}</p>
          <UiBadge :variant="r.actor_role === 'system' ? 'neutral' : 'accent'" class="self-start">{{ roleLabel(r.actor_role) }}</UiBadge>
        </li>
      </ol>
      <UiPagination v-model="page" :pages="log.pages()" :total="total" label="Audit log pages" />
    </div>
  </div>
</template>
