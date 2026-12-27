<script setup lang="ts">
import { ref, watch } from 'vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import type { TeamSummary } from '@/composables/useTeams'
import type { TeamRecord } from '@/composables/useTeamHub'

/**
 * A team as a "team select" poster: the logo big in the middle, lit by a blurred copy of itself, so
 * every team has its own color with or without a banner (banners are for the team page). A team with
 * no logo gets its tag in the same spot. The whole tile links to the team.
 */
const props = defineProps<{
  team: TeamSummary
  /** Null until the team has a played series. */
  record?: TeamRecord | null
  /** The viewer is on this team. */
  mine?: boolean
  /** Active recruiting post id, when the team is recruiting. */
  recruitPostId?: string | null
  /** Show "Interested" (signed-in player with a complete profile and no team). */
  canInterest?: boolean
  interested?: boolean
  busy?: boolean
  /** Shown in place of the tag while there's no record (Home: the division). */
  caption?: string | null
}>()
defineEmits<{ interest: [postId: string] }>()

const bans = useTeamBans()
const failed = ref(false)
watch(() => props.team.logoUrl, () => (failed.value = false))
</script>

<template>
  <article
    class="chamfer texture-crack relative isolate flex h-full flex-col overflow-hidden border bg-surface p-3 sm:p-4"
    :class="mine
      ? 'border-text [--chamfer-line:var(--color-text)]'
      : 'border-line hover:border-muted hover:[--chamfer-line:var(--color-muted)]'"
  >
    <div class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
      <img
        v-if="team.logoUrl && !failed"
        :src="team.logoUrl"
        alt=""
        class="absolute top-[-10%] left-1/2 h-4/5 w-[130%] max-w-none -translate-x-1/2 object-cover opacity-45 blur-2xl saturate-200"
        loading="lazy"
        decoding="async"
      />
      <div class="absolute inset-0 bg-gradient-to-t from-surface from-25% via-surface/60 to-transparent" />
    </div>

    <div class="absolute inset-x-3 top-3 flex h-6 items-center justify-between gap-2 sm:inset-x-4">
      <span v-if="record" class="tnum text-sm font-bold text-text"><span class="sr-only">Rank </span>#{{ record.rank }}</span>
      <span class="ml-auto flex gap-1.5">
        <UiBadge v-if="mine" variant="accent">Your team</UiBadge>
        <UiBadge v-else-if="recruitPostId" variant="accent">Recruiting</UiBadge>
        <UiBadge v-if="team.status === 'pending'" variant="neutral">Pending</UiBadge>
      </span>
    </div>

    <div class="mt-5 grid h-24 place-items-center sm:mt-4 sm:h-32">
      <!-- "lighten" melts a logo's black background into the glow. -->
      <img
        v-if="team.logoUrl && !failed"
        :src="team.logoUrl"
        alt=""
        class="logo-art size-24 object-contain mix-blend-lighten sm:size-32"
        loading="lazy"
        decoding="async"
        @error="failed = true"
      />
      <span v-else class="font-heading text-5xl text-muted sm:text-6xl" aria-hidden="true">{{ team.tag }}</span>
    </div>

    <h3 class="flex min-h-[2lh] items-end justify-center text-center font-heading text-lg leading-tight text-balance break-words sm:text-xl">
      <!-- The name's link covers the whole tile (::after), so a click anywhere opens the team page. -->
      <RouterLink
        :to="`/teams/${team.id}`"
        class="line-clamp-2 after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
      >{{ team.name }}</RouterLink>
    </h3>
    <p v-if="bans.isTeamBanned(team.id)" class="mt-1 flex justify-center"><BannedTag :ban="bans.teamBan(team.id)" size="xs" /></p>

    <div v-if="record" class="mt-2 flex items-center justify-center gap-3">
      <p class="tnum text-xl font-bold" :aria-label="`${record.wins} wins, ${record.losses} losses`">{{ record.wins }}–{{ record.losses }}</p>
      <!-- Last five, oldest first. -->
      <p class="flex items-center gap-1" role="img" :aria-label="`Last ${record.last5.length}, newest first: ${record.last5.join(' ')}`">
        <span v-for="(x, i) in [...record.last5].reverse()" :key="i" class="h-3 w-1.5" :class="x === 'W' ? 'bg-win' : 'bg-loss/60'" />
      </p>
    </div>
    <p v-else class="mt-2 text-center text-sm text-muted">{{ caption || team.tag }}</p>

    <!-- Phones leave the faces to the team page, to keep the list short. -->
    <div class="mt-auto hidden items-center justify-between gap-2 pt-3 sm:flex">
      <ul class="flex -space-x-1.5" :aria-label="`${team.starters.length} starters`">
        <li v-for="(p, i) in team.starters.slice(0, 4)" :key="i" class="ring-2 ring-surface">
          <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative class="size-6!" />
        </li>
      </ul>
      <span class="text-xs text-muted"><span class="tnum">{{ team.rosterSize }}</span> players</span>
    </div>
    <UiButton
      v-if="recruitPostId && canInterest"
      size="sm"
      block
      class="z-[2] mt-3"
      :disabled="interested"
      :loading="busy"
      @click="$emit('interest', recruitPostId)"
    >
      {{ interested ? 'Interest sent' : 'Interested' }}
    </UiButton>
  </article>
</template>

<style scoped>
/* Soft edges, so a logo on a solid square doesn't read as a box. */
.logo-art {
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
</style>
