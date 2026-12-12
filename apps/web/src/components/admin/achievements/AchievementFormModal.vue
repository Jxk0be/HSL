<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, useId, watch } from 'vue'
import { watchDebounced } from '@vueuse/core'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import AchievementMedal from '@/components/achievements/AchievementMedal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { ACHIEVEMENT_ICONS } from '@/config/achievementIcons'
import { previewGoal, type AchievementAdmin, type AchievementGoal, type AdminAchievement } from '@/composables/useAchievementAdmin'
import { useToast } from '@/composables/useToast'
import { GOALS, formatTarget, goalLine, goalOf, parseTarget, suggestDescription } from '@/lib/achievementGoals'
import { RARITIES, RARITY_LABELS, type Rarity } from '@/lib/achievements'
import { ACCEPTED_IMAGE_TYPES } from '@/lib/image'

/** Create (achievement null) or edit an achievement, with a live medal and a count of who already meets the goal. */
const props = defineProps<{ admin: AchievementAdmin; achievement: AdminAchievement | null }>()
const open = defineModel<boolean>({ default: false })
const toast = useToast()
const uid = useId()
const { modes, seasons, busy, xpFor } = props.admin

const DESC_MAX = 200
const form = reactive({ name: '', description: '', metric: 'kills_in_map', target: '', modeId: '', seasonId: '', rarity: 'common' as Rarity, icon: 'medal' })
const tried = ref(false)
const saveError = ref('')

const locked = computed(() => !!props.achievement?.holderIds.length)
const shape = computed(() => goalOf(form.metric))
const modeName = computed(() => (shape.value.mode && modes.value.find((m) => m.id === form.modeId)?.name) || null)
const seasonName = computed(() => (shape.value.season && seasons.value.find((s) => s.id === form.seasonId)?.name) || null)
const target = computed(() => (form.metric === 'manual' ? { value: 1 } : parseTarget(form.metric, form.target)))
/** The goal as it would be saved, or null while the target isn't a usable number. */
const goal = computed<AchievementGoal | null>(() =>
  'value' in target.value
    ? {
        metric: form.metric,
        target: target.value.value,
        modeId: (shape.value.mode && form.modeId) || null,
        seasonId: (shape.value.season && form.seasonId) || null,
      }
    : null,
)
const goalKey = (g: AchievementGoal) => [g.metric, g.target, g.modeId, g.seasonId].join('|')

const goalOptions = GOALS.map((g) => ({ value: g.metric as string, label: g.label }))
const modeOptions = computed(() => [
  { value: '', label: 'Any mode' },
  ...modes.value.filter((m) => m.active || m.id === form.modeId).map((m) => ({ value: m.id, label: m.name })),
])
const seasonOptions = computed(() => [{ value: '', label: 'Any season' }, ...seasons.value.map((s) => ({ value: s.id, label: s.name }))])
const rarityOptions = computed(() => RARITIES.map((r) => ({ value: r, label: `${RARITY_LABELS[r]} (+${xpFor.value(r).toLocaleString('en-US')} XP)` })))
const targetLabel = computed(() => (form.metric === 'eights_peak_elo' ? 'Elo to reach' : form.metric === 'kd_in_map' ? 'K/D to reach' : 'How many'))

// ---- Challenge text: follows the goal until someone writes their own -------------------------
const suggestion = computed(() =>
  goal.value ? suggestDescription(goal.value.metric, goal.value.target, modeName.value, seasonName.value) : '',
)
watch(suggestion, (now, before) => {
  if (locked.value || !open.value) return
  if (!form.description.trim() || form.description === before) form.description = now
})

// ---- Who already meets the goal (the database counts) ----------------------------------------
const count = ref<{ state: 'none' | 'counting' | 'failed' } | { state: 'done'; players: number }>({ state: 'none' })
let asked = 0
/** Nothing to count for by-hand ones, or an edit that leaves the goal alone. */
const toCount = computed(() => {
  if (!open.value || locked.value || !goal.value || form.metric === 'manual') return null
  const key = goalKey(goal.value)
  const a = props.achievement
  return a && goalKey(a) === key ? null : key
})
watch(toCount, (key) => {
  asked++
  count.value = { state: key ? 'counting' : 'none' }
})
watchDebounced(
  toCount,
  async (key) => {
    if (!key || !goal.value) return
    const mine = asked
    const players = await previewGoal(goal.value)
    if (mine === asked) count.value = players === null ? { state: 'failed' } : { state: 'done', players }
  },
  { debounce: 500 },
)
const countLine = computed(() => {
  const c = count.value
  if (c.state === 'counting') return 'Counting who already meets this goal…'
  if (c.state === 'failed') return "Couldn't count who already meets this goal. You can still save it."
  if (c.state !== 'done') return ''
  if (!c.players) return 'Nobody meets this goal yet.'
  const who = c.players === 1 ? '1 player already meets this goal' : `${c.players.toLocaleString('en-US')} players already meet this goal`
  const xp = `+${xpFor.value(form.rarity).toLocaleString('en-US')} XP${c.players === 1 ? '' : ' each'}`
  return props.achievement && !props.achievement.active
    ? `${who}. It's retired, so nobody unlocks it until you bring it back.`
    : `${who} and will unlock it within 2 minutes of saving (${xp}).`
})

