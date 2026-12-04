<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { doubleForfeitBlock, forfeitConsequences, type DeskRow, type ForfeitSide } from '@/lib/schedulingDesk'

/**
 * Record a forfeit (Admin → Scheduling): a bottom sheet on phones, a side drawer from 640px up.
 * Nothing happens until "Confirm forfeit"; the reason is required and public.
 */
const props = defineProps<{
  match: DeskRow | null
  submit: (side: ForfeitSide, reason: string) => Promise<{ ok: boolean; message?: string }>
}>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const side = ref<ForfeitSide | null>(null)
const reason = ref('')
const error = ref<string | null>(null)
const busy = ref(false)

watch(open, (v) => {
  if (!v) return
  side.value = null
  reason.value = ''
  error.value = null
})

const doubleBlock = computed(() => (props.match ? doubleForfeitBlock(props.match) : null))
const options = computed(() => {
  const m = props.match
  if (!m) return []
  const list: { value: ForfeitSide; label: string }[] = [
    { value: 'home', label: `${m.home.name} forfeits` },
    { value: 'away', label: `${m.away.name} forfeits` },
  ]
  if (!doubleBlock.value) list.push({ value: 'both', label: 'Both teams forfeit' })
  return list
})
const consequences = computed(() => (props.match && side.value ? forfeitConsequences(props.match, side.value) : []))

async function onConfirm() {
  if (!side.value) {
    error.value = 'Choose who forfeits.'
    return
  }
  if (!reason.value.trim()) {
    error.value = 'Give a reason. It goes in the public audit log and the Discord post.'
    return
  }
  busy.value = true
  const r = await props.submit(side.value, reason.value.trim())
  busy.value = false
  if (!r.ok) {
    error.value = r.message ?? 'Something went wrong.'
    return
  }
  open.value = false
}
</script>

<template>
  <UiModal
    v-model="open"
    variant="drawer"
    title="Record a forfeit"
    :description="match ? `${match.home.name} vs ${match.away.name}` : undefined"
  >
    <form v-if="match" class="flex flex-col gap-5" @submit.prevent="onConfirm">
      <fieldset class="flex flex-col gap-2">
        <legend class="eyebrow mb-2 text-muted">Who forfeits</legend>
        <label
          v-for="o in options"
          :key="o.value"
          class="chamfer chamfer-sm relative flex min-h-11 cursor-pointer items-center gap-3 border px-3 py-2 text-sm transition-colors has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
          :class="side === o.value ? 'border-text bg-surface-2 [--chamfer-line:var(--color-text)]' : 'border-line-strong hover:border-muted [--chamfer-line:var(--color-line-strong)]'"
        >
          <input v-model="side" type="radio" :name="`${id}-side`" :value="o.value" class="size-4 accent-[var(--color-text)]" />
          <span>{{ o.label }}</span>
        </label>
        <p v-if="doubleBlock" class="text-xs text-muted">{{ doubleBlock }}</p>
      </fieldset>

      <div v-if="consequences.length" class="card-accent border border-line bg-surface-2 px-4 py-3 [--card-accent:rgb(236_231_222/0.35)]" aria-live="polite">
        <p class="eyebrow mb-1 text-muted">What happens</p>
        <ul class="flex list-disc flex-col gap-1 pl-4 text-sm">
          <li v-for="line in consequences" :key="line">{{ line }}</li>
        </ul>
        <p class="mt-2 text-xs text-muted">The bot posts the decision and your reason in the matchup channel, both team channels and #results.</p>
      </div>

      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-reason`" class="eyebrow text-muted">Reason <span class="text-text" aria-hidden="true">*</span></label>
        <textarea
          :id="`${id}-reason`"
          v-model="reason"
          rows="3"
          maxlength="500"
          required
          placeholder="e.g. Wolves didn't show; screenshot in the ticket"
          class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>

      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" variant="danger" :loading="busy">Confirm forfeit</UiButton>
      </div>
    </form>
  </UiModal>
</template>
