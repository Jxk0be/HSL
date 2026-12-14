<script setup lang="ts">
import CardStrip from '@/components/cards/CardStrip.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { shortGamertag } from '@/lib/players'

/** A player inside a UiPodium card. Default slot = the line under the name, `note` = beside the stat. */
defineProps<{ name: string; to: string | null; card?: string | null; avatarUrl?: string | null; rank: number; label: string; value: string }>()
</script>

<template>
  <CardStrip :card="card" :avatar-url="avatarUrl" />
  <div class="px-3 pb-3 @xs:px-5 @xs:pb-4">
    <div class="relative -mt-6 flex items-end justify-between gap-2 @xs:-mt-8">
      <UiAvatar :src="avatarUrl" :name="name" size="lg" decorative class="size-14! ring-4 ring-surface @xs:size-18!" />
      <p class="translate-y-1.5 font-heading text-4xl leading-none @xs:translate-y-2 @xs:text-5xl" :class="rank === 1 ? '' : 'text-faint'"><span class="sr-only">Rank </span>#{{ rank }}</p>
    </div>
    <p class="mt-3 truncate font-heading text-xl leading-tight @xs:text-3xl">
      <RouterLink
        v-if="to"
        :to="to"
        :title="name"
        class="after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
      >{{ shortGamertag(name) }}</RouterLink>
      <template v-else>{{ shortGamertag(name) }}</template>
    </p>
    <slot />
    <div class="mt-3 flex flex-wrap items-end justify-between gap-x-3 gap-y-1 border-t border-line pt-3">
      <p>
        <span class="eyebrow block text-muted">{{ label }}</span>
        <span class="tnum text-2xl leading-none font-bold @xs:text-4xl">{{ value }}</span>
      </p>
      <p class="tnum text-xs text-muted @xs:text-right"><slot name="note" /></p>
    </div>
  </div>
</template>
