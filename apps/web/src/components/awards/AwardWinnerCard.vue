<script setup lang="ts">
import CardStrip from '@/components/cards/CardStrip.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { shortGamertag } from '@/lib/players'
import type { AwardWinner } from '@/lib/awards'

/** One award and who won it, on their calling card. */
defineProps<{ winner: AwardWinner; label: string }>()
</script>

<template>
  <article class="chamfer card-accent relative flex h-full flex-col overflow-hidden border border-line bg-surface">
    <CardStrip :card="winner.calling_card" :avatar-url="winner.avatar_url" />
    <div class="flex flex-1 flex-col px-4 pb-4">
      <UiAvatar :src="winner.avatar_url" :name="winner.name" size="lg" decorative class="relative -mt-7 size-14! ring-4 ring-surface" />
      <h3 class="eyebrow mt-3 text-accent">{{ label }}</h3>
      <p class="mt-1 truncate font-heading text-2xl leading-tight">
        <RouterLink v-if="winner.user_id" :to="`/players/${winner.user_id}`" class="link-hover">{{ shortGamertag(winner.name) }}</RouterLink>
        <template v-else>{{ shortGamertag(winner.name) }}</template>
      </p>
      <p v-if="winner.team_name && winner.category !== 'caster'" class="truncate text-xs text-muted">{{ winner.team_name }}</p>
    </div>
  </article>
</template>
