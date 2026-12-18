<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import TeamBanner from '@/components/team/TeamBanner.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import type { TeamDetail } from '@/composables/useTeams'

/**
 * Top of the team page: the logo, name and numbers, lit by a blurred copy of the logo like the tiles
 * on /teams. A banner is a strip above on phones and sits beside the name from lg up, always whole
 * with nothing on top of it.
 */
const props = defineProps<{
  team: TeamDetail
  /** Division name, only passed while the season has 2+ divisions. */
  division?: string | null
  recruiting?: boolean
  stats: { label: string; value: string; hint?: string }[]
  /** Last results, newest first. */
  last5: string[]
}>()
const bans = useTeamBans()
const ban = computed(() => bans.teamBan(props.team.id))
const failed = ref(false)
watch(() => props.team.logoUrl, () => (failed.value = false))
const logo = computed(() => (failed.value ? null : props.team.logoUrl))
</script>

<template>
  <section class="texture-crack relative isolate overflow-hidden border-b border-line bg-surface" aria-labelledby="team-name">
    <div class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
      <img v-if="logo" :src="logo" alt="" class="absolute -top-1/2 -left-[10%] h-[180%] w-[75%] max-w-none object-cover opacity-40 blur-3xl saturate-200" />
      <div class="absolute inset-0 bg-gradient-to-t from-bg via-bg/55 to-bg/10" />
    </div>

    <TeamBanner v-if="team.bannerUrl" :src="team.bannerUrl" class="aspect-[3/1] w-full border-b border-line sm:max-h-56 lg:hidden" />

    <div class="mx-auto max-w-7xl px-4 sm:px-6">
      <div class="flex items-center gap-6 py-5 sm:py-7 lg:gap-10">
        <div class="flex min-w-0 flex-1 items-center gap-4 sm:gap-7">
          <img
            v-if="logo"
            :src="logo"
            alt=""
            class="logo-art size-24 shrink-0 object-contain mix-blend-lighten sm:size-40"
            @error="failed = true"
          />
          <span v-else class="grid h-24 shrink-0 place-items-center font-heading text-5xl text-muted sm:h-40 sm:text-7xl" aria-hidden="true">{{ team.tag }}</span>
          <div class="min-w-0 flex-1">
            <p class="eyebrow-line text-muted">{{ team.seasonName }}<template v-if="division"> · {{ division }}</template></p>
            <h1
              id="team-name"
              class="mt-2 font-heading text-3xl leading-[0.95] text-balance break-words uppercase sm:text-5xl"
              :class="team.bannerUrl ? 'xl:text-6xl' : 'lg:text-7xl'"
            >{{ team.name }}</h1>
            <div class="mt-3 flex flex-wrap items-center gap-2">
              <UiBadge variant="outline">{{ team.tag }}</UiBadge>
              <UiBadge v-if="team.status === 'pending'" variant="accent">Awaiting approval</UiBadge>
              <BannedTag v-if="ban" :ban="ban" />
              <UiBadge v-else-if="team.status === 'removed'" variant="loss">Removed</UiBadge>
              <UiBadge v-if="recruiting" variant="accent">Recruiting</UiBadge>
              <slot name="actions" />
            </div>
          </div>
        </div>
        <TeamBanner v-if="team.bannerUrl" :src="team.bannerUrl" class="hidden aspect-[3/1] w-[46%] shrink-0 border border-line lg:block" />
      </div>

      <dl class="grid grid-cols-3 gap-y-4 border-t border-line py-4 sm:grid-cols-4 sm:py-5 lg:flex lg:gap-x-12">
        <div v-for="s in stats" :key="s.label">
          <dt class="eyebrow text-muted">{{ s.label }}</dt>
          <dd class="mt-1 flex flex-wrap items-baseline gap-x-2">
            <span class="tnum text-2xl leading-none font-bold whitespace-nowrap sm:text-3xl">{{ s.value }}</span>
            <span v-if="s.hint" class="tnum text-xs text-muted">{{ s.hint }}</span>
          </dd>
        </div>
        <div v-if="last5.length">
          <dt class="eyebrow text-muted">Last {{ last5.length }}</dt>
          <!-- Oldest first, so the newest result is on the right. -->
          <dd class="mt-1 flex h-6 items-center gap-1 sm:h-7.5">
            <span class="sr-only">Newest first: {{ last5.join(' ') }}</span>
            <span v-for="(x, i) in [...last5].reverse()" :key="i" class="h-5 w-2 sm:h-6 sm:w-2.5" :class="x === 'W' ? 'bg-win' : 'bg-loss/60'" aria-hidden="true" />
          </dd>
        </div>
      </dl>
    </div>
  </section>
</template>

<style scoped>
/* Soft edges, so a logo on a solid square doesn't read as a box (same as TeamCard). */
.logo-art {
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
</style>
