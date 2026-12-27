<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { onBeforeRouteLeave } from 'vue-router'
import { Check, Circle } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import AnswerBox from '@/components/application/AnswerBox.vue'
import RankProofRow from '@/components/application/RankProofRow.vue'
import { useReady } from '@/composables/useReady'
import { useTeamApplication } from '@/composables/useTeamApplication'
import { useToast } from '@/composables/useToast'
import {
  applicationState,
  canSubmit,
  checklist,
  noSignals,
  QUESTIONS,
  QUIZ,
  readSignals,
  type ProofKind,
  type Answers,
  type QuestionKey,
  type QuizKey,
} from '@/lib/teamApplication'

/** The team application: one per pending team, written by its captain or manager, saved as they type. */
const toast = useToast()
const app = useTeamApplication()
const { application, loading, failed, busy, proofUrls } = app
const ready = useReady(() => loading.value)
const state = computed(() => (application.value ? applicationState(application.value) : null))
const writing = computed(() => {
  const a = application.value
  return Boolean(a?.mine && (a.status === 'draft' || a.status === 'changes'))
})

// The form, filled from the saved application each time one loads.
const answers = ref<Answers>({})
const quiz = ref<Partial<Record<QuizKey, string>>>({})
const signals = reactive(noSignals())
const ranksConfirmed = ref(false)
const showProblems = ref(false)
watch(
  application,
  (a) => {
    if (!a || !writing.value) return
    answers.value = { ...a.answers }
    quiz.value = { ...a.quiz }
    Object.assign(signals, readSignals(a.signals))
  },
  { immediate: true },
)

// Autosave: a second after the last change, one save at a time.
const saveState = ref<'saved' | 'pending' | 'saving' | 'failed'>('saved')
const saveError = ref<string | null>(null)
let timer: ReturnType<typeof setTimeout> | undefined
let running: Promise<void> | null = null
function changed() {
  saveState.value = 'pending'
  clearTimeout(timer)
  timer = setTimeout(() => void flush(), 1000)
}
async function saveNow() {
  saveState.value = 'saving'
  const r = await app.save({ ...answers.value }, { ...quiz.value }, { ...signals })
  saveError.value = r.ok ? null : r.message
  // Typed more meanwhile: that change set 'pending' and started its own timer.
  if (saveState.value === 'saving') saveState.value = r.ok ? 'saved' : 'failed'
}
/** Saves whatever isn't saved yet. False when it didn't work. */
async function flush(): Promise<boolean> {
  clearTimeout(timer)
  if (running) await running
  if (saveState.value === 'saved' || !writing.value) return true
  running = saveNow()
  await running
  running = null
  return saveError.value === null
}
function setAnswer(key: QuestionKey, text: string) {
  answers.value = { ...answers.value, [key]: text }
  changed()
}
function setQuiz(key: QuizKey, value: string) {
  quiz.value = { ...quiz.value, [key]: value }
  changed()
}
function pasted() {
  signals.pastes++
  changed()
}
function burst(chars: number) {
  signals.bursts++
  signals.burst_chars += chars
  changed()
}
function spent(seconds: number) {
  if (!seconds) return
  signals.seconds += seconds
  changed()
}
const onHide = () => {
  if (document.visibilityState === 'hidden') void flush()
}
const onUnload = (e: BeforeUnloadEvent) => {
  if (saveState.value !== 'saved' && writing.value) e.preventDefault()
}
document.addEventListener('visibilitychange', onHide)
window.addEventListener('beforeunload', onUnload)
onBeforeUnmount(() => {
  document.removeEventListener('visibilitychange', onHide)
  window.removeEventListener('beforeunload', onUnload)
})
onBeforeRouteLeave(async () => (await flush()) || window.confirm("Your last answers weren't saved. Leave anyway?"))

const uploading = ref<string | null>(null)
const proofErrors = ref<Record<string, string | null>>({})
async function upload(userId: string, kind: ProofKind, url: string, file: File) {
  uploading.value = userId
  const r = await app.addProof(userId, kind, url, file)
  uploading.value = null
  proofErrors.value = { ...proofErrors.value, [userId]: r.ok ? null : r.message }
}

const draft = computed(() => ({
  questions: application.value?.questions ?? [],
  answers: answers.value,
  quiz: quiz.value,
  players: application.value?.players ?? [],
  playersNeeded: application.value?.players_needed ?? 0,
  ranksConfirmed: ranksConfirmed.value,
}))
const items = computed(() => checklist(draft.value))

