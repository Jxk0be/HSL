<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRoute } from 'vue-router'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiInput from '@/components/ui/UiInput.vue'
import { site } from '@/config/site'
import type { Tournament } from '@/lib/tournaments'
import { useAuthStore } from '@/stores/auth'

/** Enter a team: your league team in one click when you run one, or a new team by name. */
const props = defineProps<{ tournament: Tournament; problem: string | null; busy: boolean }>()
const emit = defineEmits<{ register: [name: string, tag: string]; league: [teamId: string] }>()
const auth = useAuthStore()
const route = useRoute()

const leagueTeam = computed(() => {
  const t = auth.team
  return t && t.status === 'approved' && (t.isCaptain || t.isCoCaptain || t.role === 'manager') ? t : null
})
const another = ref(false)
const name = ref('')
const tag = ref('')
const valid = computed(() => name.value.trim().length >= 2 && name.value.trim().length <= 40 && /^[A-Za-z0-9]{2,5}$/.test(tag.value.trim()))
const others = computed(() => props.tournament.team_size - 1)
</script>

<template>
  <UiCard title="Enter a team" accent="red">
    <template v-if="!auth.isSignedIn">
      <p class="mb-4 text-sm text-muted">Sign in with Discord to enter a team or answer an invite.</p>
      <UiButton variant="accent" block :to="{ path: '/login', query: { redirect: route.fullPath } }">Sign in to enter</UiButton>
    </template>
    <template v-else-if="problem">
      <p class="text-sm">{{ problem }}</p>
      <UiButton v-if="/profile/.test(problem)" class="mt-4" variant="secondary" block to="/profile">Go to my profile</UiButton>
    </template>
    <template v-else>
      <p class="mb-4 text-sm text-muted">
        You'll be the captain.
        <template v-if="others">Invite {{ others }} more {{ others === 1 ? 'player' : 'players' }}. Your spot is safe once they accept.</template>
        <template v-else>It's one player per team, so you're in right away.</template>
      </p>
      <p v-if="tournament.entry_fee" class="mb-4 border border-line bg-surface-2 p-3 text-sm break-words">
        Entry: <span class="font-semibold">{{ tournament.entry_fee }}</span>. {{ site.tournamentPay }}
      </p>
      <div v-if="leagueTeam && !another" class="flex flex-col gap-3">
        <p class="flex items-center gap-3">
          <TeamLogo :tag="leagueTeam.tag" :name="leagueTeam.name" :logo-url="leagueTeam.logo_url" decorative />
          <span class="min-w-0 truncate font-semibold">{{ leagueTeam.name }}</span>
        </p>
        <UiButton variant="accent" block :loading="busy" @click="emit('league', leagueTeam.id)">Enter {{ leagueTeam.tag }}</UiButton>
        <p v-if="others" class="text-xs text-muted">Your league players get an invite. You can change the lineup afterward.</p>
        <UiButton variant="ghost" size="sm" @click="another = true">Enter a different team</UiButton>
      </div>
      <form v-else class="flex flex-col gap-4" @submit.prevent="valid && emit('register', name.trim(), tag.trim())">
        <UiInput v-model="name" label="Team name" required hint="2 to 40 characters" autocomplete="off" />
        <UiInput v-model="tag" label="Tag" required hint="2 to 5 letters or numbers" autocomplete="off" />
        <UiButton type="submit" variant="accent" block :loading="busy" :disabled="!valid">Enter this team</UiButton>
        <UiButton v-if="leagueTeam" variant="ghost" size="sm" @click="another = false">Enter {{ leagueTeam.name }} instead</UiButton>
      </form>
    </template>
  </UiCard>
</template>
