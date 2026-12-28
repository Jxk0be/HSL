<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import ScrimCard from '@/components/scrims/ScrimCard.vue'
import ScrimPostModal from '@/components/scrims/ScrimPostModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useRecusal } from '@/composables/useAdmin'
import { useReady } from '@/composables/useReady'
import { useScrims } from '@/composables/useScrims'
import { useToast } from '@/composables/useToast'
import { site } from '@/config/site'
import { postingBlocked, scrimDivisions, splitScrims, type Scrim } from '@/lib/scrims'
import { formatLocalTime } from '@/lib/time'
import { useAuthStore } from '@/stores/auth'

/** /scrims: practice matches between league teams. Post one, accept one, or call yours off. */
const auth = useAuthStore()
const toast = useToast()
const { isRecused } = useRecusal()
const { board, loading, error, busy, now, reload, post, accept, cancel, remove } = useScrims()
const ready = useReady(() => loading.value)

const division = ref('')
const divisions = computed(() => scrimDivisions(board.value))
const divisionTabs = computed(() => (divisions.value.length ? [{ value: '', label: 'All divisions' }, ...divisions.value] : []))
// A filter whose last scrim left the page would hide everything.
const activeDivision = computed(() => (divisions.value.some((d) => d.value === division.value) ? division.value : ''))
const lists = computed(() => splitScrims(board.value, activeDivision.value, now.value))
const blocked = computed(() => postingBlocked(lists.value.mine))

const channelUrl = (s: Scrim) => (s.channel_id && site.discordGuildId ? `https://discord.com/channels/${site.discordGuildId}/${s.channel_id}` : null)
const upcoming = (s: Scrim) => Date.parse(s.starts_at) > now.value
const canRemove = (s: Scrim) => auth.isAdmin && !isRecused(s.team.id, s.opponent?.id)

const posting = ref(false)
const postError = ref<string | null>(null)
function openPost() {
  postError.value = null
  posting.value = true
}
async function submitPost(when: Date, bestOf: number, note: string) {
  const r = await post(when, bestOf, note)
  if (!r.ok) return void (postError.value = r.message)
  posting.value = false
  toast.success('Your scrim is up, here and in #scrims.')
}

// Accept, call off and take down all ask first. The scrim is kept while the window closes.
type Ask = 'accept' | 'cancel' | 'remove'
const ask = ref<Ask>('accept')
const asked = ref<Scrim | null>(null)
const asking = ref(false)
const reason = ref('')
function open(what: Ask, s: Scrim) {
  ask.value = what
  asked.value = s
  reason.value = ''
  asking.value = true
}
const copy = computed(() => {
  const s = asked.value
  const when = s ? formatLocalTime(s.starts_at) : ''
  if (ask.value === 'accept') {
    return { title: 'Accept this scrim?', text: `${s?.team.name}, ${when}, best of ${s?.best_of}. Both teams get a private Discord channel.`, no: 'Not now', yes: 'Accept', done: "It's yours. Your private channel opens on Discord in a few seconds." }
  }
  if (ask.value === 'remove') {
    return { title: 'Take this scrim down?', text: 'It leaves the site and Discord, and the teams are told why. The reason is public in the audit log.', no: 'Keep it', yes: 'Take down', done: 'The scrim was taken down.' }
  }
  return s?.status === 'set'
    ? { title: 'Call this scrim off?', text: `${when}. The other team is told right away.`, no: 'Keep it', yes: 'Call it off', done: 'The scrim is off, and the other team was told.' }
    : { title: 'Take your post down?', text: `${when}. It leaves this page and #scrims.`, no: 'Keep it', yes: 'Take down', done: 'Your post is down.' }
})
async function confirm() {
  const s = asked.value
  if (!s || busy.value) return
  const r = await (ask.value === 'accept' ? accept(s.id) : ask.value === 'cancel' ? cancel(s.id) : remove(s.id, reason.value.trim()))
  asking.value = false
  if (r.ok) toast.success(copy.value.done)
  else toast.error(r.message)
}
</script>

