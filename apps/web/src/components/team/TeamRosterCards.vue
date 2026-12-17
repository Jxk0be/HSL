<script setup lang="ts">
import { computed } from 'vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import CardStrip from '@/components/cards/CardStrip.vue'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import type { TeamPlayerStat } from '@/composables/useStats'
import { formatKd, formatWinPct } from '@/lib/leaderboard'
import { memberRoleLabel, type MemberRole, type RosterPlayer } from '@/lib/teams'

/** The team page roster: a card per starter (calling card, face, stats), then a row per sub and the manager. */
const props = defineProps<{
  players: RosterPlayer[]
  /** On the roster from the old league site, without an account yet. */
  waiting: { id: string; name: string; role: string; isCaptain: boolean }[]
  stats: TeamPlayerStat[]
  /** Starter spots on a team; the empty ones show as "Open starter spot". */
  maxStarters: number
}>()

const statOf = computed(() => new Map(props.stats.map((s) => [s.user_id, s])))
const lead = (p: RosterPlayer) => (p.isCaptain ? 0 : p.isCoCaptain ? 1 : 2)
const withStats = (role: MemberRole) =>
  props.players
    .filter((p) => p.role === role)
    .sort((a, b) => lead(a) - lead(b))
    // Signed out, the name is the Activision ID: leave its number to the line below.
    .map((p) => ({ ...p, name: p.name === p.activisionId ? p.name.replace(/#\d+$/, '') : p.name, stat: statOf.value.get(p.userId) ?? null }))
const starters = computed(() => withStats('starter'))
const subs = computed(() => [...withStats('sub'), ...withStats('manager')])
const waitingStarters = computed(() => props.waiting.filter((p) => p.role === 'starter'))
const waitingSubs = computed(() => props.waiting.filter((p) => p.role !== 'starter'))
const open = computed(() => Math.max(0, props.maxStarters - starters.value.length - waitingStarters.value.length))
const title = (p: RosterPlayer) => (p.isCaptain ? 'Captain' : p.isCoCaptain ? 'Co-captain' : null)
// The name's link covers the whole card.
const LINK = 'after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]'
</script>

<template>
  <div class="flex flex-col gap-2 sm:gap-3">
    <ul class="grid grid-cols-2 gap-2 sm:gap-3 lg:grid-cols-4" aria-label="Starters">
      <li
        v-for="p in starters"
        :key="p.memberId"
        class="chamfer relative flex flex-col overflow-hidden border border-line bg-surface hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
      >
        <CardStrip :card="p.callingCard" :avatar-url="p.avatarUrl" />
        <div class="flex flex-1 flex-col p-3 sm:p-4">
          <div class="relative -mt-9 flex items-end justify-between gap-2 sm:-mt-12">
            <UiAvatar :src="p.avatarUrl" :name="p.name" size="lg" decorative class="size-14! ring-4 ring-surface sm:size-16!" />
            <span v-if="title(p)" class="hidden sm:inline-flex"><UiBadge variant="accent">{{ title(p) }}</UiBadge></span>
          </div>
          <p class="mt-3 truncate font-heading text-xl leading-tight sm:text-2xl">
            <RouterLink :to="`/players/${p.userId}`" :class="LINK">{{ p.name }}</RouterLink>
          </p>
          <p class="mt-1 flex items-center gap-2 text-xs text-muted">
            <PlatformBadge :platform="p.platform" />
            <span v-if="title(p)" class="truncate font-semibold text-text sm:hidden">{{ title(p) }}</span>
            <span class="min-w-0 truncate" :class="title(p) ? 'hidden sm:inline' : ''">{{ p.activisionId ?? 'No Activision ID' }}</span>
          </p>
          <dl v-if="p.stat" class="mt-auto grid grid-cols-2 gap-2 pt-4 sm:grid-cols-3">
            <div><dt class="text-xs text-muted">K/D</dt><dd class="tnum text-xl font-bold">{{ formatKd(p.stat.kd) }}</dd></div>
            <div><dt class="text-xs text-muted">Maps</dt><dd class="tnum text-xl">{{ p.stat.maps_played }}</dd></div>
            <div class="hidden sm:block"><dt class="text-xs text-muted">Map wins</dt><dd class="tnum text-xl">{{ formatWinPct(p.stat.win_pct) }}</dd></div>
          </dl>
          <p v-else class="mt-auto pt-4 text-sm text-muted">No stats yet</p>
        </div>
      </li>
      <li v-for="p in waitingStarters" :key="p.id" class="chamfer relative flex min-h-40 flex-col justify-end border border-line bg-surface p-3 sm:p-4">
        <p class="truncate font-heading text-xl leading-tight sm:text-2xl">{{ p.name }}</p>
        <p class="mt-1 text-xs text-muted">{{ p.isCaptain ? 'Captain · ' : '' }}Hasn't signed in yet</p>
      </li>
      <li v-for="i in open" :key="`open-${i}`" class="grid min-h-40 place-items-center border border-dashed border-line-strong p-4 text-center text-sm text-muted">Open starter spot</li>
    </ul>

    <ul v-if="subs.length || waitingSubs.length" class="grid grid-cols-1 gap-2 sm:grid-cols-2 sm:gap-3 lg:grid-cols-3" aria-label="Subs and manager">
      <CardBackdrop
        v-for="p in subs"
        :key="p.memberId"
        as="li"
        :card="p.callingCard"
        still
        class="chamfer chamfer-sm flex items-center gap-3 border border-line px-3 py-2.5 hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
        :class="p.callingCard ? '' : 'bg-surface'"
      >
        <!-- The K/D sits on the bright end of the card art. -->
        <span v-if="p.callingCard && p.stat" class="pointer-events-none absolute inset-y-0 right-0 -z-10 w-28 bg-gradient-to-l from-black/85 to-transparent" aria-hidden="true" />
        <UiAvatar :src="p.avatarUrl" :name="p.name" size="md" decorative />
        <div class="min-w-0 flex-1">
          <p class="truncate font-semibold"><RouterLink :to="`/players/${p.userId}`" :class="LINK">{{ p.name }}</RouterLink></p>
          <p class="truncate text-xs text-text/75">{{ title(p) ? `${title(p)} · ${memberRoleLabel(p.role)}` : memberRoleLabel(p.role) }}<template v-if="p.activisionId"> · {{ p.activisionId }}</template></p>
        </div>
        <p v-if="p.stat" class="shrink-0 pr-1 text-right [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]">
          <span class="tnum block font-bold">{{ formatKd(p.stat.kd) }}</span>
          <span class="block text-xs text-text/75">K/D</span>
        </p>
      </CardBackdrop>
      <li v-for="p in waitingSubs" :key="p.id" class="chamfer chamfer-sm relative min-w-0 border border-line bg-surface px-3 py-2.5">
        <p class="truncate font-semibold">{{ p.name }}</p>
        <p class="text-xs text-muted">Sub · Hasn't signed in yet</p>
      </li>
    </ul>
  </div>
</template>
