<script setup lang="ts">
import { computed, ref } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import type { CardAccount } from '@/composables/useCardHolders'

/** Who can use an exclusive calling card: pick a player to give it to, or take it back. */
const props = defineProps<{ cardName: string; accounts: CardAccount[]; holders: CardAccount[]; busy: boolean }>()
const emit = defineEmits<{ give: [player: CardAccount]; takeBack: [player: CardAccount] }>()
const picked = ref('')

const label = (a: CardAccount) => [a.name, a.activisionId !== a.name ? a.activisionId : null, a.teamTag && `[${a.teamTag}]`].filter(Boolean).join(' · ')
const options = computed(() => {
  const held = new Set(props.holders.map((h) => h.id))
  return props.accounts.filter((a) => !held.has(a.id)).map((a) => ({ value: a.id, label: label(a) }))
})
function give() {
  const player = props.accounts.find((a) => a.id === picked.value)
  if (!player) return
  emit('give', player)
  picked.value = ''
}
</script>

<template>
  <div class="flex flex-col gap-3 border border-line bg-surface p-3">
    <p class="text-sm">
      <span class="font-semibold">Who can use it:</span>
      <span v-if="!holders.length" class="text-muted"> nobody yet.</span>
    </p>
    <ul v-if="holders.length" class="flex flex-col divide-y divide-line">
      <li v-for="h in holders" :key="h.id" class="flex items-center justify-between gap-3 py-1.5 text-sm">
        <RouterLink :to="`/players/${h.id}`" class="min-w-0 truncate link-hover">{{ label(h) }}</RouterLink>
        <UiButton size="sm" variant="ghost" :disabled="busy" @click="emit('takeBack', h)">Take back<span class="sr-only"> from {{ h.name }}</span></UiButton>
      </li>
    </ul>
    <form class="flex flex-wrap items-end gap-2" @submit.prevent="give">
      <UiSelect v-model="picked" :label="`Give ${cardName} to`" :options="options" placeholder="Choose a player" class="min-w-0 flex-1 basis-48" />
      <UiButton type="submit" :loading="busy" :disabled="!picked">Give card</UiButton>
    </form>
  </div>
</template>
