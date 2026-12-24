<script setup lang="ts">
import { computed, ref } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { useTournamentInviteSearch } from '@/composables/useTournaments'
import { joinedCount, splitEntries, type Tournament, type TournamentEntry, type TournamentPhase } from '@/lib/tournaments'
import { useAuthStore } from '@/stores/auth'

/** Your team in this tournament: who's in, invites (captain), leaving or withdrawing. */
const props = defineProps<{ tournament: Tournament; entry: TournamentEntry; entries: TournamentEntry[]; phase: TournamentPhase; busy: boolean }>()
const emit = defineEmits<{ invite: [userId: string]; remove: [userId: string]; withdraw: [] }>()
const auth = useAuthStore()

const captain = computed(() => props.entry.captain_id === auth.user?.id)
const open = computed(() => props.phase === 'open')
const beforeBracket = computed(() => open.value || props.phase === 'closed')
const spots = computed(() => props.tournament.team_size + props.tournament.max_subs)
const missing = computed(() => Math.max(0, props.tournament.team_size - joinedCount(props.entry)))
const waiting = computed(() => splitEntries(props.entries, props.tournament.max_teams).waitlist.findIndex((e) => e.id === props.entry.id) + 1)
const status = computed(() => {
  if (!beforeBracket.value) return props.entry.seed ? `Seed ${props.entry.seed}.` : "Your team didn't get into the bracket."
  if (missing.value) return open.value ? `You need ${missing.value} more ${missing.value === 1 ? 'player' : 'players'} to take a spot.` : 'Registration closed before your team was full.'
  return waiting.value ? `You're number ${waiting.value} on the waitlist.` : "You're in. Staff make the bracket after registration closes."
})

const query = ref('')
const { results, loading } = useTournamentInviteSearch(() => props.entry.id, query)
function invite(id: string) {
  emit('invite', id)
  query.value = ''
}
/** Leaving or withdrawing asks first. */
const confirming = ref(false)
function confirm() {
  confirming.value = false
  if (captain.value) emit('withdraw')
  else emit('remove', auth.user!.id)
}
</script>

<template>
  <UiCard :accent="open && missing ? 'red' : 'neutral'" title="Your team">
    <div class="flex flex-col gap-4">
      <div class="flex items-center gap-3">
        <TeamLogo :tag="entry.tag" :name="entry.name" :logo-url="entry.logo_url" decorative />
        <div class="min-w-0">
          <p class="truncate font-semibold">{{ entry.name }}</p>
          <p class="text-sm text-muted" role="status">{{ status }}</p>
        </div>
      </div>
      <ul class="divide-y divide-line border-y border-line">
        <li v-for="p in entry.players" :key="p.id" class="flex min-h-12 items-center gap-2.5 py-1.5 text-sm">
          <UiAvatar :src="p.avatar_url" :name="p.name" size="sm" decorative />
          <span class="min-w-0 flex-1 truncate" :class="p.joined ? '' : 'text-muted'">{{ p.name }}</span>
          <UiBadge v-if="p.id === entry.captain_id" variant="accent">Captain</UiBadge>
          <UiBadge v-else-if="!p.joined" variant="outline">Invited</UiBadge>
          <UiButton v-if="captain && open && p.id !== entry.captain_id" size="sm" variant="ghost" :disabled="busy" @click="emit('remove', p.id)">
            {{ p.joined ? 'Remove' : 'Take back' }}<span class="sr-only"> {{ p.name }}</span>
          </UiButton>
        </li>
      </ul>
      <div v-if="captain && open && entry.players.length < spots">
        <UiInput v-model="query" label="Invite a player" placeholder="Activision ID or Discord name" autocomplete="off" />
        <p v-if="query.trim().length >= 2 && !loading && !results.length" class="mt-2 text-xs text-muted">
          Nobody found. They need an HSL account with a finished profile, the right rank, and no team in this tournament yet.
        </p>
        <ul v-if="results.length" class="mt-2 divide-y divide-line border border-line bg-surface-2">
          <li v-for="r in results" :key="r.id" class="flex items-center gap-2.5 px-3 py-2 text-sm">
            <UiAvatar :src="r.avatar_url" :name="r.name" size="xs" decorative />
            <span class="min-w-0 flex-1 truncate">{{ r.name }}</span>
            <UiButton size="sm" variant="secondary" :disabled="busy" @click="invite(r.id)">Invite<span class="sr-only"> {{ r.name }}</span></UiButton>
          </li>
        </ul>
      </div>
      <UiButton v-if="captain ? beforeBracket : open" size="sm" variant="danger" class="self-start" :disabled="busy" @click="confirming = true">
        {{ captain ? 'Withdraw the team' : 'Leave the team' }}
      </UiButton>
    </div>

    <UiModal v-model="confirming" size="sm" :title="captain ? `Withdraw ${entry.name}?` : `Leave ${entry.name}?`">
      <p class="text-sm text-muted">
        {{ captain ? 'The team loses its spot and everyone on it is free to join another one. If you enter again, you go to the back of the line.' : 'The captain can invite you again while registration is open.' }}
      </p>
      <div class="mt-5 flex justify-end gap-2">
        <UiButton variant="ghost" @click="confirming = false">Stay in</UiButton>
        <UiButton variant="danger" @click="confirm">{{ captain ? 'Withdraw' : 'Leave' }}</UiButton>
      </div>
    </UiModal>
  </UiCard>
</template>
