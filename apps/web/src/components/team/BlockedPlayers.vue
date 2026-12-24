<script setup lang="ts">
import UiAvatar from '@/components/ui/UiAvatar.vue'
import type { BlockedPlayer } from '@/composables/useFreeAgentSearch'

/** Players who match a roster search but can't join a team, each with the reason. */
withDefaults(defineProps<{ players: BlockedPlayer[]; label?: string }>(), { label: "Can't be invited" })
</script>

<template>
  <section>
    <h4 class="eyebrow text-muted">{{ label }}</h4>
    <ul class="chamfer relative mt-2 divide-y divide-line border border-line">
      <li v-for="p in players" :key="p.id" class="flex items-start gap-3 px-3 py-2.5">
        <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
        <div class="min-w-0 flex-1">
          <p class="truncate text-sm font-medium">
            {{ p.name }}<span v-if="p.activisionId && p.activisionId !== p.name" class="font-normal text-muted"> · {{ p.activisionId }}</span>
          </p>
          <p class="text-sm text-muted">{{ p.reason }}</p>
        </div>
      </li>
    </ul>
  </section>
</template>
