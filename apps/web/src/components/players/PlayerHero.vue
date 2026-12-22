<script setup lang="ts">
import { ref } from 'vue'
import { Check, Copy } from 'lucide-vue-next'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import RankBadge from '@/components/players/RankBadge.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import { useToast } from '@/composables/useToast'
import { copyText } from '@/lib/clipboard'
import type { SocialKey } from '@/lib/profileExtras'
import type { Platform } from '@/lib/teams'
import type { CodRank } from '@/lib/validation/profile'

/**
 * Top of a player's page and of My Profile, like the team, season and dashboard heroes: the calling
 * card fills it (the profile color is the top edge), a big avatar, name, Activision ID (click to
 * copy), badges, team, bio and socials, then one line of numbers. The default slot is the strip
 * along the bottom (level and 8s rank).
 */
defineProps<{
  eyebrow: string
  name: string
  avatarUrl: string | null
  callingCard: string | null
  /** The profile color, as a CSS color. */
  accent: string
  activisionId?: string | null
  platform?: Platform | null
  rank?: CodRank | null
  rankExceptionAt?: string | null
  mainRole?: string | null
  team?: { id: string; name: string; tag: string; logoUrl: string | null; role: string } | null
  /** Shown instead of the team. */
  noTeam?: string | null
  bio?: string | null
  socials?: { key: SocialKey; label: string; handle: string; url: string }[]
  stats?: { label: string; value: string; hint?: string }[]
}>()

const toast = useToast()
const copied = ref(false)
let copiedTimer: ReturnType<typeof setTimeout> | undefined
/** Click the Activision ID to copy it (for adding the player in game). */
async function copyId(id: string) {
  if (!(await copyText(id))) {
    toast.error(`Couldn't copy. Select it by hand: ${id}`)
    return
  }
  toast.success(`Copied ${id}`)
  copied.value = true
  clearTimeout(copiedTimer)
  copiedTimer = setTimeout(() => (copied.value = false), 2000)
}
</script>

<template>
  <CardBackdrop
    as="section"
    :card="callingCard"
    wash="soft"
    whole
    class="texture-crack border-t-4 border-b border-b-line bg-surface"
    :style="{ borderTopColor: accent }"
    aria-labelledby="player-name"
  >
    <!-- Without a card, a soft wash of the profile color from the top. -->
    <div
      v-if="!callingCard"
      class="pointer-events-none absolute inset-0 -z-10"
      :style="{ backgroundImage: `linear-gradient(180deg, color-mix(in srgb, ${accent} 16%, transparent), transparent 75%)` }"
      aria-hidden="true"
    />
    <div class="mx-auto max-w-7xl px-4 sm:px-6">
      <div class="flex flex-col gap-5 py-6 sm:flex-row sm:items-center sm:gap-8 sm:py-9">
        <UiAvatar :src="avatarUrl" :name="name" size="2xl" decorative class="ring-4 ring-bg/70" />
        <div class="min-w-0 flex-1">
          <p class="eyebrow-line text-muted">{{ eyebrow }}</p>
          <h1 id="player-name" class="mt-2 font-heading text-4xl leading-[0.95] text-balance break-words uppercase sm:text-6xl">{{ name }}</h1>

          <p v-if="activisionId" class="mt-3 flex flex-wrap items-baseline gap-x-2 text-sm">
            <span class="eyebrow text-faint">Activision ID</span>
            <button
              type="button"
              class="group inline-flex min-w-0 items-center gap-1.5 text-left text-text hover:text-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
              :title="copied ? 'Copied' : 'Copy Activision ID'"
              @click="copyId(activisionId)"
            >
              <span class="tnum break-all">{{ activisionId }}</span>
              <Check v-if="copied" class="size-3.5 shrink-0 text-win" aria-hidden="true" />
              <Copy v-else class="size-3.5 shrink-0 text-faint group-hover:text-accent" aria-hidden="true" />
              <span class="sr-only">{{ copied ? '(copied)' : '(copy)' }}</span>
            </button>
          </p>

          <div class="mt-4 flex flex-wrap items-center gap-x-5 gap-y-3">
            <RouterLink v-if="team" :to="`/teams/${team.id}`" class="link-hover inline-flex min-w-0 items-center gap-2.5">
              <TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logoUrl" size="sm" decorative />
              <span class="min-w-0">
                <span class="block truncate font-heading text-lg leading-tight">{{ team.name }}</span>
                <span class="eyebrow block text-faint">{{ team.role }}</span>
              </span>
            </RouterLink>
            <span v-else-if="noTeam" class="text-sm text-muted">{{ noTeam }}</span>
            <p class="flex flex-wrap items-center gap-2 text-sm">
              <PlatformBadge v-if="platform" :platform="platform" />
              <RankBadge v-if="rank" :rank="rank" :exception-at="rankExceptionAt" />
              <UiBadge v-if="mainRole" variant="outline">{{ mainRole }}</UiBadge>
              <slot name="badges" />
            </p>
          </div>

          <p v-if="bio" class="mt-4 max-w-2xl text-sm whitespace-pre-line break-words text-text">{{ bio }}</p>
          <ul v-if="socials?.length" class="mt-4 flex flex-wrap gap-2" aria-label="Socials">
            <li v-for="s in socials" :key="s.key">
              <a
                :href="s.url"
                target="_blank"
                rel="noopener noreferrer me"
                class="chamfer-sm relative inline-flex items-center gap-1.5 border border-line-strong bg-bg/60 px-2.5 py-1 text-xs [--chamfer-line:var(--color-line-strong)] hover:border-text focus-visible:outline-2 focus-visible:outline-accent"
              >
                <span class="font-semibold">{{ s.label }}</span>
                <span class="text-muted">{{ s.key === 'twitch' ? s.handle : '@' + s.handle }}</span>
                <span class="sr-only">(opens in a new tab)</span>
              </a>
            </li>
          </ul>
        </div>
        <div v-if="$slots.actions" class="flex flex-wrap gap-2 sm:flex-col sm:items-stretch"><slot name="actions" /></div>
      </div>

      <dl v-if="stats?.length" class="grid grid-cols-3 gap-y-4 border-t border-line py-4 sm:flex sm:gap-x-12 sm:py-5">
        <div v-for="s in stats" :key="s.label">
          <dt class="eyebrow text-muted">{{ s.label }}</dt>
          <dd class="mt-1 flex flex-wrap items-baseline gap-x-2">
            <span class="tnum text-2xl leading-none font-bold sm:text-3xl" :class="s.value === '—' ? 'text-faint' : ''">{{ s.value }}</span>
            <span v-if="s.hint" class="tnum text-xs text-muted">{{ s.hint }}</span>
          </dd>
        </div>
      </dl>
    </div>
    <slot />
  </CardBackdrop>
</template>
