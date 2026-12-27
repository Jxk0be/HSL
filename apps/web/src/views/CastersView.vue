<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import StreamPlayer from '@/components/broadcast/StreamPlayer.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useCasterDirectory } from '@/composables/useCaster'
import { useReady } from '@/composables/useReady'
import { useRealtime } from '@/composables/useRealtime'
import { streamPlatform } from '@/lib/broadcast'
import { weekLabel } from '@/lib/preseason'

/** Public: every league caster, their channel, a player while they're live, and recent casts. */
const { casters, loading, reload } = useCasterDirectory()
const ready = useReady(() => loading.value)
// Going live or ending updates matches: redraw the LIVE badges and players.
useRealtime('casters-page', [{ table: 'matches' }], () => void reload(), 500)

const platformName = (url: string) => {
  const p = streamPlatform(url)
  return p === 'twitch' ? 'Twitch' : p === 'youtube' ? 'YouTube' : p === 'kick' ? 'Kick' : 'Stream'
}
</script>

<template>
  <div>
    <PageHeader art="booth" eyebrow="Broadcasts" title="Casters" description="The people who cast HSL matches. Watch them live here, follow their channels, and catch the replays." />
    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <UiEmptyState v-if="!casters.length" title="No casters yet" description="League casters show up here with their channels and recent casts." />
        <ul v-else class="grid grid-cols-1 gap-6 lg:grid-cols-2">
          <li
            v-for="c in casters"
            :key="c.userId"
            class="chamfer relative flex min-w-0 flex-col gap-4 border bg-surface p-4 sm:p-5"
            :class="c.liveMatchId ? 'texture-crack border-accent [--chamfer-line:var(--color-accent)]' : 'border-line'"
          >
            <div class="flex items-center gap-3">
              <UiAvatar :src="c.avatarUrl" :name="c.name" size="md" />
              <div class="min-w-0 flex-1">
                <h2 class="truncate font-heading text-2xl">{{ c.name }}</h2>
                <p v-if="c.streamUrl" class="text-sm text-muted">{{ platformName(c.streamUrl) }}</p>
              </div>
              <UiBadge v-if="c.liveMatchId" variant="live">Live</UiBadge>
              <UiButton v-if="c.streamUrl" :href="c.streamUrl" size="sm" variant="secondary">Channel</UiButton>
            </div>

            <div v-if="c.liveMatchId && c.liveUrl" class="flex flex-col gap-2">
              <StreamPlayer :url="c.liveUrl" :title="`${c.name} live`" click-to-load />
              <RouterLink :to="`/watch?match=${c.liveMatchId}`" class="link self-start text-sm">Watch with the match details</RouterLink>
            </div>

            <div>
              <h3 class="eyebrow-line mb-2 text-muted">Recent casts</h3>
              <p v-if="!c.recent.length" class="text-sm text-muted">No casts yet.</p>
              <ul v-else class="flex flex-col divide-y divide-line border border-line">
                <li v-for="r in c.recent" :key="r.matchId" class="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2 text-sm">
                  <RouterLink :to="`/matches/${r.matchId}`" class="font-semibold link-hover">{{ r.homeTag }} vs {{ r.awayTag }}</RouterLink>
                  <span v-if="r.homeSeries != null" class="tnum text-muted">{{ r.homeSeries }}–{{ r.awaySeries }}</span>
                  <span class="text-xs text-muted">{{ weekLabel(r.week) }} · <LeagueTime :iso="r.scheduledAt" /></span>
                  <a v-if="r.vodUrl" :href="r.vodUrl" target="_blank" rel="noopener" class="link ml-auto text-xs">Replay</a>
                </li>
              </ul>
            </div>
          </li>
        </ul>
      </UiLoadGate>
    </div>
  </div>
</template>