const takeOverOpen = ref(false)
async function start(takeOver = false) {
  const r = await app.start(takeOver)
  takeOverOpen.value = false
  if (!r.ok) toast.error(r.message)
  await app.reload()
}
async function submit() {
  showProblems.value = true
  if (!canSubmit(draft.value)) return toast.error('Something is still missing. Check the list.')
  if (!(await flush())) return toast.error(saveError.value ?? 'Your answers could not be saved. Please try again.')
  const r = await app.submit(ranksConfirmed.value)
  if (!r.ok) {
    toast.error(r.message)
    // The roster may have changed since the page loaded.
    return app.reload()
  }
  toast.success('Application sent.')
  await app.reload()
  window.scrollTo({ top: 0 })
}
const SAVE_TEXT = { saved: 'All answers saved', pending: 'Saving…', saving: 'Saving…', failed: 'Not saved' }
</script>

<template>
  <div>
    <PageHeader
      art="interview"
      :eyebrow="application ? `${application.season} · ${application.team_name}` : 'Captain'"
      title="Team application"
      :pending="!ready"
      :description="application ? 'Show League Staff who runs this team. They usually answer within 24 to 48 hours.' : undefined"
    >
      <template #actions><UiButton to="/my-team" variant="secondary" size="sm">My Team</UiButton></template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" label="Loading your application…" />
      <UiEmptyState v-else-if="failed && !application" title="The application didn't load" description="Check your connection and try again.">
        <UiButton variant="secondary" @click="app.reload()">Try again</UiButton>
      </UiEmptyState>
      <UiEmptyState
        v-else-if="!application || !state"
        title="No application to fill out"
        description="It's for the captain or the manager of a team that is waiting for approval."
      >
        <UiButton to="/my-team" variant="secondary">My Team</UiButton>
      </UiEmptyState>

      <!-- Not writing: start it, take it over, or wait. -->
      <section
        v-else-if="!writing"
        class="chamfer texture-crack relative max-w-3xl border border-line bg-surface p-6"
        :class="state.todo ? 'card-accent' : ''"
      >
        <h2 class="font-heading text-3xl leading-tight">{{ state.title }}</h2>
        <p class="mt-2 text-muted">{{ state.text }}</p>
        <p v-if="application.status === 'submitted' && application.submitted_at" class="mt-2 text-sm text-muted">
          Sent by {{ application.writer }}, <LeagueTime :iso="application.submitted_at" />. The answer comes as a notification and a Discord DM.
        </p>
        <template v-if="application.status === 'none' && !application.players_needed">
          <ul class="mt-5 flex list-disc flex-col gap-1.5 pl-5 text-sm text-muted marker:text-accent">
            <li>{{ application.questions.length }} written questions and a 3-question rules check. It saves as you type.</li>
            <li>A rank screenshot for every player who has no stats in HSL yet.</li>
            <li>Write it yourself: pasting is off. Staff look at effort and how you think, not spelling.</li>
            <li>One person fills it out for the whole team, either the captain or the manager.</li>
          </ul>
          <UiButton variant="accent" class="mt-6" :loading="busy" @click="start()">Start the application</UiButton>
        </template>
        <UiButton
          v-else-if="application.status === 'draft' || application.status === 'changes'"
          variant="secondary"
          class="mt-6"
          @click="takeOverOpen = true"
        >
          Take it over
        </UiButton>
      </section>

      <form v-else class="grid grid-cols-1 items-start gap-6 lg:grid-cols-[1fr_20rem]" novalidate @submit.prevent="submit">
        <div class="flex min-w-0 flex-col gap-10">
          <div v-if="application.status === 'changes'" role="status" class="chamfer card-accent relative border border-line bg-surface p-5">
            <p class="eyebrow-line text-accent">Staff need more</p>
            <p class="mt-2 whitespace-pre-line [overflow-wrap:anywhere]">{{ application.review_note }}</p>
          </div>

          <section aria-labelledby="app-ranks">
            <h2 id="app-ranks" class="font-heading text-3xl">Your players' ranks</h2>
            <p class="mt-1 max-w-3xl text-sm text-muted">
              These come from each player's profile. If one is wrong, that player fixes it on My Profile. Players with no HSL stats need a
              screenshot: their rank in the current CoD, or their most recent one, or else their CMG or Console Kings page with a link to it.
            </p>
            <ul class="chamfer relative mt-4 divide-y divide-line border border-line bg-surface">
              <RankProofRow
                v-for="p in application.players"
                :key="p.user_id"
                :player="p"
                :image="p.proof ? proofUrls[p.proof.path] : undefined"
                :uploading="uploading === p.user_id"
                :error="proofErrors[p.user_id]"
                @upload="(kind, url, file) => upload(p.user_id, kind, url, file)"
              />
            </ul>
            <UiCheckbox
              v-model="ranksConfirmed"
              class="mt-4"
              label="I checked with my players, and every rank above is right"
              :error="showProblems && !ranksConfirmed ? 'Check the ranks, then tick this.' : undefined"
            />
          </section>

          <section aria-labelledby="app-questions">
            <h2 id="app-questions" class="font-heading text-3xl">In your own words</h2>
            <p class="mt-1 max-w-3xl text-sm text-muted">There are no trick questions. Say what you would really do.</p>
            <div class="mt-5 flex flex-col gap-7">
              <div v-for="(q, i) in application.questions" :key="q">
                <AnswerBox
                  :model-value="answers[q] ?? ''"
                  :number="i + 1"
                  :label="QUESTIONS[q].label"
                  :show-problem="showProblems"
                  @update:model-value="(v) => setAnswer(q, v ?? '')"
                  @blocked="pasted"
                  @burst="burst"
                  @time="spent"
                />
                <p v-if="q === 'division' && application.division" class="mt-1 text-xs text-muted">
                  Your team asked for {{ application.division }}.
                </p>
              </div>
            </div>
          </section>

          <section aria-labelledby="app-quiz">
            <h2 id="app-quiz" class="font-heading text-3xl">Rules check</h2>
            <p class="mt-1 text-sm text-muted">
              The answers are in the <RouterLink to="/rules" target="_blank" class="link">rulebook</RouterLink>.
            </p>
            <div class="mt-5 grid grid-cols-1 gap-6 md:grid-cols-3">
              <fieldset v-for="q in QUIZ" :key="q.key">
                <legend class="text-sm font-semibold text-text">{{ q.label }}</legend>
                <div class="mt-3 flex flex-col gap-2">
                  <label
                    v-for="o in q.options"
                    :key="o.value"
                    class="flex cursor-pointer items-center gap-3 border px-3 py-2.5 text-sm transition-colors"
                    :class="quiz[q.key] === o.value ? 'border-text bg-surface-2' : 'border-line bg-surface hover:border-line-strong'"
                  >
                    <input
                      type="radio"
                      class="accent-[var(--color-text)]"
                      :name="`quiz-${q.key}`"
                      :checked="quiz[q.key] === o.value"
                      @change="setQuiz(q.key, o.value)"
                    />
                    {{ o.label }}
                  </label>
                </div>
                <p v-if="showProblems && !quiz[q.key]" class="mt-2 text-xs text-loss">Pick an answer.</p>
              </fieldset>
            </div>
          </section>
        </div>

        <aside class="chamfer relative border border-line bg-surface p-5 lg:sticky lg:top-20" aria-label="Progress">
          <h2 class="font-heading text-xl">Before you send it</h2>
          <ul class="mt-3 flex flex-col gap-2 text-sm">
            <li v-for="i in items" :key="i.key" class="flex items-center gap-2.5" :class="i.done ? 'text-text' : 'text-muted'">
              <component :is="i.done ? Check : Circle" class="size-4 shrink-0" :class="i.done ? 'text-win' : 'text-faint'" aria-hidden="true" />
              {{ i.label }}<span class="sr-only">{{ i.done ? ' (done)' : ' (not done)' }}</span>
            </li>
          </ul>
          <UiButton type="submit" variant="accent" class="mt-5 w-full" :loading="busy">Send application</UiButton>
          <p class="mt-3 text-xs" :class="saveState === 'failed' ? 'text-loss' : 'text-muted'" role="status">
            {{ SAVE_TEXT[saveState] }}<template v-if="saveState === 'failed'">
              . {{ saveError }} <button type="button" class="link" @click="flush()">Try again</button>
            </template>
          </p>
          <p class="mt-2 text-xs text-muted">
            You can't change it after sending, unless Staff ask for more. Only League Staff can read it.
          </p>
        </aside>
      </form>
    </div>

    <UiModal v-model="takeOverOpen" title="Take over the application?" size="sm">
      <p class="text-sm text-muted">
        The answers {{ application?.writer ?? 'the other person' }} wrote are deleted and you start from blank ones. Rank screenshots stay.
        This can't be undone.
      </p>
      <template #footer>
        <UiButton variant="ghost" @click="takeOverOpen = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="busy" @click="start(true)">Take it over</UiButton>
      </template>
    </UiModal>
  </div>
</template>
