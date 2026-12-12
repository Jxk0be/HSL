<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { watchDebounced } from '@vueuse/core'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { loadHolders, type AchievementAdmin, type AdminAchievement, type Holder } from '@/composables/useAchievementAdmin'
import { searchAccounts } from '@/composables/useImportedPlayers'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

/** Gives a by-hand achievement to a player (search), or takes it back (from the players who have it). */
const props = defineProps<{ admin: AchievementAdmin; achievement: AdminAchievement | null; mode: 'give' | 'take' }>()
const open = defineModel<boolean>({ default: false })
const auth = useAuthStore()
const toast = useToast()
const uid = useId()
const busy = props.admin.busy
const REASON_MAX = 300

interface Option extends Holder {
  note: string | null
  /** Why they can't be picked. */
  blocked: string | null
}
const query = ref('')
const found = ref<Option[]>([])
const holders = ref<Holder[]>([])
const searching = ref(false)
const pickedId = ref('')
const reason = ref('')
const error = ref('')
const give = computed(() => props.mode === 'give')

/** The database refuses this too: only Admins may change their own. */
const ownBlock = (id: string) => (id === auth.profile?.id && !auth.isOwner ? "Staff can't change their own" : null)
const options = computed<Option[]>(() => {
  if (give.value) return found.value
  const q = query.value.trim().toLowerCase()
  return holders.value.filter((h) => h.name.toLowerCase().includes(q)).map((h) => ({ ...h, note: null, blocked: ownBlock(h.id) }))
})
const picked = computed(() => options.value.find((o) => o.id === pickedId.value && !o.blocked) ?? null)

let run = 0
watch(open, async (now) => {
  run++
  if (!now) return
  query.value = ''
  found.value = []
  holders.value = []
  pickedId.value = ''
  reason.value = ''
  error.value = ''
  searching.value = false
  if (give.value || !props.achievement) return
  const mine = run
  searching.value = true
  const list = await loadHolders(props.achievement.id)
  if (mine !== run) return
  searching.value = false
  if (list) holders.value = list
  else error.value = "Couldn't load who has it. Close this and try again."
})
watchDebounced(
  query,
  async (q) => {
    if (!open.value || !give.value) return
    const mine = ++run
    searching.value = q.trim().length >= 2
    const list = await searchAccounts(q)
    if (mine !== run) return
    const has = new Set(props.achievement?.holderIds)
    found.value = list.map((a) => ({
      id: a.id,
      name: a.name,
      note: [a.activisionId !== a.name ? a.activisionId : null, a.teamTag].filter(Boolean).join(' · ') || null,
      blocked: has.has(a.id) ? 'Already has it' : ownBlock(a.id),
    }))
    searching.value = false
  },
  { debounce: 250 },
)

async function save() {
  const a = props.achievement
  const player = picked.value
  if (!a || !player || !reason.value.trim()) return
  error.value = ''
  const r = await props.admin.byHand(give.value, a, player.id, reason.value)
  if (!r.ok) return void (error.value = r.message)
  toast.success(give.value ? `${player.name} now has ${a.name}.` : `${a.name} was taken back from ${player.name}.`)
  open.value = false
}
</script>

<template>
  <UiModal v-model="open" :title="achievement ? (give ? `Give ${achievement.name}` : `Take back ${achievement.name}`) : 'Achievement'" size="sm">
    <form class="flex flex-col gap-4" @submit.prevent="save">
      <UiInput v-model="query" :label="give ? 'Find the player' : 'Filter players'" type="search" :placeholder="give ? 'Discord name or Activision ID' : 'Name'" autocomplete="off" />
      <p v-if="searching" class="text-sm text-muted">{{ give ? 'Searching…' : 'Loading…' }}</p>
      <p v-else-if="!options.length && (!give || query.trim().length >= 2)" class="text-sm text-muted">No players match.</p>
      <fieldset v-else-if="options.length" class="flex max-h-56 flex-col gap-1 overflow-y-auto">
        <legend class="sr-only">Players</legend>
        <label
          v-for="o in options"
          :key="o.id"
          class="flex min-h-11 items-center gap-3 border px-3 py-2 text-sm has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
          :class="[pickedId === o.id ? 'border-text bg-surface-2' : 'border-line', o.blocked ? 'text-muted' : 'cursor-pointer']"
        >
          <input v-model="pickedId" type="radio" :name="`${uid}-player`" :value="o.id" :disabled="!!o.blocked" class="accent-[var(--color-text)]" />
          <span class="min-w-0 flex-1 break-all">{{ o.name }}<span v-if="o.note" class="text-muted"> · {{ o.note }}</span></span>
          <span v-if="o.blocked" class="shrink-0 text-xs text-muted">{{ o.blocked }}</span>
        </label>
      </fieldset>

      <div class="flex flex-col gap-1.5">
        <label :for="`${uid}-reason`" class="eyebrow text-muted">Reason<span class="text-text" aria-hidden="true"> *</span></label>
        <textarea
          :id="`${uid}-reason`"
          v-model="reason"
          rows="2"
          required
          :maxlength="REASON_MAX"
          :aria-describedby="`${uid}-reason-note`"
          class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm text-text focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
        />
        <p :id="`${uid}-reason-note`" class="text-xs text-muted">Saved with the achievement. The public audit log shows who did it, not the reason.</p>
      </div>
      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :variant="give ? 'primary' : 'danger'" :disabled="!picked || !reason.trim()" :loading="busy">{{ give ? 'Give it' : 'Take it back' }}</UiButton>
      </div>
    </form>
  </UiModal>
</template>
