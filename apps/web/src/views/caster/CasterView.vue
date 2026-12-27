<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import CastingDeskPanel from '@/components/caster/CastingDeskPanel.vue'
import StreamOverlayCard from '@/components/caster/StreamOverlayCard.vue'
import StreamPlayer from '@/components/broadcast/StreamPlayer.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useCastingDesk } from '@/composables/useBroadcasts'
import { refreshServerMembers, useMyStream, useStatsQueue } from '@/composables/useCaster'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { isStreamUrl } from '@/lib/broadcast'
import { weekLabel } from '@/lib/preseason'

/**
 * Caster section (/caster): casters, Admin and Staff. Desk = your stream channel and your claimed
 * or live matches; Matches = everything to claim this week; Stats = confirmed matches that still
 * need a stat sheet (and flagged sheets).
 */
const auth = useAuthStore()
const toast = useToast()
type Tab = 'desk' | 'matches' | 'stats'
const tab = ref<Tab>('desk')

const stream = useMyStream()
const streamUrl = stream.url
const queue = useStatsQueue()
const queueItems = queue.items
const desk = useCastingDesk(7)
const ready = useReady(() => stream.loading.value || queue.loading.value)

const tabs = computed(() => [
  { value: 'desk' as const, label: 'Desk' },
  { value: 'matches' as const, label: 'Matches' },
  { value: 'stats' as const, label: 'Stats needed', count: queueItems.value.length },
])

// My stream channel.
const streamInput = ref('')
watch(
  () => stream.url.value,
  (v) => (streamInput.value = v ?? ''),
  { immediate: true },
)
const streamError = computed(() => (streamInput.value.trim() && !isStreamUrl(streamInput.value.trim()) ? 'Use an https:// link to Twitch, YouTube or Kick.' : undefined))
const savingStream = ref(false)
async function saveStream() {
  if (streamError.value) return
  savingStream.value = true
  const r = await stream.save(streamInput.value)
  savingStream.value = false
  if (r.ok) toast.success(streamInput.value.trim() ? 'Stream channel saved. It shows on the Casters page.' : 'Stream channel removed.')
  else toast.error(r.message)
}

// My live broadcast, for the preview.
const myLive = computed(() => desk.matches.value.find((m) => m.live && m.url && m.casterId === auth.profile?.id) ?? null)

const refreshing = ref(false)
async function refreshMembers() {
  refreshing.value = true
  const r = await refreshServerMembers()
  refreshing.value = false
  if (r.ok) toast.success(`Member list refreshed (${r.value} people in the server).`)
  else toast.error(r.message)
}
</script>

<template>
  <div>
    <PageHeader
      art="mic"
      eyebrow="Caster section"
      title="Caster"
      description="Claim matches, go live with your own stream, and enter player stats: kills and deaths per player per map. Stats count once the match result is confirmed."
    />
    <div class="flex flex-col gap-6 px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <UiTabs v-model="tab" :tabs="tabs" label="Caster section" hash-sync>
          <div class="pt-6">
            <!-- Desk -->
            <div v-if="tab === 'desk'" class="flex flex-col gap-8">
              <section aria-labelledby="my-stream" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
                <h2 id="my-stream" class="eyebrow-line mb-3 text-muted">My stream channel</h2>
                <form class="flex flex-col gap-3 sm:flex-row sm:items-end" @submit.prevent="saveStream">
                  <div class="flex-1">
                    <UiInput
                      v-model="streamInput"
                      label="Channel link"
                      type="url"
                      placeholder="https://twitch.tv/yourchannel"
                      :error="streamError"
                      autocomplete="off"
                    />
                  </div>
                  <!-- The hint sits under the row so the button lines up with the field. -->
                  <UiButton type="submit" :loading="savingStream" :disabled="Boolean(streamError)">Save</UiButton>
                </form>
                <p v-if="!streamError" class="mt-1.5 text-xs text-muted">Shown on the public Casters page, and filled in when you go live.</p>
              </section>

              <section v-if="myLive" aria-labelledby="my-live" class="flex flex-col gap-3">
                <h2 id="my-live" class="eyebrow-line flex items-center gap-2 text-muted">
                  <UiBadge variant="live">Live</UiBadge> {{ myLive.home.tag }} vs {{ myLive.away.tag }}
                </h2>
                <StreamPlayer :url="myLive.url!" :title="`${myLive.home.tag} vs ${myLive.away.tag}, your stream`" />
              </section>

              <section aria-labelledby="my-matches">
                <h2 id="my-matches" class="eyebrow-line mb-3 text-muted">My matches</h2>
                <CastingDeskPanel only-mine :stream-url="streamUrl" />
              </section>

              <StreamOverlayCard v-if="auth.profile" :user-id="auth.profile.id" />
            </div>

            <!-- Matches to claim -->
            <div v-else-if="tab === 'matches'">
              <p class="mb-4 text-sm text-muted">
                Claim a match so other casters know it's covered. Team-scheduled matches show "Time TBD" until both captains agree on a time.
              </p>
              <CastingDeskPanel :stream-url="streamUrl" />
            </div>

            <!-- Stats needed -->
            <div v-else class="flex flex-col gap-4">
              <div class="flex flex-wrap items-center gap-3">
                <p class="flex-1 text-sm text-muted">
                  Confirmed matches with no stat sheet yet, oldest first. Players can be anyone in the Discord server; if someone is
                  missing from the list, refresh the members.
                </p>
                <UiButton size="sm" variant="ghost" :loading="refreshing" @click="refreshMembers">Refresh members</UiButton>
              </div>
              <UiEmptyState v-if="!queueItems.length" title="All caught up" description="Every confirmed match has a stat sheet." />
              <ul v-else class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
                <li v-for="q in queueItems" :key="q.matchId" class="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3 text-sm">
                  <span class="min-w-48 flex-1">
                    <RouterLink :to="`/matches/${q.matchId}`" class="font-heading text-lg link-hover">{{ q.home.tag }} vs {{ q.away.tag }}</RouterLink>
                    <span class="block text-xs text-muted">{{ weekLabel(q.week) }} · <LeagueTime :iso="q.scheduledAt" /> · {{ q.resultMaps }} maps</span>
                  </span>
                  <UiBadge v-if="q.flagged" class="text-loss">Sheet has {{ q.sheetMaps }} maps</UiBadge>
                  <span v-if="q.claimedBy" class="text-xs text-muted">Caster: {{ q.claimedBy }}</span>
                  <span v-if="q.enteredBy" class="text-xs text-muted">Entered by {{ q.enteredBy }}</span>
                  <UiButton v-if="q.canEdit" size="sm" :to="`/caster/matches/${q.matchId}`">{{ q.flagged ? 'Fix sheet' : 'Enter stats' }}</UiButton>
                  <UiButton v-else size="sm" variant="ghost" :to="`/caster/matches/${q.matchId}`">View</UiButton>
                </li>
              </ul>
            </div>
          </div>
        </UiTabs>
      </UiLoadGate>
    </div>
  </div>
</template>
