<script setup lang="ts">
import { computed, ref } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiInput from '@/components/ui/UiInput.vue'
import TeamBanner from '@/components/team/TeamBanner.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import type { AdminTeam, Division } from '@/composables/useSeasonAdmin'
import { rangeLabel, teamPlacement } from '@/lib/divisionRanks'
import { RANK_LABELS } from '@/lib/validation/profile'
import { useRecusal } from '@/composables/useAdmin'
import AnalysisTierBadge from '@/components/admin/analysis/AnalysisTierBadge.vue'
import { usePlayerAnalysis } from '@/composables/useAnalysis'

const props = defineProps<{ pending: AdminTeam[]; divisions: Division[]; busy: boolean }>()
const emit = defineEmits<{ review: [teamId: string, approve: boolean, note: string | null, divisionId?: string | null] }>()

/**
 * Divisions (Season 2 on, only with 2+): what the captain asked for, where the roster's highest rank belongs,
 * and warnings per player. Advice only; the reviewer picks the division on Approve.
 */
const withDivisions = computed(() => props.divisions.length >= 2)
const divisionName = (id: string | null) => props.divisions.find((d) => d.id === id)?.name ?? null
const placements = computed(() => new Map(props.pending.map((t) => [t.id, teamPlacement(props.divisions, t.divisionId, t.members)])))
const choice = ref<Record<string, string>>({})
const chosen = (t: AdminTeam) => choice.value[t.id] ?? t.divisionId ?? placements.value.get(t.id)?.suggested?.id ?? ''
const divisionOptions = computed(() => [
  { value: '', label: 'Pick a division' },
  ...props.divisions.map((d) => ({ value: d.id, label: `${d.name} (${rangeLabel(d)})` })),
])
function approve(t: AdminTeam) {
  if (withDivisions.value) emit('review', t.id, true, null, chosen(t) || null)
  else emit('review', t.id, true, null)
}

/** Staff never review their own team (rule 13.3; Admins are exempt); the database refuses it too. */
const { isRecused } = useRecusal()
const denying = ref<AdminTeam | null>(null)
const open = ref(false)
const note = ref('')

function askDeny(t: AdminTeam) {
  denying.value = t
  note.value = ''
  open.value = true
}
function deny() {
  if (!denying.value) return
  emit('review', denying.value.id, false, note.value.trim() || null)
  open.value = false
}
/**
 * Suggested skill tiers from all-time league stats (Control center → Player Analysis), so reviewers
 * see each player's level. Advice only; players with no counted map show "No league stats".
 */
const { assessments, rows: statRows, loading: tiersLoading } = usePlayerAnalysis(null)
const statsFor = (userId: string) => statRows.value.find((r) => r.player_key === userId)

/** Rule 3.5: a team needs 4 players before it can be approved (the database enforces it too). */
const MIN_PLAYERS = 4
const created = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
</script>