// ---- Picture ----------------------------------------------------------------------------------
const picked = ref<{ file: File; url: string } | null>(null)
const removeImage = ref(false)
const shownImage = computed(() => picked.value?.url ?? (removeImage.value ? null : (props.achievement?.imageUrl ?? null)))
function clearPicked() {
  if (picked.value) URL.revokeObjectURL(picked.value.url)
  picked.value = null
}
function pick(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file) return
  if (!ACCEPTED_IMAGE_TYPES.includes(file.type)) return void toast.error('Use a PNG, JPG or WebP image.')
  if (file.size > 20 * 1024 * 1024) return void toast.error('That file is over 20 MB. Export a smaller one.')
  const url = URL.createObjectURL(file)
  const img = new Image()
  img.onload = () => {
    clearPicked()
    picked.value = { file, url }
    removeImage.value = false
  }
  img.onerror = () => {
    URL.revokeObjectURL(url)
    toast.error('Could not read that image.')
  }
  img.src = url
}
function useDrawn() {
  clearPicked()
  removeImage.value = true
}
onBeforeUnmount(clearPicked)

// ---- Open and save ----------------------------------------------------------------------------
watch(open, (now) => {
  clearPicked()
  if (!now) return
  const a = props.achievement
  Object.assign(form, {
    name: a?.name ?? '',
    metric: a?.metric ?? 'kills_in_map',
    target: a && a.metric !== 'manual' ? formatTarget(a.metric, a.target) : '',
    modeId: a?.modeId ?? '',
    seasonId: a?.seasonId ?? '',
    rarity: a?.rarity ?? 'common',
    icon: a?.icon ?? 'medal',
    description: a?.description ?? '',
  })
  tried.value = false
  saveError.value = ''
  removeImage.value = false
})

const problems = computed(() => {
  const name = form.name.trim().length
  const description = form.description.trim().length
  return {
    name: name < 2 || name > 40 ? 'Use 2 to 40 characters.' : '',
    description: description < 2 ? 'Say what players have to do.' : '',
    target: 'problem' in target.value ? target.value.problem : '',
  }
})

async function save() {
  tried.value = true
  saveError.value = ''
  if (Object.values(problems.value).some(Boolean) || !goal.value) return
  const name = form.name.trim()
  const r = await props.admin.save(
    {
      name,
      description: form.description,
      rarity: form.rarity,
      icon: form.icon,
      goal: locked.value ? undefined : goal.value,
      image: picked.value?.file ?? (removeImage.value && props.achievement?.imageUrl ? 'remove' : undefined),
    },
    props.achievement,
  )
  if (!r.ok) return void (saveError.value = r.message)
  toast.success(props.achievement ? `${name} saved.` : form.metric === 'manual' ? `${name} is ready to give out.` : `${name} is live.`)
  open.value = false
}
const iconLabel = (key: string) => key[0]!.toUpperCase() + key.slice(1)
</script>

