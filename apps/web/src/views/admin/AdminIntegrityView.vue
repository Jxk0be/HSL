<script setup lang="ts">
import { computed, ref, useId } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import IntegrityContact from '@/components/admin/IntegrityContact.vue'
import { useIntegrity, useIntegrityStatus, type IntegrityFlag, type IntegrityRestriction, type RankChange } from '@/composables/useIntegrity'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { filterHistory, historyOutcome, type HistoryFilter, directionLabel, kdOf, rankChangeText, rankLabel, restrictConsequences, winPctOf } from '@/lib/integrity'
import { useAuthStore } from '@/stores/auth'

/** Control center → Player Integrity (Integrity Director + Admins). */
const auth = useAuthStore()
const toast = useToast()
const { queue, history, rankChanges, loading, error, busy, markValid, restrict, lift, rankOk, rankRevert, checkNow } = useIntegrity()
const status = useIntegrityStatus(() => true)
const ready = useReady(() => loading.value || status.loading.value)
const id = useId()

const open = computed(() => queue.value?.open ?? [])
const restricted = computed(() => queue.value?.restricted ?? [])
const historyFilter = ref<HistoryFilter>('all')
const historySearch = ref('')
const historyFilters: { value: HistoryFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'valid', label: 'Valid' },
  { value: 'restricted', label: 'Restricted' },
  { value: 'lifted', label: 'Lifted' },
]
const historyCounts = computed(() => {
  const c: Record<HistoryFilter, number> = { all: history.value.length, valid: 0, restricted: 0, lifted: 0 }
  for (const h of history.value) c[historyOutcome(h)]++
  return c
})
const shownHistory = computed(() => filterHistory(history.value, historyFilter.value, historySearch.value))
const season = computed(() => queue.value?.season ?? null)

const name = (p: { activision_id: string | null; discord_username: string | null }) => p.activision_id ?? p.discord_username ?? 'Player'
const openRanks = computed(() => rankChanges.value.open)
const reviewedRanks = computed(() => rankChanges.value.reviewed)

async function onCheckNow() {
  const r = await checkNow()
  if (r.ok) toast.success(r.added ? `${r.added} new ${r.added === 1 ? 'player' : 'players'} to review.` : 'No new players to review.')
  else toast.error(r.message)
}

// One dialog for every action.
type Action =
  | { kind: 'valid'; flag: IntegrityFlag }
  | { kind: 'restrict'; flag: IntegrityFlag }
  | { kind: 'lift'; restriction: IntegrityRestriction }
  | { kind: 'rank-ok'; change: RankChange }
  | { kind: 'rank-revert'; change: RankChange }
const action = ref<Action | null>(null)
const dialogOpen = ref(false)
const text = ref('')
const divisionId = ref('')
const formError = ref<string | null>(null)

function start(a: Action) {
  action.value = a
  text.value = ''
  divisionId.value = ''
  formError.value = null
  dialogOpen.value = true
}

const dialogPlayer = computed(() => {
  const a = action.value
  if (!a) return null
  return a.kind === 'lift' ? a.restriction.player : a.kind === 'rank-ok' || a.kind === 'rank-revert' ? a.change.player : a.flag.player
})
/** The reason is required for restricting and for putting a rank back. */
const reasonRequired = computed(() => action.value?.kind === 'restrict' || action.value?.kind === 'rank-revert')
const dialogTitle = computed(() => {
  const a = action.value
  const who = dialogPlayer.value ? name(dialogPlayer.value) : ''
  if (!a) return ''
  switch (a.kind) {
    case 'valid':
      return `Player is valid: ${who}`
    case 'restrict':
      return `Restrict ${who} from the season?`
    case 'lift':
      return `Lift the restriction on ${who}?`
    case 'rank-ok':
      return `Rank checks out: ${who}`
    case 'rank-revert':
      return `Put ${who}'s old rank back?`
  }
  return ''
})
const divisionOptions = computed(() => {
  const a = action.value
  if (!a || a.kind !== 'lift') return []
  return [{ value: '', label: 'No placement (any team)' }, ...a.restriction.divisions.map((d) => ({ value: d.id, label: d.name }))]
})

