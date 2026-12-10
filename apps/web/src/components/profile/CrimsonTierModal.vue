<script setup lang="ts">
import { ref, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import { useMyProfile } from '@/composables/useMyProfile'
import { useToast } from '@/composables/useToast'
import { CRIMSON_TIERS, RANK_LABELS, type CodRank } from '@/lib/validation/profile'

/** Lets a player still on the old single Crimson choose Crimson 1, 2 or 3 (saved straight to their profile). */
const open = defineModel<boolean>({ default: false })

const { save, saving, error } = useMyProfile()
const toast = useToast()
const choice = ref<CodRank | null>(null)

watch(open, (value) => {
  if (value) {
    choice.value = null
    error.value = null
  }
})

async function submit() {
  if (!choice.value) return
  const tier = choice.value
  if (await save({ cod_rank: tier })) {
    open.value = false
    toast.success(`Saved: your rank is now ${RANK_LABELS[tier]}.`)
  }
}
</script>

<template>
  <UiModal
    v-model="open"
    title="Choose your Crimson tier"
    description="Crimson now has three tiers. Pick the higher of your peak rank in the previous Call of Duty and your current rank (rule 2.8)."
    size="sm"
  >
    <form class="flex flex-col gap-4" @submit.prevent="submit">
      <fieldset class="flex flex-col gap-2">
        <legend class="sr-only">Crimson tier</legend>
        <label
          v-for="tier in CRIMSON_TIERS"
          :key="tier"
          class="chamfer chamfer-sm relative flex cursor-pointer items-center gap-3 border px-4 py-3 has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent),inset_0_0_0_4px_var(--color-bg)]"
          :class="
            choice === tier
              ? 'border-text bg-surface-2 [--chamfer-line:var(--color-text)]'
              : 'border-line bg-surface hover:border-line-strong [--chamfer-line:var(--color-line)]'
          "
        >
          <input v-model="choice" type="radio" name="crimson-tier" :value="tier" class="sr-only" />
          <span
            class="size-2.5 rounded-full border"
            :class="choice === tier ? 'border-text bg-text' : 'border-line-strong'"
            aria-hidden="true"
          />
          <span class="font-heading text-lg">{{ RANK_LABELS[tier] }}</span>
        </label>
      </fieldset>

      <p v-if="error" role="alert" class="border border-loss/40 bg-loss-soft px-4 py-3 text-sm text-loss">{{ error }}</p>

      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" type="button" @click="open = false">Cancel</UiButton>
        <UiButton variant="accent" type="submit" :disabled="!choice" :loading="saving">Save my tier</UiButton>
      </div>
    </form>
  </UiModal>
</template>
