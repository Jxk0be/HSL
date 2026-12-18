<script setup lang="ts">
import { EyeOff } from 'lucide-vue-next'
import RowArt from '@/components/cards/RowArt.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import type { TableSort } from '@/components/ui/types'
import { playerLink, statText, STATS, type LeaderboardRow, type StatKey } from '@/lib/leaderboard'
import { shortGamertag } from '@/lib/players'

/**
 * The player leaderboard. Phones show one number, the stat the board is ranked by, with the rest
 * under the name; from md up every stat has a column that sorts. Rank is the season rank in that
 * stat, so it stays right in a filtered or reversed list.
 */
const props = defineProps<{
  rows: readonly LeaderboardRow[]
  ranks: ReadonlyMap<string, number>
  /** The stat the ranks are for. */
  stat: StatKey
  caption: string
  /** The signed-in player's id, to mark their row. */
  me?: string | null
  /** Admin and Staff: a Hide button per row. */
  canHide?: boolean
}>()
defineEmits<{ hide: [row: LeaderboardRow] }>()
const sort = defineModel<TableSort>('sort', { required: true })
const bans = useTeamBans()

function sortBy(key: string) {
  const text = key === 'name' || key === 'team_tag'
  sort.value = sort.value.key === key ? { key, dir: sort.value.dir === 'asc' ? 'desc' : 'asc' } : { key, dir: text ? 'asc' : 'desc' }
}
const ariaSort = (key: string) => (sort.value.key === key ? (sort.value.dir === 'asc' ? 'ascending' : 'descending') : undefined)
const arrow = (key: string) => (sort.value.key === key ? (sort.value.dir === 'asc' ? '↑' : '↓') : '')
const strong = (key: StatKey) => (props.stat === key ? 'text-lg font-bold text-text' : 'text-sm text-muted')
</script>

<template>
  <div class="chamfer relative overflow-hidden border border-line bg-surface">
    <table class="w-full">
      <caption class="sr-only">{{ caption }}</caption>
      <thead>
        <tr class="border-b border-line">
          <th scope="col" class="eyebrow w-11 py-3 pr-1 pl-3 text-center text-muted sm:w-16 sm:pl-4">#</th>
          <th scope="col" class="px-2 py-1 text-left" :aria-sort="ariaSort('name')">
            <button type="button" class="eyebrow py-2 hover:text-text" :class="sort.key === 'name' ? 'text-text' : 'text-muted'" @click="sortBy('name')">Player <span aria-hidden="true">{{ arrow('name') }}</span></button>
          </th>
          <th scope="col" class="hidden px-2 py-1 text-left md:table-cell" :aria-sort="ariaSort('team_tag')">
            <button type="button" class="eyebrow py-2 hover:text-text" :class="sort.key === 'team_tag' ? 'text-text' : 'text-muted'" @click="sortBy('team_tag')">Team <span aria-hidden="true">{{ arrow('team_tag') }}</span></button>
          </th>
          <th v-for="s in STATS" :key="s.value" scope="col" class="hidden px-2 py-1 text-right md:table-cell lg:px-4" :aria-sort="ariaSort(s.value)">
            <button type="button" class="eyebrow py-2 hover:text-text" :class="sort.key === s.value ? 'text-text' : 'text-muted'" @click="sortBy(s.value)"><span aria-hidden="true">{{ arrow(s.value) }}</span> {{ s.label }}</button>
          </th>
          <th scope="col" class="eyebrow py-3 pr-3 pl-2 text-right text-muted md:hidden">{{ STATS.find((s) => s.value === stat)?.label }}</th>
          <th v-if="canHide" scope="col" class="w-12"><span class="sr-only">Staff</span></th>
        </tr>
      </thead>
      <tbody>
        <tr
          v-for="r in rows"
          :key="r.player_key"
          class="group border-b border-line last:border-b-0 hover:bg-surface-2"
          :class="me && r.user_id === me ? 'bg-surface-2 shadow-[inset_3px_0_0_var(--color-text)]' : ''"
        >
          <td class="tnum py-2 pr-1 pl-3 text-center text-lg font-bold sm:pl-4" :class="(ranks.get(r.player_key) ?? 99) > 3 ? 'text-muted' : ''">{{ ranks.get(r.player_key) }}</td>
          <td class="relative isolate w-full max-w-0 overflow-hidden px-2 py-2">
            <RowArt :card="r.calling_card" :avatar-url="r.avatar_url" />
            <span class="flex min-h-10 items-center gap-3">
              <UiAvatar :src="r.avatar_url" :name="r.name" size="md" decorative />
              <span class="min-w-0 [text-shadow:0_1px_3px_rgb(0_0_0/0.9)]">
                <!-- The tag shares the name's line, so a banned row is as tall as any other. -->
                <span class="flex items-center gap-2">
                  <RouterLink v-if="playerLink(r)" :to="playerLink(r)!" :title="r.name" class="min-w-0 truncate font-heading text-lg leading-tight underline-offset-4 group-hover:underline">{{ shortGamertag(r.name) }}</RouterLink>
                  <span v-else class="min-w-0 truncate font-heading text-lg leading-tight">{{ shortGamertag(r.name) }}</span>
                  <BannedTag :ban="bans.playerBan(r.user_id)" player size="xs" />
                </span>
                <span class="tnum block truncate text-xs text-muted md:hidden">{{ r.team_tag ?? 'No team' }} · {{ r.maps_played }} {{ r.maps_played === 1 ? 'map' : 'maps' }} · {{ r.kills }}–{{ r.deaths }}</span>
                <span v-if="me && r.user_id === me" class="hidden text-xs text-muted md:block">You</span>
                <span v-if="r.incomplete" class="block truncate text-xs text-muted" :title="r.incomplete_reason ?? undefined">Incomplete data<template v-if="r.incomplete_reason">: {{ r.incomplete_reason }}</template></span>
              </span>
            </span>
          </td>
          <td class="hidden px-2 md:table-cell">
            <RouterLink v-if="r.team_id" :to="`/teams/${r.team_id}`" class="ring-focus flex items-center gap-2 text-sm link-hover">
              <TeamLogo :tag="r.team_tag ?? ''" :logo-url="r.team_logo_url" size="sm" decorative />
              <span class="lg:hidden">{{ r.team_tag }}</span>
              <span class="hidden max-w-44 truncate lg:block">{{ r.team_name }}</span>
            </RouterLink>
            <span v-else class="text-sm text-muted">No team</span>
          </td>
          <td v-for="s in STATS" :key="s.value" class="tnum hidden px-2 text-right md:table-cell lg:px-4" :class="strong(s.value)">{{ statText(r, s.value) }}</td>
          <td class="tnum pr-3 pl-2 text-right text-xl font-bold md:hidden">{{ statText(r, stat) }}</td>
          <td v-if="canHide" class="pr-2 text-right">
            <button type="button" class="ring-focus grid size-9 place-items-center text-muted hover:text-text" :aria-label="`Hide ${r.name} from the leaderboards`" title="Hide from the leaderboards" @click="$emit('hide', r)">
              <EyeOff class="size-4" aria-hidden="true" />
            </button>
          </td>
        </tr>
      </tbody>
    </table>
  </div>
</template>
