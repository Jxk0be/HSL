<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { useAwardsAdmin, useAwardSeasons, useSeasonAwards, type AwardOption } from '@/composables/useAwards'
import { useReady } from '@/composables/useReady'
import { useLeaderboardSeasons } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { AWARDS, awardGroups, factLine, voteText, type AwardGroup, type AwardNominee } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'
import { useAuthStore } from '@/stores/auth'

/** Control center → Season awards: Admins draw up the nominees, open voting and break ties; Staff can fix the nominees. */
const auth = useAuthStore()
const toast = useToast()
const admin = useAwardsAdmin()
const { busy } = admin
const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()
const { seasons: awardSeasons, loading: awardsLoading, reload: reloadSeasons } = useAwardSeasons()
const seasonId = ref('')
// The newest one with awards, else the newest season.
watch([seasons, awardSeasons], () => (seasonId.value ||= awardSeasons.value[0]?.season_id ?? seasons.value[0]?.id ?? ''), { immediate: true })
const { page, loading, failed, reload } = useSeasonAwards(() => seasonId.value || null)
const ready = useReady(() => seasonsLoading.value || awardsLoading.value || (!!seasonId.value && loading.value))
const seasonOptions = computed(() => seasons.value.map((s) => ({ value: s.id, label: s.name })))

const editable = computed(() => Boolean(page.value && page.value.status !== 'closed'))
const groups = computed(() => (page.value ? awardGroups(page.value) : []))
const removed = computed(() => (page.value?.nominees ?? []).filter((n) => n.removed_reason))
const missing = computed(() => AWARDS.filter((a) => !groups.value.some((g) => g.category === a.key)))
const groupName = (g: AwardGroup) => [g.label, g.divisionName].filter(Boolean).join(' · ')

async function finish(r: { ok: true } | { ok: false; message: string }, message: string): Promise<boolean> {
  if (!r.ok) {
    toast.error(r.message)
    return false
  }
  toast.success(message)
  await Promise.all([reload(), reloadSeasons()])
  return true
}

const confirming = ref<'prepare' | 'open' | null>(null)
const confirmOpen = computed({ get: () => confirming.value !== null, set: (v) => !v && (confirming.value = null) })
async function confirm() {
  const ok =
    confirming.value === 'open'
      ? await finish(await admin.open(seasonId.value), 'Voting is open for 5 days.')
      : await finish(await admin.prepare(seasonId.value), 'Nominees drawn up. Check them, then open voting.')
  if (ok) confirming.value = null
}