async function submit() {
  const a = action.value
  if (!a) return
  formError.value = null
  if (reasonRequired.value && !text.value.trim()) {
    formError.value = 'Give a reason. Only Integrity Directors and Admins see it.'
    return
  }
  const r =
    a.kind === 'valid' ? await markValid(a.flag.id, text.value)
    : a.kind === 'restrict' ? await restrict(a.flag.id, text.value)
    : a.kind === 'rank-ok' ? await rankOk(a.change.id, text.value)
    : a.kind === 'rank-revert' ? await rankRevert(a.change.id, text.value)
    : await lift(a.restriction.id, divisionId.value || null, text.value)
  if (!r.ok) {
    formError.value = r.message
    return
  }
  dialogOpen.value = false
  const who = dialogPlayer.value ? name(dialogPlayer.value) : 'The player'
  toast.success(
    a.kind === 'valid' ? `${who} is cleared for this season.`
    : a.kind === 'restrict' ? `${who} is restricted and off their team.`
    : a.kind === 'rank-ok' ? `${who}'s rank change is checked.`
    : a.kind === 'rank-revert' ? `${who}'s rank is ${rankLabel(a.change.from_rank)} again.`
    : `${who} can join a team again.`,
  )
}
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Control center"
      title="Player Integrity"
      description="Rank drops players make on their profile, and players doing far better or far worse than the division they play in. Contact them, check their previous CoD rank or other accounts on a screen share, then clear them or act. Nothing here acts on its own."
    />
    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <p v-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
        <div v-else class="flex flex-col gap-8">
          <!-- Rank changes (every season and between seasons) -->
          <section id="rank-changes" :aria-labelledby="`${id}-ranks`" class="flex scroll-mt-24 flex-col gap-3">
            <h2 :id="`${id}-ranks`" class="eyebrow-line text-muted">Rank changes to check ({{ openRanks.length }})</h2>
            <p class="text-sm text-muted">
              Players who lowered the rank on their profile, or raised it by two steps or more. A one-step rise isn't listed. This runs all year, whatever the season.
            </p>
            <UiEmptyState v-if="!openRanks.length" title="No rank changes to check" description="New ones show up here and in #integrity on Discord." />
            <ul v-else class="grid grid-cols-1 gap-4 lg:grid-cols-2">
              <li
                v-for="c in openRanks"
                :key="c.id"
                class="chamfer relative flex flex-col gap-4 border border-line bg-surface p-4"
                :class="c.direction === 'drop' ? 'card-accent' : ''"
              >
                <div class="flex items-start gap-3">
                  <UiAvatar :src="c.player.avatar_url" :name="name(c.player)" size="md" decorative />
                  <div class="min-w-0 flex-1">
                    <p class="truncate font-heading text-xl">{{ name(c.player) }}</p>
                    <p class="text-sm text-muted">Changed <LeagueTime :iso="c.changed_at" /></p>
                  </div>
                  <UiBadge :variant="c.direction === 'drop' ? 'accent' : 'outline'">{{ c.direction === 'drop' ? 'Rank drop' : 'Big jump' }}</UiBadge>
                </div>
                <div>
                  <p class="font-heading text-2xl">
                    {{ rankLabel(c.from_rank) }} <span class="text-faint" aria-hidden="true">→</span><span class="sr-only">to</span> {{ rankLabel(c.to_rank) }}
                  </p>
                  <p class="text-sm text-muted">{{ rankChangeText(c) }}</p>
                  <p v-if="c.player.cod_rank !== c.to_rank" class="mt-1 text-sm text-text">They've changed it again since: {{ rankLabel(c.player.cod_rank) }} now.</p>
                  <p v-if="c.other_changes" class="mt-1 text-sm text-text">
                    {{ c.other_changes }} other rank {{ c.other_changes === 1 ? 'change' : 'changes' }} flagged for this player.
                  </p>
                </div>
                <IntegrityContact :player="c.player" hide-rank />
                <RecusedNotice v-if="c.player.recused" />
                <div v-else class="flex flex-wrap justify-end gap-2">
                  <UiButton size="sm" variant="secondary" :disabled="busy" @click="start({ kind: 'rank-ok', change: c })">Rank checks out</UiButton>
                  <UiButton v-if="c.player.cod_rank === c.to_rank" size="sm" variant="danger" :disabled="busy" @click="start({ kind: 'rank-revert', change: c })">
                    Put the old rank back
                  </UiButton>
                </div>
              </li>
            </ul>
            <details v-if="reviewedRanks.length" class="chamfer relative border border-line bg-surface">
              <summary class="cursor-pointer px-4 py-3 text-sm font-semibold">Checked rank changes ({{ reviewedRanks.length }})</summary>
              <ul class="flex flex-col divide-y divide-line border-t border-line">
                <li v-for="c in reviewedRanks" :key="c.id" class="flex flex-wrap items-start gap-3 px-4 py-3 text-sm">
                  <UiAvatar :src="c.player.avatar_url" :name="name(c.player)" size="sm" decorative />
                  <div class="min-w-48 flex-1">
                    <p class="font-medium">{{ name(c.player) }}<span v-if="c.player.discord_username && c.player.activision_id" class="text-muted"> · {{ c.player.discord_username }}</span></p>
                    <p class="text-xs text-muted">{{ rankChangeText(c) }} · changed <LeagueTime :iso="c.changed_at" /></p>
                    <p class="mt-1 text-xs text-muted">
                      {{ c.status === 'ok' ? 'Checked' : 'Old rank put back' }}<template v-if="c.reviewed_at"> <LeagueTime :iso="c.reviewed_at" /></template
                      ><template v-if="c.reviewed_by"> by {{ c.reviewed_by }}</template><template v-if="c.review_note">: <span class="text-text">“{{ c.review_note }}”</span></template>
                    </p>
                  </div>
                  <UiBadge :variant="c.status === 'ok' ? 'win' : 'loss'">{{ c.status === 'ok' ? 'Checks out' : 'Put back' }}</UiBadge>
                </li>
              </ul>
            </details>
          </section>

          <UiEmptyState
            v-if="!status.enabled.value"
            title="Stat flags: coming soon"
            :description="`Stat flags aren't running for ${status.season.value ?? 'this season'}: nobody is flagged for doing far better or worse than their division. They start with a later season. Rank changes above are checked all the same.`"
          />
          <template v-else>
          <div class="flex flex-wrap items-center justify-between gap-3">
            <p class="text-sm text-muted">
              <template v-if="season">
                Checking <span class="font-semibold text-text">{{ season.name }}</span> ({{ season.status === 'playoffs' ? 'playoffs' : 'regular season' }}) every hour, players with
                {{ queue?.min_maps }}+ counted maps.
              </template>
              <template v-else>No season is running. Players are only flagged during the regular season and playoffs.</template>
            </p>
            <UiButton v-if="season" size="sm" variant="secondary" :loading="busy" @click="onCheckNow">Check now</UiButton>
          </div>

          <!-- To review -->
          <section :aria-labelledby="`${id}-open`" class="flex flex-col gap-3">
            <h2 :id="`${id}-open`" class="eyebrow-line text-muted">To review ({{ open.length }})</h2>
            <UiEmptyState v-if="!open.length" title="Nobody to review" description="New flags show up here and in #integrity on Discord." />
            <ul v-else class="grid grid-cols-1 gap-4 lg:grid-cols-2">
              <li v-for="f in open" :key="f.id" class="chamfer card-accent relative flex flex-col gap-4 border border-line bg-surface p-4">
                <div class="flex items-start gap-3">
                  <UiAvatar :src="f.player.avatar_url" :name="name(f.player)" size="md" decorative />
                  <div class="min-w-0 flex-1">
                    <p class="truncate font-heading text-xl">{{ name(f.player) }}</p>
                    <p class="text-sm text-muted">
                      <LeagueTime :iso="f.flagged_at" /> ·
                      <span :class="f.direction === 'high' ? 'text-text' : 'text-muted'">{{ directionLabel(f.direction, f.division) }}</span>
                    </p>
                  </div>
                  <UiBadge :variant="f.direction === 'high' ? 'accent' : 'outline'">{{ f.direction === 'high' ? 'Above' : 'Below' }}</UiBadge>
                </div>

                <dl class="grid grid-cols-2 gap-x-4 gap-y-2 text-sm sm:grid-cols-4">
                  <div><dt class="eyebrow text-faint">Maps</dt><dd class="tnum font-semibold">{{ f.now?.maps ?? f.maps }}</dd></div>
                  <div><dt class="eyebrow text-faint">K/D</dt><dd class="tnum font-semibold">{{ kdOf(f.now?.kills ?? f.kills, f.now?.deaths ?? f.deaths) }}</dd></div>
                  <div><dt class="eyebrow text-faint">Map win</dt><dd class="tnum font-semibold">{{ winPctOf(f.now?.map_wins ?? f.map_wins, f.now?.maps ?? f.maps) }}</dd></div>
                  <div><dt class="eyebrow text-faint">Score</dt><dd class="tnum font-semibold">{{ Math.round(f.now?.score ?? f.score) }}<span class="text-faint"> / 100</span></dd></div>
                </dl>
                <p class="text-xs text-muted">
                  When flagged: K/D percentile {{ Math.round(f.kd_pct) }}, map win % percentile {{ Math.round(f.win_pct_pct) }}, among {{ f.pool_size }} players
                  <template v-if="f.division"> in {{ f.division }}</template>.
                </p>

                <IntegrityContact :player="f.player" />

                <RecusedNotice v-if="f.player.recused" />
                <div v-else class="flex flex-wrap justify-end gap-2">
                  <UiButton size="sm" variant="secondary" :disabled="busy" @click="start({ kind: 'valid', flag: f })">Player is valid</UiButton>
                  <UiButton size="sm" variant="danger" :disabled="busy" @click="start({ kind: 'restrict', flag: f })">Temporarily restrict from season</UiButton>
                </div>
              </li>
            </ul>
          </section>

          <!-- Restricted -->
          <section :aria-labelledby="`${id}-restricted`" class="flex flex-col gap-3">
            <h2 :id="`${id}-restricted`" class="eyebrow-line text-muted">Restricted ({{ restricted.length }})</h2>
            <p class="text-sm text-muted">Admins lift a restriction here with <span class="text-text">Lift restriction</span>, optionally placing the player in a division.</p>
            <p v-if="!restricted.length" class="text-sm text-muted">Nobody is restricted.</p>
            <ul v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
              <li v-for="x in restricted" :key="x.id" class="flex flex-wrap items-start gap-3 px-4 py-3 text-sm">
                <UiAvatar :src="x.player.avatar_url" :name="name(x.player)" size="sm" decorative />
                <div class="min-w-48 flex-1">
                  <p class="font-medium">{{ name(x.player) }}<span v-if="x.player.discord_username" class="text-muted"> · {{ x.player.discord_username }}</span></p>
                  <p class="text-xs text-muted">
                    {{ x.season }}<template v-if="x.team"> · taken off {{ x.team.name }}</template> · <LeagueTime :iso="x.created_at" /><template v-if="x.created_by"> by {{ x.created_by }}</template>
                  </p>
                  <p class="mt-1 text-muted">“{{ x.reason }}”</p>
                </div>
                <UiButton v-if="auth.isOwner" size="sm" variant="secondary" :disabled="busy" @click="start({ kind: 'lift', restriction: x })">Lift restriction</UiButton>
                <span v-else class="text-xs text-muted">An Admin lifts it.</span>
              </li>
            </ul>
          </section>

          <!-- History: every reviewed flag, all seasons -->
          <section :aria-labelledby="`${id}-history`" class="flex flex-col gap-3">
            <h2 :id="`${id}-history`" class="eyebrow-line text-muted">History ({{ history.length }})</h2>
            <p class="text-sm text-muted">Every player who was flagged and reviewed, in every season, with who decided and why.</p>
            <div class="flex flex-wrap items-end gap-3">
              <div class="flex flex-wrap gap-2" role="group" aria-label="Show">
                <button
                  v-for="o in historyFilters"
                  :key="o.value"
                  type="button"
                  class="chamfer chamfer-sm ring-focus relative border px-3 py-1.5 text-sm"
                  :class="historyFilter === o.value ? 'border-text bg-surface-2 text-text' : 'border-line text-muted hover:border-line-strong'"
                  :aria-pressed="historyFilter === o.value"
                  @click="historyFilter = o.value"
                >
                  {{ o.label }} <span class="tnum text-faint">{{ historyCounts[o.value] }}</span>
                </button>
              </div>
              <div class="min-w-56 flex-1 sm:max-w-xs">
                <UiInput v-model="historySearch" label="Search" hide-label placeholder="Search name, Activision ID, team or season" autocomplete="off" />
              </div>
            </div>
            <p v-if="!history.length" class="text-sm text-muted">Nobody has been reviewed yet.</p>
            <p v-else-if="!shownHistory.length" class="text-sm text-muted">No reviews match.</p>
            <ul v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
              <li v-for="h in shownHistory" :key="h.id" class="flex flex-wrap items-start gap-3 px-4 py-3 text-sm">
                <UiAvatar :src="h.player.avatar_url" :name="name(h.player)" size="sm" decorative />
                <div class="min-w-48 flex-1">
                  <p class="font-medium">
                    {{ name(h.player) }}<span v-if="h.player.discord_username && h.player.activision_id" class="text-muted"> · {{ h.player.discord_username }}</span>
                  </p>
                  <p class="text-xs text-muted">
                    {{ h.season }} · {{ directionLabel(h.direction, h.division) }}<template v-if="h.team"> · {{ h.team.name }}</template> ·
                    flagged <LeagueTime :iso="h.flagged_at" /> with {{ h.maps }} maps, K/D {{ kdOf(h.kills, h.deaths) }}, map win {{ winPctOf(h.map_wins, h.maps) }}, score {{ Math.round(h.score) }}
                  </p>
                  <p class="mt-1 text-xs text-muted">
                    {{ h.status === 'valid' ? 'Cleared' : 'Restricted' }}<template v-if="h.reviewed_at"> <LeagueTime :iso="h.reviewed_at" /></template><template v-if="h.reviewed_by"> by {{ h.reviewed_by }}</template><template v-if="h.review_note">: <span class="text-text">“{{ h.review_note }}”</span></template>
                  </p>
                  <p v-if="h.lifted_at" class="text-xs text-muted">
                    Lifted <LeagueTime :iso="h.lifted_at" /><template v-if="h.lifted_by"> by {{ h.lifted_by }}</template><template v-if="h.placed_division"> · placed in {{ h.placed_division }}</template><template v-if="h.lift_note">: “{{ h.lift_note }}”</template>
                  </p>
                </div>
                <UiBadge :variant="historyOutcome(h) === 'valid' ? 'win' : historyOutcome(h) === 'lifted' ? 'outline' : 'loss'">
                  {{ historyOutcome(h) === 'valid' ? 'Valid' : historyOutcome(h) === 'lifted' ? 'Lifted' : 'Restricted' }}
                </UiBadge>
              </li>
            </ul>
          </section>

          <aside class="text-xs text-muted">
            How flags work: each rostered player with enough maps is compared with the other players of their team's division this season (65% K/D
            percentile, 35% map win % percentile, from caster stats). A score of 90 or more is "far above" (95 in the top or only division, since the
            league is for Gold to Crimson); 10 or less is "far below", only when a lower division exists. A player is flagged once per season.
          </aside>
          </template>
        </div>
      </UiLoadGate>
    </div>

    <UiModal v-model="dialogOpen" :title="dialogTitle" :variant="action?.kind === 'restrict' ? 'drawer' : 'center'">
      <form v-if="action" class="flex flex-col gap-4" @submit.prevent="submit">
        <template v-if="action.kind === 'valid'">
          <p class="text-sm text-muted">Nothing happens to the player. They leave this list and won't be flagged again this season.</p>
        </template>
        <template v-else-if="action.kind === 'restrict'">
          <ul class="flex list-disc flex-col gap-1.5 pl-5 text-sm text-muted">
            <li v-for="line in restrictConsequences(action.flag.player)" :key="line">{{ line }}</li>
          </ul>
        </template>
        <template v-else-if="action.kind === 'rank-ok'">
          <p class="text-sm text-muted">
            {{ rankChangeText(action.change) }}. Nothing changes for the player; this change leaves the list. A later change is flagged again.
          </p>
        </template>
        <template v-else-if="action.kind === 'rank-revert'">
          <ul class="flex list-disc flex-col gap-1.5 pl-5 text-sm text-muted">
            <li>Their profile rank goes back to {{ rankLabel(action.change.from_rank) }} (from {{ rankLabel(action.change.to_rank) }}).</li>
            <li>If a season is in signups, the rank recorded for it follows.</li>
            <li>The player isn't messaged: tell them yourself. If they change it again, it's flagged again.</li>
            <li>The public audit log shows the change but not your reason.</li>
          </ul>
        </template>
        <template v-else>
          <p class="text-sm text-muted">
            They can join a team again. Pick a division to place them in: for the rest of {{ action.restriction.season ?? 'that season' }} they can only join or be invited to a
            team in that division.
          </p>
          <UiSelect v-model="divisionId" label="Place in division" :options="divisionOptions" />
        </template>

        <div class="flex flex-col gap-1.5">
          <label :for="`${id}-text`" class="eyebrow text-muted">
            {{ reasonRequired ? 'Reason' : 'Note (optional)' }}
            <span v-if="reasonRequired" class="text-text" aria-hidden="true">*</span>
          </label>
          <textarea
            :id="`${id}-text`"
            v-model="text"
            rows="3"
            maxlength="500"
            :required="reasonRequired"
            :placeholder="
              action.kind === 'restrict' ? 'e.g. Showed an Iridescent peak from last season on screen share'
              : action.kind === 'rank-revert' ? 'e.g. Screen share showed Crimson 3 this season'
              : action.kind === 'rank-ok' ? 'e.g. Showed the new placement on screen share'
              : 'e.g. Showed a Crimson peak on screen share'
            "
            class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
          />
          <p class="text-xs text-muted">Only Integrity Directors and Admins see this.</p>
        </div>

        <p v-if="formError" role="alert" class="text-sm text-loss">{{ formError }}</p>
        <PublicLogNotice />
        <div class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="dialogOpen = false">Cancel</UiButton>
          <UiButton type="submit" :loading="busy" :variant="reasonRequired ? 'danger' : 'primary'">
            {{
              action.kind === 'valid' ? 'Player is valid'
              : action.kind === 'restrict' ? 'Restrict from season'
              : action.kind === 'rank-ok' ? 'Rank checks out'
              : action.kind === 'rank-revert' ? 'Put the old rank back'
              : 'Lift restriction'
            }}
          </UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