<template>
  <div>
    <PageHeader art="scrim" eyebrow="Play" title="Scrims" description="Practice matches between league teams. Nothing here counts toward standings, stats or XP.">
      <template v-if="ready && board.can_manage" #actions>
        <UiButton variant="accent" :disabled="Boolean(blocked)" @click="openPost">Post a scrim</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" label="Loading scrims…" />
      <UiEmptyState v-else-if="error" title="The scrims didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="reload()">Try again</UiButton>
      </UiEmptyState>
      <template v-else>
        <p v-if="!board.can_manage" class="text-sm text-muted">
          <template v-if="!auth.isSignedIn"><RouterLink to="/login" class="link">Log in with Discord</RouterLink> to post or accept a scrim for your team.</template>
          <template v-else-if="board.team_id">Your captain, co-captains or manager post and accept scrims for your team.</template>
          <template v-else>Captains, co-captains and managers of approved teams post and accept scrims.</template>
        </p>
        <p v-else-if="blocked" class="text-sm text-muted">{{ blocked }}</p>

        <section v-if="lists.mine.length" aria-labelledby="scrims-mine">
          <h2 id="scrims-mine" class="eyebrow-line mb-3 text-muted">Your team</h2>
          <ul class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
            <li v-for="s in lists.mine" :key="s.id">
              <ScrimCard :scrim="s">
                <UiButton v-if="board.can_manage && upcoming(s)" size="sm" variant="ghost" @click="open('cancel', s)">
                  {{ s.status === 'set' ? 'Call it off' : 'Take down' }}
                </UiButton>
                <UiButton v-if="channelUrl(s)" size="sm" variant="secondary" :href="channelUrl(s)!">Open the channel</UiButton>
              </ScrimCard>
            </li>
          </ul>
        </section>

        <section aria-labelledby="scrims-open">
          <h2 id="scrims-open" class="eyebrow-line mb-3 text-muted">Looking for a scrim</h2>
          <UiTabs v-if="divisionTabs.length" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" class="mb-4" />
          <ul v-if="lists.open.length" class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
            <li v-for="s in lists.open" :key="s.id">
              <ScrimCard :scrim="s">
                <UiButton v-if="canRemove(s)" size="sm" variant="ghost" @click="open('remove', s)">Take down<span class="sr-only"> {{ s.team.name }}'s post</span></UiButton>
                <template v-if="board.can_manage">
                  <p v-if="s.problem" class="w-full text-sm text-muted">{{ s.problem }}</p>
                  <UiButton v-else size="sm" @click="open('accept', s)">Accept<span class="sr-only"> {{ s.team.name }}'s scrim</span></UiButton>
                </template>
              </ScrimCard>
            </li>
          </ul>
          <UiEmptyState
            v-else
            title="No other team is looking right now"
            :description="board.can_manage ? 'Post a time and the first team to accept gets it.' : 'New posts show up here and in #scrims on Discord.'"
          >
            <UiButton v-if="board.can_manage && !blocked" variant="secondary" @click="openPost">Post a scrim</UiButton>
          </UiEmptyState>
        </section>

        <section v-if="lists.set.length" aria-labelledby="scrims-set">
          <h2 id="scrims-set" class="eyebrow-line mb-3 text-muted">Set</h2>
          <ul class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
            <li v-for="s in lists.set" :key="s.id">
              <ScrimCard :scrim="s">
                <UiButton v-if="canRemove(s) && upcoming(s)" size="sm" variant="ghost" @click="open('remove', s)">Take down<span class="sr-only"> {{ s.team.name }}'s scrim</span></UiButton>
              </ScrimCard>
            </li>
          </ul>
        </section>
      </template>
    </div>

    <ScrimPostModal v-model="posting" :mine="lists.mine" :now="now" :busy="busy" :server-error="postError" @submit="submitPost" />
    <UiModal v-model="asking" size="sm" :title="copy.title" :description="copy.text">
      <UiInput v-if="ask === 'remove'" v-model="reason" label="Reason" hint="3 to 300 characters." required autocomplete="off" />
      <template #footer>
        <UiButton variant="ghost" :disabled="busy" @click="asking = false">{{ copy.no }}</UiButton>
        <UiButton :variant="ask === 'accept' ? 'primary' : 'danger'" :loading="busy" :disabled="ask === 'remove' && reason.trim().length < 3" @click="confirm">{{ copy.yes }}</UiButton>
      </template>
    </UiModal>
  </div>
</template>
