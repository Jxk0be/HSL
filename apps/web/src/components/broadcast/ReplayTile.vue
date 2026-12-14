<script setup lang="ts">
import UiBadge from '@/components/ui/UiBadge.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import StreamPlayer from './StreamPlayer.vue'
import type { WatchMatch } from '@/composables/useBroadcasts'

/** One replay: the click-to-play tile, the matchup with its score, when it was and who cast it. */
defineProps<{ match: WatchMatch }>()
</script>

<template>
  <div class="flex flex-col gap-2">
    <StreamPlayer :url="match.vodUrl!" :title="`${match.home.tag} vs ${match.away.tag} replay`" :art="match.art" click-to-load />
    <div class="flex items-center justify-between gap-2">
      <RouterLink :to="`/matches/${match.id}`" class="truncate font-medium link-hover">{{ match.home.name }} vs {{ match.away.name }}</RouterLink>
      <UiBadge v-if="match.homeSeries != null && match.awaySeries != null" variant="outline" class="tnum">{{ match.homeSeries }}–{{ match.awaySeries }}</UiBadge>
    </div>
    <p class="text-xs text-muted"><LeagueTime :iso="match.scheduledAt" /><template v-if="match.caster"> · {{ match.caster }}</template></p>
  </div>
</template>