<template>
  <UiModal v-model="open" :title="achievement ? `Edit ${achievement.name}` : 'New achievement'" size="lg">
    <form :id="`${uid}-form`" class="flex flex-col gap-5" novalidate @submit.prevent="save">
      <!-- How players see it: unlocked, and still locked -->
      <div class="texture-crack chamfer relative flex items-center gap-4 border border-line bg-bg p-4">
        <AchievementMedal :rarity="form.rarity" :icon="form.icon" :image-url="shownImage" :size="104" />
        <div class="min-w-0 flex-1">
          <p class="eyebrow text-muted">{{ RARITY_LABELS[form.rarity] }} · <span class="tnum">+{{ xpFor(form.rarity).toLocaleString('en-US') }}</span> XP</p>
          <p class="font-heading text-2xl leading-tight break-words">{{ form.name.trim() || 'Name' }}</p>
          <p class="text-sm break-words text-muted">{{ form.description.trim() || 'The challenge' }}</p>
        </div>
        <div class="hidden flex-col items-center gap-1 sm:flex">
          <AchievementMedal :rarity="form.rarity" :icon="form.icon" :image-url="shownImage" :size="56" locked />
          <span class="text-xs text-muted">Locked</span>
        </div>
      </div>

      <UiInput v-model="form.name" label="Name" required placeholder="e.g. Hill Holder" :error="tried ? problems.name : ''" />

      <div v-if="locked" class="flex flex-col gap-1.5">
        <p class="eyebrow text-muted">Goal</p>
        <p class="border border-line bg-surface-2 px-3 py-2.5 text-sm">{{ goalLine(form.metric, achievement!.target, modeName, seasonName) }}</p>
        <p class="text-xs text-muted">
          The goal can't change because
          {{ achievement!.holderIds.length === 1 ? '1 player already has' : `${achievement!.holderIds.length} players already have` }} it. To change the goal,
          retire this one and make a new one.
        </p>
      </div>
      <fieldset v-else class="flex flex-col gap-4">
        <legend class="sr-only">Goal</legend>
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-[1fr_10rem]">
          <UiSelect v-model="form.metric" label="Goal" :options="goalOptions" />
          <UiInput
            v-if="form.metric !== 'manual'"
            v-model="form.target"
            :label="targetLabel"
            required
            :placeholder="form.metric === 'kd_in_map' ? '2.0' : form.metric === 'eights_peak_elo' ? '1,200' : '30'"
            :error="tried || form.target ? problems.target : ''"
          />
        </div>
        <p v-if="form.metric === 'manual'" class="text-sm text-muted">
          Nobody unlocks this on their own. After saving, use Actions → Give to a player.
        </p>
        <div v-if="shape.mode || shape.season" class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <UiSelect v-if="shape.mode" v-model="form.modeId" label="Mode" :options="modeOptions" />
          <UiSelect v-if="shape.season" v-model="form.seasonId" label="Season" :options="seasonOptions" />
        </div>
        <p role="status" class="text-sm" :class="countLine ? 'border border-line bg-surface-2 px-3 py-2.5' : 'sr-only'">{{ countLine }}</p>
      </fieldset>

      <div class="flex flex-col gap-1.5">
        <label :for="`${uid}-desc`" class="eyebrow text-muted">Challenge<span class="text-text" aria-hidden="true"> *</span></label>
        <textarea
          :id="`${uid}-desc`"
          v-model="form.description"
          rows="2"
          :maxlength="DESC_MAX"
          required
          :aria-invalid="tried && problems.description ? true : undefined"
          :aria-describedby="`${uid}-desc-note`"
          class="w-full border bg-surface-2 px-3 py-2 text-sm text-text placeholder:text-faint focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
          :class="tried && problems.description ? 'border-loss' : 'border-line-strong'"
          placeholder="What players have to do"
        />
        <div class="flex items-baseline justify-between gap-3 text-xs">
          <p :id="`${uid}-desc-note`" :class="tried && problems.description ? 'text-loss' : 'text-muted'">
            <template v-if="tried && problems.description">{{ problems.description }}</template>
            <template v-else-if="!locked && suggestion && form.description !== suggestion">
              Suggested: <button type="button" class="link text-left" @click="form.description = suggestion">{{ suggestion }}</button>
            </template>
            <template v-else>Players read this to know what to do.</template>
          </p>
          <span class="tnum shrink-0 text-muted">{{ form.description.length }}/{{ DESC_MAX }}</span>
        </div>
      </div>

      <UiSelect v-model="form.rarity" label="Rarity" :options="rarityOptions" hint="Sets the medal's frame and the XP it gives." />

      <fieldset class="flex flex-col gap-1.5">
        <legend class="eyebrow mb-1.5 text-muted">Icon</legend>
        <div class="grid grid-cols-6 gap-1.5 sm:grid-cols-12">
          <label
            v-for="(icon, key) in ACHIEVEMENT_ICONS"
            :key="key"
            :title="iconLabel(String(key))"
            class="grid aspect-square cursor-pointer place-items-center border has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
            :class="form.icon === key ? 'border-text bg-surface-3 text-text' : 'border-line text-muted hover:border-muted hover:text-text'"
          >
            <input v-model="form.icon" type="radio" :name="`${uid}-icon`" :value="key" class="sr-only" :aria-label="iconLabel(String(key))" />
            <component :is="icon" class="size-5" aria-hidden="true" />
          </label>
        </div>
        <p v-if="shownImage" class="text-xs text-muted">Your image replaces the drawn medal, so the icon only shows if you remove it.</p>
      </fieldset>

      <div class="flex flex-col gap-1.5">
        <label :for="`${uid}-image`" class="eyebrow text-muted">Image (optional)</label>
        <input
          :id="`${uid}-image`"
          type="file"
          :accept="ACCEPTED_IMAGE_TYPES.join(',')"
          :disabled="busy"
          :aria-describedby="`${uid}-image-note`"
          class="block w-full text-sm text-muted file:mr-3 file:cursor-pointer file:border file:border-line-strong file:bg-surface-2 file:px-3 file:py-2 file:font-semibold file:text-text hover:file:border-text focus-visible:outline-2 focus-visible:outline-accent"
          @change="pick"
        />
        <p :id="`${uid}-image-note`" class="text-xs text-muted">
          Replaces the drawn medal. A square PNG with a see-through background works best; it's saved at <span class="tnum">512 × 512</span>.
        </p>
        <div v-if="shownImage"><UiButton size="sm" variant="secondary" @click="useDrawn">Use the drawn medal instead</UiButton></div>
      </div>

      <p v-if="saveError" role="alert" class="text-sm text-loss">{{ saveError }}</p>
      <PublicLogNotice />
    </form>
    <template #footer>
      <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
      <UiButton type="submit" :form="`${uid}-form`" :loading="busy" :disabled="count.state === 'counting'">
        {{ achievement ? 'Save' : 'Create achievement' }}
      </UiButton>
    </template>
  </UiModal>
</template>
