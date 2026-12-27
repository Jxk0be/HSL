<script setup lang="ts">
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { shortGamertag } from '@/lib/players'
import type { RecordLine } from '@/lib/records'

/** A league record as a poster: the number, lit by the holder's own picture or logo. */
const props = defineProps<{ title: string; line: RecordLine }>()
const art = computed(() => props.line.team?.logoUrl ?? props.line.avatarUrl)
</script>

<template>
  <article class="relative isolate flex h-full flex-col overflow-hidden border border-line bg-surface p-4 hover:border-muted sm:p-5">
    <div class="pointer-events-none absolute inset-0 -z-10" aria-hidden="true">
      <img v-if="art" :src="art" alt="" loading="lazy" decoding="async" referrerpolicy="no-referrer" class="absolute -top-1/4 -right-1/4 h-full w-full object-cover opacity-45 blur-3xl saturate-150" />
      <div class="absolute inset-0 bg-gradient-to-tr from-surface from-35% to-transparent" />
    </div>
    <p class="min-h-[2lh] text-sm leading-tight text-text/85 sm:min-h-0">{{ title }}</p>
    <p class="mt-2 font-heading text-6xl leading-none sm:text-7xl">{{ line.value }}</p>
    <div class="mt-auto flex items-center gap-2.5 pt-5">
      <TeamLogo v-if="line.team" :tag="line.team.tag" :name="line.team.name" :logo-url="line.team.logoUrl" size="sm" decorative />
      <UiAvatar v-else :src="line.avatarUrl" :name="line.name" size="sm" decorative />
      <RouterLink
        v-if="line.to"
        :to="line.to"
        class="min-w-0 truncate text-sm font-semibold after:absolute after:inset-0 focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
      >{{ shortGamertag(line.name) }}</RouterLink>
      <span v-else class="min-w-0 truncate text-sm font-semibold">{{ shortGamertag(line.name) }}</span>
    </div>
  </article>
</template>
