<script setup lang="ts">
import SceneArt from '@/components/brand/SceneArt.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import SeasonTrack from '@/components/season/SeasonTrack.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import type { LevelInfo } from '@/lib/achievements'
import type { SeasonStep } from '@/lib/seasonPhase'

/**
 * Top of the dashboard, like the player, team and season pages: your calling card fills it (soldiers without one), then your
 * name, team and season, one line of numbers and the season's progress.
 */
defineProps<{
  name: string
  avatarUrl: string | null
  callingCard: string | null
  team: { id: string; name: string; tag: string; logoUrl: string | null; role: string | null } | null
  season: { name: string; phase: string } | null
  level: LevelInfo | null
  stats: { label: string; value: string; hint?: string }[]
  /** Your team's last results, newest first. */
  last5: string[]
  steps: SeasonStep[]
  phaseKey: string | null
  stepNotes: Record<string, string>
}>()
</script>

<template>
  <CardBackdrop as="section" :card="callingCard" wash="soft" whole class="border-b border-line" :class="callingCard ? 'texture-crack bg-surface' : 'bg-bg'" aria-labelledby="dash-name">
    <SceneArt v-if="!callingCard" name="leader" />
    <div class="mx-auto max-w-7xl px-4 sm:px-6">
      <div class="flex flex-col gap-5 py-6 sm:flex-row sm:items-center sm:gap-7 sm:py-8" :class="callingCard ? '' : 'sm:pt-44 lg:pt-8'">
        <UiAvatar :src="avatarUrl" :name="name" size="lg" decorative class="size-20! ring-4 ring-bg/70 sm:size-24!" />
        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-3">
            <p class="eyebrow-line text-muted">Dashboard</p>
            <UiBadge v-if="season" variant="accent">{{ season.name }} · {{ season.phase }}</UiBadge>
          </div>
          <h1 id="dash-name" class="mt-2 font-heading text-4xl leading-[0.95] text-balance break-words uppercase sm:text-6xl" :class="callingCard ? '' : 'lg:max-w-sm lg:text-5xl xl:max-w-xl xl:text-6xl'">
            <span class="text-muted">Welcome back,</span> {{ name }}
          </h1>
          <div class="mt-4 flex flex-wrap items-center gap-x-5 gap-y-3">
            <RouterLink v-if="team" :to="`/teams/${team.id}`" class="link-hover inline-flex min-w-0 items-center gap-2.5">
              <TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logoUrl" size="sm" decorative />
              <span class="min-w-0">
                <span class="block truncate font-heading text-lg leading-tight">{{ team.name }}</span>
                <span v-if="team.role" class="eyebrow block text-faint">{{ team.role }}</span>
              </span>
            </RouterLink>
            <UiBadge v-else variant="outline">Free agent</UiBadge>
            <div v-if="level" class="w-full max-w-64"><LevelBadge :level="level.level" :progress="level" /></div>
            <!-- On the right the buttons would cover a soldier's face. -->
            <div v-if="!callingCard" class="flex flex-wrap gap-2"><slot name="actions" /></div>
          </div>
        </div>
        <div v-if="callingCard" class="flex flex-wrap gap-2 sm:flex-col sm:items-stretch"><slot name="actions" /></div>
      </div>

      <dl v-if="stats.length || last5.length" class="grid grid-cols-3 gap-y-4 sm:flex sm:gap-x-12" :class="callingCard ? 'border-t border-line py-4 sm:py-5' : 'pb-5'">
        <div v-for="s in stats" :key="s.label">
          <dt class="eyebrow text-muted">{{ s.label }}</dt>
          <dd class="mt-1 flex flex-wrap items-baseline gap-x-2">
            <span class="tnum text-2xl leading-none font-bold sm:text-3xl">{{ s.value }}</span>
            <span v-if="s.hint" class="tnum text-xs text-muted">{{ s.hint }}</span>
          </dd>
        </div>
        <div v-if="last5.length">
          <dt class="eyebrow text-muted">Team last {{ last5.length }}</dt>
          <!-- Oldest first, so the newest result is on the right. -->
          <dd class="mt-1 flex h-6 items-center gap-1 sm:h-7.5">
            <span class="sr-only">Newest first: {{ last5.join(' ') }}</span>
            <span v-for="(x, i) in [...last5].reverse()" :key="i" class="h-5 w-2 sm:h-6 sm:w-2.5" :class="x === 'W' ? 'bg-win' : 'bg-loss/60'" aria-hidden="true" />
          </dd>
        </div>
      </dl>
      <div v-if="steps.length" class="py-4" :class="callingCard ? 'border-t border-line' : ''"><SeasonTrack :steps="steps" :current-key="phaseKey" :notes="stepNotes" /></div>
    </div>
  </CardBackdrop>
</template>
