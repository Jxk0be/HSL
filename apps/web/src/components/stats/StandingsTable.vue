<script setup lang="ts">
import { computed } from 'vue'
import LastFive from './LastFive.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import type { StandingRow } from '@/composables/useStats'
import { useAuthStore } from '@/stores/auth'

/** The standings: each row lit by its team's own logo, with a line under the last playoff spot. */
const props = defineProps<{
  rows: StandingRow[]
  /** Draw the playoff line after this many teams (0 = none). */
  cutoff: number
  caption: string
  /** Just the team, record and win % (the home page). */
  compact?: boolean
}>()
const auth = useAuthStore()
const bans = useTeamBans()
const columns = computed(() => (props.compact ? 4 : 7))
const out = (i: number) => props.cutoff > 0 && i >= props.cutoff
</script>

<template>
  <div class="chamfer relative overflow-hidden border border-line bg-surface">
    <table class="w-full">
      <caption class="sr-only">{{ caption }}</caption>
      <thead>
        <tr class="border-b border-line">
          <th scope="col" class="eyebrow w-10 py-3 pr-1 pl-3 text-center text-muted sm:w-14 sm:pl-4">#</th>
          <th scope="col" class="eyebrow px-2 py-3 text-left text-muted">Team</th>
          <th v-if="!compact" scope="col" class="eyebrow hidden px-3 py-3 text-left text-muted sm:table-cell">Last 5</th>
          <th scope="col" class="eyebrow px-2 py-3 text-right text-muted sm:px-3" title="Series wins and losses">W–L</th>
          <th scope="col" class="eyebrow px-2 py-3 text-right text-muted sm:px-3" :class="compact ? 'pr-3 sm:pr-4' : 'hidden sm:table-cell'" title="Series win percentage: the standings rank by it">Win %</th>
          <th v-if="!compact" scope="col" class="eyebrow hidden px-3 py-3 text-right text-muted md:table-cell" title="Maps won and lost">Maps</th>
          <th v-if="!compact" scope="col" class="eyebrow py-3 pr-3 pl-2 text-right text-muted sm:pr-4 sm:pl-3" title="Map differential">+/-</th>
        </tr>
      </thead>
      <tbody>
        <template v-for="(r, i) in rows" :key="r.team_id">
          <tr v-if="cutoff > 0 && i === cutoff" class="border-b border-line">
            <td :colspan="columns" class="px-4 py-2">
              <span class="flex items-center gap-3 text-xs whitespace-nowrap text-muted">
                <span class="h-px flex-1 bg-line-strong" />Top {{ cutoff }} make the playoffs<span class="h-px flex-1 bg-line-strong" />
              </span>
            </td>
          </tr>
          <tr
            class="group border-b border-line last:border-b-0 hover:bg-surface-2"
            :class="auth.team?.id === r.team_id ? 'bg-surface-2 shadow-[inset_3px_0_0_var(--color-text)]' : ''"
          >
            <td class="tnum py-2 pr-1 pl-3 text-center text-lg font-bold sm:pl-4 sm:text-2xl" :class="out(i) ? 'text-faint' : ''">{{ r.rank }}</td>
            <!-- The name takes what the numbers leave, so the table fits a phone. -->
            <td class="relative isolate w-full max-w-0 overflow-hidden px-2 py-2">
              <span v-if="r.logo_url" class="row-glow pointer-events-none absolute inset-0 -z-10 overflow-hidden" :class="out(i) ? 'opacity-40' : ''" aria-hidden="true">
                <img :src="r.logo_url" alt="" loading="lazy" decoding="async" class="absolute inset-0 size-full scale-150 object-cover opacity-75 blur-2xl saturate-200" />
              </span>
              <RouterLink :to="`/teams/${r.team_id}`" class="ring-focus flex min-h-12 items-center gap-3 sm:gap-4">
                <img v-if="r.logo_url" :src="r.logo_url" alt="" loading="lazy" decoding="async" class="logo-art size-11 shrink-0 object-contain mix-blend-lighten sm:size-12" :class="out(i) ? 'opacity-60' : ''" />
                <span v-else class="grid size-11 shrink-0 place-items-center border border-line-strong font-heading text-sm text-muted sm:size-12" aria-hidden="true">{{ r.tag }}</span>
                <span class="min-w-0">
                  <span class="flex items-baseline gap-2">
                    <span class="truncate font-heading text-lg leading-tight underline-offset-4 group-hover:underline sm:text-xl" :class="out(i) ? 'text-muted' : ''">{{ r.name }}</span>
                    <BannedTag class="self-center" :ban="bans.teamBan(r.team_id)" size="xs" />
                    <span v-if="r.needs_admin_decision" class="text-sm" title="Still tied after every tiebreak; league staff decide the order">*</span>
                  </span>
                  <span v-if="auth.team?.id === r.team_id" class="block text-xs text-muted">Your team</span>
                  <!-- Phones have no room for these two columns, so they sit under the name. -->
                  <span v-if="!compact" class="mt-1 flex items-center gap-2 sm:hidden">
                    <LastFive :results="r.last5" />
                    <span v-if="r.played" class="tnum text-xs text-muted">{{ r.win_pct }}%</span>
                  </span>
                </span>
              </RouterLink>
            </td>
            <td v-if="!compact" class="hidden px-3 sm:table-cell"><LastFive :results="r.last5" /></td>
            <td class="tnum px-2 text-right text-lg font-bold sm:px-3 sm:text-xl">{{ r.wins }}–{{ r.losses }}</td>
            <td class="tnum px-2 text-right text-sm text-muted sm:px-3" :class="compact ? 'pr-3 sm:pr-4' : 'hidden sm:table-cell'">{{ r.played ? `${r.win_pct}%` : '—' }}</td>
            <td v-if="!compact" class="tnum hidden px-3 text-right text-sm text-muted md:table-cell">{{ r.maps_won }}–{{ r.maps_lost }}</td>
            <td v-if="!compact" class="tnum pr-3 pl-2 text-right text-sm font-bold sm:pr-4 sm:pl-3" :class="r.map_diff > 0 ? 'text-win' : r.map_diff < 0 ? 'text-loss' : 'text-muted'">
              {{ r.map_diff > 0 ? `+${r.map_diff}` : r.map_diff }}
            </td>
          </tr>
        </template>
      </tbody>
    </table>
  </div>
</template>

<style scoped>
.row-glow {
  mask-image: linear-gradient(to right, transparent, #000 15%, transparent 75%);
}
/* Soft edges, so a logo on a solid square doesn't read as a box (same as TeamCard). */
.logo-art {
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
</style>
