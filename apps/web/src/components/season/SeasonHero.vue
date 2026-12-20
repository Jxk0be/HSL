<script setup lang="ts">
import TeamBanner from '@/components/team/TeamBanner.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import SeasonTrack from './SeasonTrack.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import type { MatchTeam } from '@/composables/useMatches'
import type { SeasonStep } from '@/lib/seasonPhase'

/**
 * Top of the season page, like the team page's: the name, what's next and the season's numbers, lit
 * by a blurred copy of the banner. The banner is always whole with nothing on top of it: a strip
 * above on phones and tablets, beside the name from lg up.
 */
defineProps<{
  name: string
  bannerUrl: string | null
  phase: string
  phaseKey: string | null
  steps: SeasonStep[]
  stepNotes: Record<string, string>
  next: { label: string; at: Date } | null
  /** One per division (`division` is null in a season without them). */
  champions: { team: MatchTeam; division: string | null }[]
  stats: { label: string; value: string; hint?: string }[]
}>()
</script>

<template>
  <section class="texture-crack relative isolate overflow-hidden border-b border-line bg-surface" aria-labelledby="season-name">
    <div class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
      <img v-if="bannerUrl" :src="bannerUrl" alt="" class="absolute inset-0 size-full scale-125 object-cover opacity-45 blur-3xl saturate-150" />
      <div class="absolute inset-0 bg-gradient-to-t from-bg via-bg/60 to-bg/20" />
    </div>

    <TeamBanner v-if="bannerUrl" :src="bannerUrl" class="aspect-[5/2] w-full border-b border-line sm:max-h-64 lg:hidden" />

    <div class="mx-auto max-w-7xl px-4 sm:px-6">
      <div class="flex items-center gap-10 py-5 sm:py-7">
        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-3">
            <p class="eyebrow-line text-muted">Season</p>
            <UiBadge variant="accent">{{ phase }}</UiBadge>
          </div>
          <h1 id="season-name" class="title-xl mt-2 text-balance break-words">{{ name }}</h1>

          <div v-if="champions.length" class="mt-4 flex flex-wrap gap-x-8 gap-y-4">
            <RouterLink v-for="c in champions" :key="c.team.id" :to="`/teams/${c.team.id}`" class="link-hover inline-flex items-center gap-3">
              <TeamLogo :tag="c.team.tag" :name="c.team.name" :logo-url="c.team.logoUrl" size="lg" decorative />
              <span>
                <span class="eyebrow block text-accent">{{ c.division ? `${c.division} champions` : 'Champions' }}</span>
                <span class="block font-heading text-2xl leading-tight">{{ c.team.name }}</span>
              </span>
            </RouterLink>
          </div>
          <div v-else-if="next" class="mt-4">
            <p class="text-sm text-muted"><span class="font-semibold text-text">{{ next.label }}</span> · <LeagueTime :iso="next.at.toISOString()" /></p>
            <p class="mt-1 text-3xl"><UiCountdown :to="next.at.toISOString()" /></p>
          </div>

          <div class="mt-4 flex flex-wrap items-center gap-2"><slot name="actions" /></div>
        </div>
        <TeamBanner v-if="bannerUrl" :src="bannerUrl" class="hidden aspect-[5/2] w-1/2 shrink-0 border border-line lg:block" />
      </div>

      <dl v-if="stats.length" class="grid grid-cols-2 gap-x-6 gap-y-4 border-t border-line py-4 sm:flex sm:gap-x-12 sm:py-5">
        <div v-for="s in stats" :key="s.label">
          <dt class="eyebrow text-muted">{{ s.label }}</dt>
          <dd class="mt-1 flex flex-wrap items-baseline gap-x-2">
            <span class="tnum text-2xl leading-none font-bold sm:text-3xl">{{ s.value }}</span>
            <span v-if="s.hint" class="text-xs text-muted">{{ s.hint }}</span>
          </dd>
        </div>
      </dl>
      <div class="border-t border-line py-4"><SeasonTrack :steps="steps" :current-key="phaseKey" :notes="stepNotes" /></div>
    </div>
  </section>
</template>
