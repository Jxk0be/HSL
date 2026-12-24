<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { formatText, parseScore, scoreKey, scoreOptions, type Tournament, type TournamentEntry, type TournamentMatch } from '@/lib/tournaments'
import { useAuthStore } from '@/stores/auth'

/** The viewer's match right now; captains report the series score here. */
const props = defineProps<{ tournament: Tournament; match: TournamentMatch; entry: TournamentEntry; entries: Map<string, TournamentEntry>; started: boolean; busy: boolean }>()
const emit = defineEmits<{ report: [home: number, away: number] }>()
const auth = useAuthStore()

const home = computed(() => props.entries.get(props.match.home_entry_id ?? ''))
const away = computed(() => props.entries.get(props.match.away_entry_id ?? ''))
const isHome = computed(() => props.match.home_entry_id === props.entry.id)
const opponent = computed(() => (isHome.value ? away.value : home.value))
const captain = computed(() => props.entry.captain_id === auth.user?.id)
const sent = computed(() => (isHome.value ? props.match.home_report : props.match.away_report))
const options = computed(() => scoreOptions(props.match, home.value?.name ?? 'Home', away.value?.name ?? 'Away'))
const pick = ref('')
watch(() => [props.match.id, sent.value?.join('-')], () => (pick.value = sent.value ? scoreKey(sent.value) : ''), { immediate: true })
const status = computed(() => {
  if (props.match.status === 'disputed') return "The two captains sent different scores. Fix yours if it's wrong, or Staff will settle it."
  if (sent.value) return `Your score is in. Waiting for ${opponent.value?.name ?? 'the other team'} to send the same one.`
  if (isHome.value ? props.match.away_reported : props.match.home_reported) return 'The other captain has sent a score. Send yours to settle it.'
  return captain.value ? 'Play the series, then send the score. Both captains have to send the same one.' : 'Your captain sends the score after the series.'
})
function send() {
  const s = parseScore(pick.value)
  if (s) emit('report', s[0], s[1])
}
</script>

<template>
  <UiCard accent="red" eyebrow="Your match" :title="`vs ${opponent?.name ?? 'TBD'}`">
    <p class="text-sm text-muted">
      {{ formatText(match.modes) }}.
      <template v-if="started">{{ status }}</template>
      <template v-else>The tournament starts <LeagueTime :iso="tournament.starts_at" />.</template>
    </p>
    <form v-if="captain && started" class="mt-4 flex flex-col gap-3" @submit.prevent="send">
      <UiSelect v-model="pick" label="Series score" placeholder="Pick the result" :options="options" required />
      <UiButton type="submit" variant="accent" block :loading="busy" :disabled="!pick || (Boolean(sent) && pick === scoreKey(sent!))">
        {{ sent ? 'Change my score' : 'Send the score' }}
      </UiButton>
    </form>
  </UiCard>
</template>
