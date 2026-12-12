<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import type { AchievementAdmin } from '@/composables/useAchievementAdmin'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

/** What gives XP. Everyone on staff sees it; only Admins change it (admin_set_xp_rule checks). */
const props = defineProps<{ admin: AchievementAdmin }>()
const auth = useAuthStore()
const toast = useToast()
const { rules, busy } = props.admin

const MAX = 10_000
const draft = ref<Record<string, string>>({})
const reset = () => (draft.value = Object.fromEntries(rules.value.map((r) => [r.key, String(r.points)])))
watch(rules, reset, { immediate: true })

const valid = (raw: string | undefined) => /^\d+$/.test(raw?.trim() ?? '') && Number(raw) <= MAX
const changes = computed(() =>
  rules.value
    .filter((r) => draft.value[r.key]?.trim() !== String(r.points))
    .map((r) => ({ ...r, now: Number(draft.value[r.key]), ok: valid(draft.value[r.key]) })),
)
const allValid = computed(() => changes.value.every((c) => c.ok))
const n = (x: number) => x.toLocaleString('en-US')

const confirmOpen = ref(false)
const error = ref('')
function ask() {
  error.value = ''
  confirmOpen.value = true
}
async function save() {
  error.value = ''
  const r = await props.admin.saveRules(changes.value.map((c) => ({ key: c.key, points: c.now })))
  if (!r.ok) return void (error.value = r.message)
  toast.success("XP values saved. Everyone's level is up to date.")
  confirmOpen.value = false
}
</script>

<template>
  <section aria-labelledby="xp-title" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
    <h2 id="xp-title" class="font-heading text-xl">XP values</h2>
    <p class="mt-1 max-w-3xl text-sm text-muted">
      How much XP each thing gives. Changing a value applies to everything players have already done, so everyone's level is worked out again.
      <template v-if="!auth.isOwner">Only Admins can change these.</template>
    </p>

    <form class="mt-4 flex flex-col gap-4" novalidate @submit.prevent="ask">
      <ul class="grid grid-cols-1 gap-x-8 md:grid-cols-2" role="list">
        <li v-for="r in rules" :key="r.key" class="flex min-h-13 items-center justify-between gap-4 border-b border-line py-1.5 text-sm">
          <template v-if="auth.isOwner">
            <label :for="`xp-${r.key}`" class="min-w-0">{{ r.label }}</label>
            <span class="flex shrink-0 items-center gap-2">
              <input
                :id="`xp-${r.key}`"
                v-model="draft[r.key]"
                type="text"
                inputmode="numeric"
                autocomplete="off"
                :disabled="busy"
                :aria-invalid="valid(draft[r.key]) ? undefined : true"
                class="tnum h-10 w-24 border bg-surface-2 px-3 text-right text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1 disabled:opacity-50"
                :class="!valid(draft[r.key]) ? 'border-loss' : changes.some((c) => c.key === r.key) ? 'border-text' : 'border-line-strong'"
              />
              <span class="text-muted">XP</span>
            </span>
          </template>
          <template v-else>
            <span class="min-w-0">{{ r.label }}</span><span class="shrink-0"><span class="tnum">{{ n(r.points) }}</span> <span class="text-muted">XP</span></span>
          </template>
        </li>
      </ul>
      <div v-if="auth.isOwner" class="flex flex-wrap items-center justify-end gap-2">
        <p v-if="!allValid" role="alert" class="mr-auto text-sm text-loss">Use whole numbers from 0 to 10,000.</p>
        <UiButton v-if="changes.length" variant="ghost" :disabled="busy" @click="reset">Undo changes</UiButton>
        <UiButton type="submit" variant="secondary" :disabled="!changes.length || !allValid || busy">Review changes</UiButton>
      </div>
    </form>

    <UiModal v-model="confirmOpen" title="Change everyone's XP?" size="sm">
      <div class="flex flex-col gap-4 text-sm">
        <ul class="flex flex-col divide-y divide-line border-y border-line" role="list">
          <li v-for="c in changes" :key="c.key" class="flex items-baseline justify-between gap-3 py-2">
            <span>{{ c.label }}</span><span class="tnum shrink-0"><span class="text-muted">{{ n(c.points) }} →</span> {{ n(c.now) }}</span>
          </li>
        </ul>
        <p>This works out every player's XP and level again right away. Levels can go down as well as up.</p>
        <p v-if="error" role="alert" class="text-loss">{{ error }}</p>
        <PublicLogNotice />
      </div>
      <template #footer>
        <UiButton variant="ghost" @click="confirmOpen = false">Cancel</UiButton>
        <UiButton :loading="busy" :disabled="!changes.length" @click="save">Change everyone's XP</UiButton>
      </template>
    </UiModal>
  </section>
</template>
