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
import TeamApplicationPanel from '@/components/admin/TeamApplicationPanel.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import TeamPaymentStatus from '@/components/admin/TeamPaymentStatus.vue'
import { useTeamPayments } from '@/composables/useTeamPayments'
import { useApplicationReviews, useApprovedApplication } from '@/composables/useTeamApplication'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import type { ApplicationReview } from '@/lib/teamApplication'

const props = defineProps<{
  pending: AdminTeam[]
  /** Approved teams, listed below with whether they've paid and their application. */
  approved: AdminTeam[]
  divisions: Division[]
  busy: boolean
  seasonId: string
  /** The season's teams need a submitted application before they can be approved (Season 2 on). */
  applicationsRequired: boolean
}>()
const emit = defineEmits<{ review: [teamId: string, approve: boolean, note: string | null, divisionId?: string | null]; changed: [] }>()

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

// Applications (Season 2 on): the answers under each team, and approving waits for them.
const auth = useAuthStore()
const toast = useToast()
const applications = useApplicationReviews(() => (props.applicationsRequired ? props.seasonId : null))
const reviewFor = (id: string): ApplicationReview | undefined => applications.reviews.value.get(id)
const APPLICATION_BADGE = {
  none: { label: 'No application yet', variant: 'neutral' },
  draft: { label: 'Writing the application', variant: 'neutral' },
  changes: { label: 'Asked for more', variant: 'neutral' },
  submitted: { label: 'Ready to review', variant: 'win' },
} as const
const badgeFor = (t: AdminTeam) => APPLICATION_BADGE[reviewFor(t.id)?.status ?? 'none']

// Entry fee: the database refuses to approve a team that isn't marked as paid.
const fees = useTeamPayments(() => props.seasonId)
const isPaid = (t: AdminTeam) => fees.payments.value.has(t.id)
const unpaidApproved = computed(() => props.approved.filter((t) => !isPaid(t)).length)
const payTeam = ref<AdminTeam | null>(null)
const payOpen = ref(false)
const payNote = ref('')
function editPayment(t: AdminTeam) {
  payTeam.value = t
  payNote.value = fees.payments.value.get(t.id)?.note ?? ''
  payOpen.value = true
}
async function savePayment(paid: boolean) {
  const t = payTeam.value
  if (!t) return
  const wasPaid = isPaid(t)
  const r = await fees.setPaid(t.id, paid, payNote.value)
  if (!r.ok) return toast.error(r.message)
  payOpen.value = false
  toast.success(!paid ? `${t.name} is marked as not paid.` : wasPaid ? 'Comment saved.' : `${t.name} is marked as paid.`)
}

// An approved team's application and rank proof stay readable.
const approvedApplication = useApprovedApplication()
const viewing = ref<AdminTeam | null>(null)
const viewOpen = ref(false)
function viewApplication(t: AdminTeam) {
  viewing.value = t
  viewOpen.value = true
  void approvedApplication.load(t.id)
}

const hasApplication = (t: AdminTeam) => !props.applicationsRequired || reviewFor(t.id)?.status === 'submitted'
const isReady = (t: AdminTeam) => t.rosterSize >= MIN_PLAYERS && hasApplication(t) && isPaid(t)
const approveHint = (t: AdminTeam) =>
  t.rosterSize < MIN_PLAYERS
    ? `Needs ${MIN_PLAYERS} players to be approved`
    : !hasApplication(t)
      ? 'Needs a submitted application'
      : !isPaid(t)
        ? 'Mark the team as paid first'
        : withDivisions.value && !chosen(t)
          ? 'Pick a division first'
          : undefined

/** Ask for more (a private note) or approve without an application (Admins, a public reason). */
const asking = ref<{ team: AdminTeam; kind: 'more' | 'skip' } | null>(null)
const askOpen = ref(false)
const askText = ref('')
function ask(team: AdminTeam, kind: 'more' | 'skip') {
  asking.value = { team, kind }
  askText.value = ''
  askOpen.value = true
}
async function sendAsk() {
  if (!asking.value) return
  const { team, kind } = asking.value
  const text = askText.value.trim()
  const r =
    kind === 'more'
      ? await applications.askForMore(team.id, text)
      : await applications.approveWithout(team.id, withDivisions.value ? chosen(team) || null : null, text)
  if (!r.ok) return toast.error(r.message)
  askOpen.value = false
  toast.success(kind === 'more' ? 'Sent back. They get a notification and a DM.' : 'Team approved. Its Discord role and channel are being created.')
  if (kind === 'skip') emit('changed')
}

/** Rule 3.5: a team needs 4 players before it can be approved (the database enforces it too). */
const MIN_PLAYERS = 4
const created = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
</script>

