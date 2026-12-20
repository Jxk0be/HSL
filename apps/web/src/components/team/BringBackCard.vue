<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import DivisionPicker from '@/components/team/DivisionPicker.vue'
import { divisionForRank, type RankedDivision } from '@/lib/divisionRanks'
import { defaultPicks, type ReturningTeam } from '@/lib/returningTeam'
import { memberRoleLabel, validateTag, validateTeamName } from '@/lib/teams'
import type { CodRank } from '@/lib/validation/profile'

/** Signups: bring last season's team back, with invites to whoever is ticked. Emits the choices; the parent saves. */
const props = defineProps<{
  team: ReturningTeam
  divisions: RankedDivision[]
  rank: CodRank | null | undefined
  busy?: boolean
  serverError?: string | null
}>()
const emit = defineEmits<{
  submit: [value: { name: string; tag: string; divisionId: string | null; asManager: boolean; invites: string[] }]
}>()

const name = ref('')
const tag = ref('')
const asManager = ref(false)
const picks = ref(new Set<string>())
watch(
  () => props.team,
  (t) => {
    name.value = t.name
    tag.value = t.tag
    asManager.value = t.was_manager
    picks.value = new Set(defaultPicks(t))
  },
  { immediate: true },
)
function pick(id: string, on: boolean) {
  const next = new Set(picks.value)
  if (on) next.add(id)
  else next.delete(id)
  picks.value = next
}

const needsDivision = computed(() => props.divisions.length >= 2)
const pickedDivision = ref<string | null>(null)
const division = computed({
  get: () => pickedDivision.value ?? (asManager.value ? null : (divisionForRank(props.divisions, props.rank)?.id ?? null)),
  set: (v: string | null) => (pickedDivision.value = v),
})

const touched = ref(false)
// Last season's own tag is always fine, even if the rules for new tags have changed since.
const errors = computed(() => ({
  name: validateTeamName(name.value),
  tag: tag.value.trim() === props.team.tag ? null : validateTag(tag.value),
  division: needsDivision.value && !division.value ? 'Pick the division your team wants to play in.' : null,
}))
function submit() {
  touched.value = true
  if (errors.value.name || errors.value.tag || errors.value.division) return
  emit('submit', {
    name: name.value.trim(),
    tag: tag.value.trim(),
    divisionId: needsDivision.value ? division.value : null,
    asManager: asManager.value,
    invites: [...picks.value],
  })
}

const details = (p: ReturningTeam['players'][number]) =>
  [p.is_captain ? 'Captain' : p.is_co_captain ? 'Co-captain' : null, memberRoleLabel(p.role)].filter(Boolean).join(' · ')
const invitable = computed(() => props.team.players.filter((p) => !p.problem).length)
</script>

<template>
  <UiCard accent="red" :eyebrow="`Your team from ${team.from_season}`" :title="`Bring back ${team.name}`">
    <div class="flex items-center gap-4">
      <TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logo_url" size="lg" decorative />
      <p v-if="team.wait_until" class="text-sm text-muted">
        {{ team.captain ?? 'Your captain' }} was captain last season and can bring the team back first. If they haven't by
        <LeagueTime :iso="team.wait_until" />, you can.
      </p>
      <p v-else class="text-sm text-muted">
        Keep the name, tag, logo and banner, and invite the players you want back. You'll be the captain. The record starts at
        0–0, and {{ team.from_season }} stays in the history.
      </p>
    </div>

    <form v-if="!team.wait_until" class="mt-6 flex flex-col gap-6" novalidate @submit.prevent="submit">
      <div class="grid grid-cols-1 gap-5 sm:grid-cols-[1fr_8rem]">
        <UiInput v-model="name" label="Team name" required :error="touched ? (errors.name ?? undefined) : undefined" />
        <UiInput v-model="tag" label="Tag" required :error="touched ? (errors.tag ?? undefined) : undefined" />
      </div>

      <DivisionPicker v-if="needsDivision" v-model="division" :divisions="divisions" :rank="rank" :managing="asManager" />

      <fieldset v-if="team.players.length">
        <legend class="text-sm font-semibold text-text">Invite back</legend>
        <p class="mt-1 text-xs text-muted">
          {{ invitable ? 'They join when they accept, within 7 days. You can invite anyone else afterwards.' : 'Nobody from last season can be invited right now.' }}
        </p>
        <ul class="chamfer relative mt-3 divide-y divide-line border border-line bg-surface">
          <li v-for="p in team.players" :key="p.id" class="flex items-center gap-3 px-4 py-3">
            <UiAvatar :src="p.avatar_url" :name="p.name" size="sm" decorative class="shrink-0" :class="p.problem ? 'opacity-60' : ''" />
            <UiCheckbox
              class="min-w-0 flex-1 [overflow-wrap:anywhere]"
              :model-value="picks.has(p.id)"
              :label="p.name"
              :description="p.problem ?? (p.needs_profile ? `${details(p)} · has to finish their profile before accepting` : details(p))"
              :disabled="Boolean(p.problem)"
              @update:model-value="(v: boolean | undefined) => pick(p.id, Boolean(v))"
            />
          </li>
        </ul>
      </fieldset>

      <UiCheckbox
        v-model="asManager"
        label="Manage this team instead of playing"
        description="You'll be the captain and the team's manager, not a player, so you don't use a roster spot."
      />

      <p v-if="serverError || (touched && errors.division)" role="alert" class="border border-loss/40 bg-loss-soft px-4 py-3 text-sm text-loss">
        {{ serverError ?? errors.division }}
      </p>
      <div>
        <UiButton type="submit" variant="accent" :loading="busy">
          {{ picks.size ? `Bring back and invite ${picks.size}` : 'Bring the team back' }}
        </UiButton>
      </div>
    </form>
  </UiCard>
</template>
