<script setup lang="ts">
import { computed } from 'vue'
import { banLine, type TeamBan } from '@/lib/teamBans'

/**
 * The small clay "Banned" mark next to a banned team or player (admin_ban_team). The reason is in
 * the tooltip and read out to screen readers. Renders nothing without a ban.
 */
const props = withDefaults(defineProps<{ ban: TeamBan | null; player?: boolean; size?: 'xs' | 'sm' }>(), {
  player: false,
  size: 'sm',
})
const line = computed(() => (props.ban ? banLine(props.ban, props.player) : ''))
</script>

<template>
  <span
    v-if="ban"
    class="inline-flex shrink-0 items-center border border-loss/50 bg-loss-soft font-bold tracking-[0.14em] whitespace-nowrap text-loss uppercase"
    :class="size === 'xs' ? 'px-1 text-[0.5625rem] leading-3.5' : 'px-2 py-0.5 text-[0.625rem] leading-4'"
    :title="line"
  >
    Banned<span class="sr-only">: {{ line }}</span>
  </span>
</template>