<template>
  <div>
    <p v-if="fees.failed.value" role="alert" class="mb-3 text-sm text-loss">
      The payments didn't load, so teams can't be approved. <button type="button" class="link" @click="fees.reload()">Try again</button>
    </p>
    <UiEmptyState v-if="pending.length === 0" title="No teams waiting" :description="applicationsRequired ? 'New teams show up here. Staff are pinged in Discord when a team sends its application.' : 'New teams show up here. Staff are pinged in #admin-only once a team has 4 players.'" />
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
            <UiBadge v-if="t.rosterSize < MIN_PLAYERS" variant="neutral">Building roster ({{ t.rosterSize }}/{{ MIN_PLAYERS }})</UiBadge>
            <UiBadge v-else-if="!applicationsRequired" variant="win">Ready to review</UiBadge>
            <UiBadge v-else-if="!applications.loading.value && !applications.failed.value" :variant="badgeFor(t).variant">{{ badgeFor(t).label }}</UiBadge>
            <span v-if="!t.logoUrl || !t.bannerUrl" class="text-faint">
              {{ !t.logoUrl && !t.bannerUrl ? 'No logo or banner yet' : !t.logoUrl ? 'No logo yet' : 'No banner yet' }}
            </span>
          </p>
        </div>
        <RecusedNotice v-if="isRecused(t.id)" />
        <div v-else class="flex flex-wrap gap-2">
          <UiButton size="sm" variant="danger" :disabled="busy" @click="askDeny(t)">Deny<span class="sr-only"> {{ t.name }}</span></UiButton>
          <UiButton v-if="applicationsRequired && reviewFor(t.id)?.status === 'submitted'" size="sm" variant="secondary" :disabled="busy" @click="ask(t, 'more')">
            Ask for more<span class="sr-only"> from {{ t.name }}</span>
          </UiButton>
          <UiButton
            v-if="applicationsRequired && auth.isOwner && t.rosterSize >= MIN_PLAYERS && !applications.loading.value && reviewFor(t.id)?.status !== 'submitted'"
            size="sm"
            variant="ghost"
            :disabled="busy || !isPaid(t) || (withDivisions && !chosen(t))"
            :title="isPaid(t) ? undefined : 'Mark the team as paid first'"
            @click="ask(t, 'skip')"
          >
            Approve without it<span class="sr-only">: {{ t.name }}</span>
          </UiButton>
          <UiButton
            size="sm"
            :disabled="busy || !isReady(t) || (withDivisions && !chosen(t))"
            :title="approveHint(t)"
            @click="approve(t)"
          >
            Approve<span class="sr-only"> {{ t.name }}</span>
          </UiButton>
        </div>
        </div>
        <div v-if="!fees.loading.value && !fees.failed.value" class="border-t border-line px-4 py-3">
          <p class="eyebrow mb-2 text-faint">Entry fee · needed before approval</p>
          <TeamPaymentStatus :team-name="t.name" :payment="fees.payments.value.get(t.id)" :can-edit="!isRecused(t.id)" :disabled="fees.busy.value" @edit="editPayment(t)" />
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
        <div v-if="applicationsRequired && t.rosterSize >= MIN_PLAYERS && !isRecused(t.id)" class="border-t border-line px-4 py-4">
          <p class="eyebrow mb-2 text-faint">Application · private to Staff</p>
          <p v-if="applications.failed.value" role="alert" class="text-sm text-loss">
            The applications didn't load. <button type="button" class="link" @click="applications.reload()">Try again</button>
          </p>
          <p v-else-if="applications.loading.value && !reviewFor(t.id)" class="text-sm text-muted">Loading…</p>
          <TeamApplicationPanel v-else-if="reviewFor(t.id)" :review="reviewFor(t.id)!" :proof-urls="applications.proofUrls.value" />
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

    <section v-if="approved.length" class="mt-8" aria-labelledby="approved-fees">
      <h2 id="approved-fees" class="eyebrow-line text-muted">Approved teams · entry fee{{ applicationsRequired ? ' and application' : '' }}</h2>
      <p v-if="unpaidApproved && !fees.loading.value && !fees.failed.value" class="mt-2 text-sm text-muted">
        <span class="tnum">{{ unpaidApproved }}</span> {{ unpaidApproved === 1 ? "approved team isn't" : "approved teams aren't" }} marked as paid.
      </p>
      <ul class="chamfer relative mt-3 divide-y divide-line border border-line bg-surface">
        <li v-for="t in approved" :key="t.id" class="grid grid-cols-1 gap-2 px-4 py-3 sm:grid-cols-[14rem_1fr_auto] sm:items-center sm:gap-4">
          <RouterLink :to="`/teams/${t.id}`" class="truncate font-medium link-hover">{{ t.name }}</RouterLink>
          <div class="min-w-0">
            <TeamPaymentStatus v-if="!fees.loading.value && !fees.failed.value" :team-name="t.name" :payment="fees.payments.value.get(t.id)" :can-edit="!isRecused(t.id)" :disabled="fees.busy.value" @edit="editPayment(t)" />
          </div>
          <UiButton v-if="applicationsRequired && !isRecused(t.id)" size="sm" variant="secondary" class="justify-self-start" @click="viewApplication(t)">
            View application<span class="sr-only"> of {{ t.name }}</span>
          </UiButton>
        </li>
      </ul>
    </section>

    <UiModal v-model="viewOpen" :title="`${viewing?.name ?? 'Team'}'s application`" description="Private to Staff who aren't on the team." size="lg" variant="drawer">
      <p v-if="approvedApplication.loading.value" role="status" class="text-sm text-muted">Loading…</p>
      <p v-else-if="approvedApplication.error.value" role="alert" class="text-sm text-loss">
        {{ approvedApplication.error.value }} <button v-if="viewing" type="button" class="link" @click="approvedApplication.load(viewing.id)">Try again</button>
      </p>
      <TeamApplicationPanel v-else-if="approvedApplication.review.value" :review="approvedApplication.review.value" :proof-urls="approvedApplication.proofUrls.value" approved />
    </UiModal>

    <UiModal
      v-model="payOpen"
      :title="payTeam && isPaid(payTeam) ? `${payTeam.name}'s payment` : `Mark ${payTeam?.name ?? 'the team'} as paid?`"
      :description="payTeam && isPaid(payTeam) ? 'The date stays when you change the comment. Marking the team as not paid removes both.' : `Saved with today's date.`"
      size="sm"
    >
      <div class="flex flex-col gap-3">
        <label for="pay-note" class="eyebrow text-muted">Comment (optional, only Staff see it)</label>
        <textarea
          id="pay-note"
          v-model="payNote"
          rows="3"
          maxlength="500"
          placeholder="Who paid, and how"
          class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm leading-6 text-text hover:border-muted focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
        />
        <PublicLogNotice />
      </div>
      <template #footer>
        <UiButton v-if="payTeam && isPaid(payTeam)" variant="danger" :disabled="fees.busy.value" @click="savePayment(false)">Not paid</UiButton>
        <UiButton v-else variant="ghost" @click="payOpen = false">Cancel</UiButton>
        <UiButton :loading="fees.busy.value" @click="savePayment(true)">{{ payTeam && isPaid(payTeam) ? 'Save comment' : 'Mark as paid' }}</UiButton>
      </template>
    </UiModal>

    <UiModal v-model="open" :title="`Deny ${denying?.name ?? 'team'}?`" description="The team is removed from the season. The note is shown to the captain." size="sm">
      <p v-if="denying && isPaid(denying)" class="card-accent mb-4 border border-line bg-surface-2 px-3 py-2 text-sm">
        This team has paid, so its entry fee has to be refunded (rule 1.5).
        <template v-if="fees.payments.value.get(denying.id)?.note"> Payment comment: {{ fees.payments.value.get(denying.id)?.note }}</template>
      </p>
      <UiInput v-model="note" label="Note to the captain" placeholder="Reason (optional)" />
      <template #footer>
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="busy" @click="deny">Deny team</UiButton>
      </template>
    </UiModal>

    <UiModal
      v-model="askOpen"
      :title="asking?.kind === 'skip' ? `Approve ${asking.team.name} without an application?` : `Ask ${asking?.team.name ?? 'the team'} for more`"
      :description="asking?.kind === 'skip' ? undefined : 'The application opens again for whoever wrote it, with your note. Only they and Staff see it.'"
      size="sm"
    >
      <div class="flex flex-col gap-3">
        <label for="ask-text" class="eyebrow text-muted">{{ asking?.kind === 'skip' ? 'Reason' : "What's missing" }}</label>
        <textarea
          id="ask-text"
          v-model="askText"
          rows="4"
          maxlength="500"
          class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm leading-6 text-text hover:border-muted focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
        />
        <PublicLogNotice v-if="asking?.kind === 'skip'" />
      </div>
      <template #footer>
        <UiButton variant="ghost" @click="askOpen = false">Cancel</UiButton>
        <UiButton :loading="applications.busy.value" :disabled="askText.trim().length < 3" @click="sendAsk">
          {{ asking?.kind === 'skip' ? 'Approve team' : 'Send it back' }}
        </UiButton>
      </template>
    </UiModal>
  </div>
</template>