<template>
  <div>
    <UiEmptyState v-if="pending.length === 0" title="No teams waiting" description="New teams show up here. Admins are pinged in #admin-only once a team has 4 players." />
    <ul v-else class="flex flex-col gap-3">
      <li v-for="t in pending" :key="t.id" class="overflow-hidden chamfer relative border border-line bg-surface">
        <!-- Branding first, so admins see the banner and logo they're approving. -->
        <div v-if="t.bannerUrl" class="relative h-28 bg-surface-2 sm:h-36">
          <TeamBanner :src="t.bannerUrl" :alt="`${t.name} banner`" lazy class="size-full" />
        </div>
        <div class="flex flex-wrap items-center gap-4 p-4">
        <span class="shrink-0"><TeamLogo :tag="t.tag" :name="t.name" :logo-url="t.logoUrl" size="lg" decorative /></span>
        <div class="min-w-0 flex-1">
          <RouterLink :to="`/teams/${t.id}`" class="font-medium link-hover">{{ t.name }}</RouterLink>
          <p class="mt-0.5 flex flex-wrap items-center gap-2 text-xs text-muted">
            <UiBadge variant="outline">{{ t.tag }}</UiBadge>
            Captain {{ t.captainName }} · <span class="tnum">{{ t.rosterSize }}</span> {{ t.rosterSize === 1 ? 'player' : 'players' }} · registered {{ created(t.createdAt) }}
            <UiBadge :variant="t.rosterSize >= MIN_PLAYERS ? 'win' : 'neutral'">
              {{ t.rosterSize >= MIN_PLAYERS ? 'Ready to review' : `Building roster (${t.rosterSize}/${MIN_PLAYERS})` }}
            </UiBadge>
            <span v-if="!t.logoUrl || !t.bannerUrl" class="text-faint">
              {{ !t.logoUrl && !t.bannerUrl ? 'No logo or banner yet' : !t.logoUrl ? 'No logo yet' : 'No banner yet' }}
            </span>
          </p>
        </div>
        <RecusedNotice v-if="isRecused(t.id)" />
        <div v-else class="flex gap-2">
          <UiButton size="sm" variant="danger" :disabled="busy" @click="askDeny(t)">Deny<span class="sr-only"> {{ t.name }}</span></UiButton>
          <UiButton
            size="sm"
            :disabled="busy || t.rosterSize < MIN_PLAYERS || (withDivisions && !chosen(t))"
            :title="t.rosterSize < MIN_PLAYERS ? `Needs ${MIN_PLAYERS} players to be approved` : withDivisions && !chosen(t) ? 'Pick a division first' : undefined"
            @click="approve(t)"
          >
            Approve<span class="sr-only"> {{ t.name }}</span>
          </UiButton>
        </div>
        </div>
        <div v-if="withDivisions" class="grid grid-cols-1 gap-3 border-t border-line px-4 py-3 sm:grid-cols-[1fr_16rem] sm:items-start">
          <div class="min-w-0 text-sm">
            <p class="text-muted">
              Asked for <span class="text-text">{{ divisionName(t.requestedDivisionId) ?? 'no division' }}</span>
              · roster suggests <span class="text-text">{{ placements.get(t.id)?.suggested?.name ?? 'nothing yet' }}</span>
            </p>
            <ul v-if="placements.get(t.id)?.warnings.length" class="card-accent mt-2 flex flex-col gap-1 border border-line bg-surface-2 px-3 py-2" :aria-label="`Division warnings for ${t.name}`">
              <li v-for="w in placements.get(t.id)!.warnings" :key="w" class="text-text">{{ w }}</li>
            </ul>
          </div>
          <UiSelect
            v-if="!isRecused(t.id)"
            :model-value="chosen(t)"
            :label="`Division for ${t.name}`"
            :options="divisionOptions"
            :disabled="busy"
            @update:model-value="(v: string) => (choice[t.id] = v)"
          />
        </div>
        <div v-if="t.members.length" class="border-t border-line px-4 py-3">
          <p class="eyebrow text-faint">Roster · suggested tiers (all-time stats, advice only)</p>
          <ul class="mt-2 divide-y divide-line">
            <li v-for="m in t.members" :key="m.userId" class="flex flex-wrap items-center gap-x-3 gap-y-1 py-1.5 text-sm">
              <span class="min-w-0 flex-1 truncate">
                <RouterLink
                  v-if="statsFor(m.userId)"
                  :to="`/admin/analysis/${encodeURIComponent(m.userId)}`"
                  class="font-medium link-hover"
                >{{ m.name }}</RouterLink>
                <span v-else class="font-medium">{{ m.name }}</span>
                <span class="text-xs text-muted"> · {{ m.role === 'manager' ? (m.isCaptain ? 'Captain · Manager' : 'Manager') : m.isCaptain ? 'Captain' : m.role === 'sub' ? 'Sub' : 'Starter' }}</span>
                <span v-if="withDivisions" class="text-xs text-muted"> · {{ m.rank ? RANK_LABELS[m.rank] : 'No rank' }}</span>
              </span>
              <span v-if="tiersLoading" class="text-faint" aria-hidden="true">…</span>
              <template v-else-if="statsFor(m.userId)">
                <span class="tnum text-xs text-muted">
                  {{ statsFor(m.userId)!.maps }} maps · {{ (statsFor(m.userId)!.kills / Math.max(statsFor(m.userId)!.deaths, 1)).toFixed(2) }} K/D
                </span>
                <span :title="assessments.get(m.userId)?.suggestion">
                  <AnalysisTierBadge :assessment="assessments.get(m.userId)" />
                </span>
              </template>
              <span v-else class="text-xs text-faint">No league stats</span>
            </li>
          </ul>
        </div>
      </li>
    </ul>

    <UiModal v-model="open" :title="`Deny ${denying?.name ?? 'team'}?`" description="The team is removed from the season. The note is shown to the captain." size="sm">
      <UiInput v-model="note" label="Note to the captain" placeholder="Reason (optional)" />
      <template #footer>
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="busy" @click="deny">Deny team</UiButton>
      </template>
    </UiModal>
  </div>
</template>