// One dialog for the three actions that need a public reason.
type Task = { kind: 'add'; group: Pick<AwardGroup, 'category' | 'label'> } | { kind: 'remove'; nominee: AwardNominee } | { kind: 'tie'; group: AwardGroup }
const task = ref<Task | null>(null)
const taskOpen = computed({ get: () => task.value !== null, set: (v) => !v && (task.value = null) })
const reason = ref('')
const pickedKey = ref('')
const tieIds = ref<string[]>([])
const options = ref<AwardOption[] | null>([])
const loadingOptions = ref(false)
const optionItems = computed(() =>
  (options.value ?? []).map((o) => ({ value: o.player_key, label: [shortGamertag(o.name), o.team_tag && `[${o.team_tag}]`, o.division_name].filter(Boolean).join(' · ') })),
)
async function start(t: Task) {
  task.value = t
  reason.value = ''
  pickedKey.value = ''
  tieIds.value = []
  if (t.kind !== 'add') return
  loadingOptions.value = true
  options.value = await admin.options(seasonId.value, t.group.category)
  loadingOptions.value = false
}
const tied = computed(() => (task.value?.kind === 'tie' ? task.value.group.nominees.filter((n) => n.result === 'tied') : []))
const tieSpots = computed(() => (task.value?.kind === 'tie' ? task.value.group.spots - task.value.group.nominees.filter((n) => n.result === 'winner').length : 0))
const title = computed(() => {
  const t = task.value
  if (!t) return ''
  return t.kind === 'add' ? `Add a nominee: ${t.group.label}` : t.kind === 'remove' ? `Remove ${shortGamertag(t.nominee.name)}?` : `Break the tie: ${groupName(t.group)}`
})
const canSubmit = computed(() => {
  const k = task.value?.kind
  return Boolean(reason.value.trim()) && (k === 'remove' || (k === 'add' && pickedKey.value) || (k === 'tie' && tieIds.value.length === tieSpots.value))
})
async function submit() {
  const t = task.value
  if (!t || !canSubmit.value) return
  const r =
    t.kind === 'add' ? await admin.add(seasonId.value, t.group.category, pickedKey.value, reason.value)
    : t.kind === 'remove' ? await admin.remove(t.nominee.id, reason.value)
    : await admin.breakTie(tieIds.value, reason.value)
  if (await finish(r, { add: 'Nominee added.', remove: 'Nominee removed.', tie: 'Tie decided.' }[t.kind])) task.value = null
}
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Admin" title="Season awards" description="Draw up the nominees after the final, check them, then open voting. It closes by itself after 5 days.">
      <template v-if="seasonOptions.length > 1" #actions>
        <div class="w-48"><UiSelect v-model="seasonId" label="Season" hide-label :options="seasonOptions" /></div>
      </template>
    </PageHeader>
    <div class="flex flex-col gap-6 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="failed" title="The awards didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState
        v-else-if="!page"
        title="No awards for this season yet"
        :description="auth.isOwner ? 'Once the final is settled, draw up the nominees from the season\'s stats. Nobody else sees them until you open voting.' : 'An Admin draws up the nominees once the final is settled.'"
      >
        <UiButton v-if="auth.isOwner && seasonId" variant="accent" :loading="busy" @click="confirming = 'prepare'">Draw up the nominees</UiButton>
      </UiEmptyState>

      <template v-else>
        <div class="chamfer relative flex flex-wrap items-center justify-between gap-4 border border-line bg-surface p-4" :class="page.status === 'draft' ? 'card-accent' : ''">
          <div class="min-w-0 text-sm">
            <p class="flex items-center gap-2 font-semibold">
              <UiBadge :variant="page.status === 'open' ? 'live' : 'neutral'">{{ { draft: 'Not open yet', open: 'Voting open', closed: 'Closed' }[page.status] }}</UiBadge>
              <span v-if="page.status !== 'draft'"><span class="tnum">{{ page.ballots }}</span> {{ page.ballots === 1 ? 'ballot' : 'ballots' }}</span>
            </p>
            <p class="mt-1.5 text-muted">
              <template v-if="page.status === 'draft'">Only Admins and Staff see this list. Check it before voting opens.</template>
              <template v-else-if="page.status === 'open'">Closes <LeagueTime :iso="page.closes_at!" />. <template v-if="auth.isOwner">Only Admins can see <RouterLink :to="`/awards?season=${page.season_id}#admin`" class="link">the votes so far</RouterLink>.</template><template v-else>Only Admins can see the counts until then.</template></template>
              <template v-else>Closed <LeagueTime :iso="page.closes_at!" />. <RouterLink :to="`/awards?season=${page.season_id}`" class="link">See the results page</RouterLink></template>
            </p>
          </div>
          <div v-if="page.status === 'draft' && auth.isOwner" class="flex flex-wrap gap-2">
            <UiButton variant="secondary" :disabled="busy" @click="confirming = 'prepare'">Draw up again</UiButton>
            <UiButton variant="accent" :disabled="busy" @click="confirming = 'open'">Open voting</UiButton>
          </div>
        </div>

        <div class="grid grid-cols-1 items-start gap-4 xl:grid-cols-2">
          <section v-for="g in groups" :key="g.key" class="chamfer relative border border-line bg-surface" :aria-label="groupName(g)">
            <header class="flex flex-wrap items-center justify-between gap-3 border-b border-line px-4 py-3">
              <h2 class="font-heading text-xl">{{ groupName(g) }} <span class="tnum text-sm text-muted">{{ g.nominees.length }}</span></h2>
              <UiButton v-if="editable" size="sm" variant="secondary" @click="start({ kind: 'add', group: g })">Add<span class="sr-only"> a nominee for {{ groupName(g) }}</span></UiButton>
              <UiButton v-else-if="auth.isOwner && g.nominees.some((n) => n.result === 'tied')" size="sm" variant="accent" @click="start({ kind: 'tie', group: g })">Break the tie</UiButton>
            </header>
            <ul class="max-h-96 divide-y divide-line overflow-y-auto">
              <li v-for="n in g.nominees" :key="n.id" class="flex items-center gap-3 px-4 py-2 text-sm">
                <span class="min-w-0 flex-1">
                  <span class="block truncate font-semibold">{{ shortGamertag(n.name) }}<span v-if="n.team" class="font-normal text-muted"> [{{ n.team.tag }}]</span></span>
                  <span class="block truncate text-xs text-muted">{{ factLine(n) }}</span>
                </span>
                <UiBadge v-if="n.result === 'winner'" variant="win">Winner</UiBadge>
                <UiBadge v-else-if="n.result === 'tied'" variant="accent">Tied</UiBadge>
                <span v-if="n.votes !== null" class="tnum text-muted">{{ voteText(n.votes) }}</span>
                <UiButton v-if="editable" size="sm" variant="ghost" @click="start({ kind: 'remove', nominee: n })">Remove<span class="sr-only"> {{ n.name }}</span></UiButton>
              </li>
            </ul>
          </section>
        </div>
        <p v-if="editable && missing.length" class="flex flex-wrap items-center gap-2 text-sm text-muted">
          Nobody is up for:
          <UiButton v-for="a in missing" :key="a.key" size="sm" variant="secondary" @click="start({ kind: 'add', group: { category: a.key, label: a.label } })">Add to {{ a.label }}</UiButton>
        </p>

        <section v-if="removed.length" aria-labelledby="aw-removed">
          <h2 id="aw-removed" class="eyebrow-line mb-3 text-muted">Removed</h2>
          <ul class="chamfer relative divide-y divide-line border border-line bg-surface text-sm">
            <li v-for="n in removed" :key="n.id" class="px-4 py-2.5">
              <span class="font-semibold">{{ shortGamertag(n.name) }}</span>
              <span class="text-muted"> · {{ AWARDS.find((a) => a.key === n.category)?.label }} · {{ n.removed_reason }}</span>
            </li>
          </ul>
        </section>
      </template>
    </div>

    <UiModal v-model="confirmOpen" :title="confirming === 'open' ? 'Open voting?' : 'Draw up the nominees?'" size="sm">
      <p class="text-sm text-muted">
        <template v-if="confirming === 'open'">Everyone who played a map this season can vote for 5 days, and the bot posts it in #announcements. This can't be undone or restarted.</template>
        <template v-else>The list comes from the season's stats, rosters and casts as they are now. Finish entering stats first. Drawing it up again undoes any changes made by hand.</template>
      </p>
      <PublicLogNotice class="mt-4" />
      <template #footer>
        <UiButton variant="ghost" @click="confirmOpen = false">Cancel</UiButton>
        <UiButton :variant="confirming === 'open' ? 'accent' : 'primary'" :loading="busy" @click="confirm">{{ confirming === 'open' ? 'Open voting' : 'Draw up nominees' }}</UiButton>
      </template>
    </UiModal>

    <UiModal v-model="taskOpen" :title="title">
      <form id="award-task" class="flex flex-col gap-4" @submit.prevent="submit">
        <template v-if="task?.kind === 'add'">
          <p v-if="options === null" class="text-sm text-loss">The list didn't load. Close this and try again.</p>
          <p v-else-if="!loadingOptions && !optionItems.length" class="text-sm text-muted">Everyone who can be nominated already is.</p>
          <UiSelect v-else v-model="pickedKey" label="Player" :options="optionItems" :placeholder="loadingOptions ? 'Loading…' : 'Choose a player'" :disabled="loadingOptions" required />
        </template>
        <p v-else-if="task?.kind === 'remove'" class="text-sm text-muted">
          <template v-if="page?.status === 'open'">Votes for them are dropped, and those voters can pick someone else.</template>
          <template v-else>They won't be on the ballot. You can add them again later.</template>
        </p>
        <fieldset v-else-if="task?.kind === 'tie'" class="flex flex-col gap-2">
          <legend class="mb-2 text-sm text-muted">Pick {{ tieSpots === 1 ? 'the winner' : `the ${tieSpots} winners` }}.</legend>
          <label v-for="n in tied" :key="n.id" class="flex min-h-11 cursor-pointer items-center gap-3 border px-3 text-sm" :class="tieIds.includes(n.id) ? 'border-text bg-surface-2' : 'border-line'">
            <input v-model="tieIds" type="checkbox" :value="n.id" :disabled="!tieIds.includes(n.id) && tieIds.length >= tieSpots" class="size-4 accent-[var(--color-text)]" />
            <span class="min-w-0 flex-1 truncate font-semibold">{{ shortGamertag(n.name) }}</span>
            <span class="text-xs text-muted">{{ factLine(n) }}</span>
          </label>
        </fieldset>
        <UiInput v-model="reason" label="Reason" placeholder="Shown in the public audit log" required />
        <PublicLogNotice />
      </form>
      <template #footer>
        <UiButton variant="ghost" @click="taskOpen = false">Cancel</UiButton>
        <UiButton type="submit" form="award-task" :variant="task?.kind === 'remove' ? 'danger' : 'primary'" :loading="busy" :disabled="!canSubmit">
          {{ task?.kind === 'add' ? 'Add nominee' : task?.kind === 'remove' ? 'Remove nominee' : 'Decide the tie' }}
        </UiButton>
      </template>
    </UiModal>
  </div>
</template>
