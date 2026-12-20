<script setup lang="ts">
import { computed, watch } from 'vue'
import { useRoute } from 'vue-router'
import LastFive from '@/components/stats/LastFive.vue'
import RecapBody from '@/components/recap/RecapBody.vue'
import ShareButton from '@/components/recap/ShareButton.vue'
import TeamBanner from '@/components/team/TeamBanner.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import { useTeamRecap } from '@/composables/useRecap'
import { useTeamMapRecords } from '@/composables/useScoutReport'
import { site } from '@/config/site'
import { kd } from '@/lib/playerStats'

const route = useRoute()
const teamId = computed(() => (typeof route.params.teamId === 'string' ? route.params.teamId : null))
const { modes, loading: mapsLoading } = useTeamMapRecords(teamId)
const maps = computed(() => modes.value.flatMap((m) => m.maps.map((x) => ({ name: x.name, mode: m.name, wins: x.theirs.wins, losses: x.theirs.losses }))))
// Load once the map records are in, so the recap is built in one pass.
const { recap, loading, failed } = useTeamRecap(() => (mapsLoading.value ? null : teamId.value), maps)
const ready = useReady(() => mapsLoading.value || loading.value, teamId)
const roster = computed(() =>
  [...(recap.value?.players ?? [])].sort((a, b) => b.maps - a.maps || kd(b.kills, b.deaths) - kd(a.kills, a.deaths)),
)
const title = computed(() => (recap.value ? `${recap.value.team.name}: ${recap.value.season.name} recap` : 'Season recap'))
watch(title, (t) => (document.title = `${t} · ${site.shortName}`), { immediate: true })
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading the recap…" />
    <div v-else-if="!recap" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="No recap here" :description="failed ? 'The recap couldn\'t load. Refresh the page to try again.' : 'This team doesn\'t exist.'">
        <UiButton to="/teams" variant="secondary">Rosters</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <section class="texture-crack relative overflow-hidden border-b border-line bg-surface">
        <img
          v-if="recap.team.logoUrl"
          :src="recap.team.logoUrl"
          alt=""
          aria-hidden="true"
          class="pointer-events-none absolute inset-0 size-full scale-150 object-cover opacity-30 blur-3xl saturate-150"
        />
        <div class="relative mx-auto flex max-w-7xl flex-col gap-6 px-4 py-8 sm:px-6 sm:py-10 lg:flex-row lg:items-center">
          <div class="flex min-w-0 flex-1 items-center gap-5">
            <TeamLogo :tag="recap.team.tag" :name="recap.team.name" :logo-url="recap.team.logoUrl" size="xl" decorative />
            <div class="min-w-0">
              <p class="eyebrow-line text-accent">{{ recap.season.name }} recap{{ recap.running ? ' · so far' : '' }}</p>
              <h1 class="mt-2 truncate font-heading text-4xl leading-none sm:text-6xl">{{ recap.team.name }}</h1>
              <p class="mt-2 flex flex-wrap items-center gap-3 text-muted">
                <span v-if="recap.champion" class="font-semibold text-accent">Champions</span>
                <LastFive v-if="recap.last5.length" :results="recap.last5" />
              </p>
              <div class="mt-3 flex flex-wrap gap-2">
                <ShareButton :title="title" />
                <UiButton :to="`/teams/${recap.team.id}`" variant="secondary" size="sm">Team page</UiButton>
              </div>
            </div>
          </div>
          <TeamBanner v-if="recap.team.bannerUrl" :src="recap.team.bannerUrl" class="chamfer aspect-[5/2] w-full border border-line lg:w-[26rem]" />
        </div>
      </section>

      <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
        <RecapBody :tiles="recap.tiles" :highlights="recap.highlights" />
        <section v-if="roster.length" aria-labelledby="recap-roster" class="chamfer relative border border-line bg-surface">
          <h2 id="recap-roster" class="border-b border-line px-4 py-3 font-heading text-lg leading-tight">Everyone who played</h2>
          <ol>
            <li v-for="p in roster" :key="p.key" class="flex items-center gap-3 border-b border-line px-4 py-2.5 text-sm last:border-b-0">
              <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
              <RouterLink v-if="p.userId" :to="`/recap/${recap.season.id}/player/${p.userId}`" class="min-w-0 flex-1 truncate font-semibold link-hover">{{ p.name }}</RouterLink>
              <span v-else class="min-w-0 flex-1 truncate font-semibold">{{ p.name }}</span>
              <span class="shrink-0 text-xs text-muted"><span class="tnum">{{ p.maps }}</span> maps</span>
              <span class="tnum shrink-0 text-xs text-muted">{{ p.kills }}–{{ p.deaths }}</span>
              <span class="tnum w-12 shrink-0 text-right font-semibold">{{ kd(p.kills, p.deaths).toFixed(2) }}</span>
            </li>
          </ol>
        </section>
        <p class="text-xs text-muted">The whole season; preseason doesn't count. Player names open their own recap.</p>
      </div>
    </template>
  </div>
</template>
