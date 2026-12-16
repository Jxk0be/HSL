<script setup lang="ts">
import { computed, nextTick, provide, ref, toRef, watch } from 'vue'
import { useRoute } from 'vue-router'
import UiButton from '@/components/ui/UiButton.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiModal from '@/components/ui/UiModal.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import MatchCommentForm from './MatchCommentForm.vue'
import MatchCommentItem from './MatchCommentItem.vue'
import { COMMENTS_KEY, type CommentsContext, type MentionPerson, type MentionTeam } from './context'
import { useMatchComments } from '@/composables/useMatchComments'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { playerName } from '@/lib/players'
import { buildThread, liveCount, topLevelUsed, COMMENT_TOP_LEVEL_LIMIT, type MatchComment } from '@/lib/matchComments'

/** Comments on a match page: anyone can read, anyone signed in and not banned can post and reply. */
const props = defineProps<{
  matchId: string
  /** For team @mentions: the match's season and its two teams. */
  seasonId?: string | null
  matchTeams?: MentionTeam[]
  /** Admin, or Staff not on either team (the server re-checks recusal). */
  canModerate: boolean
}>()

const auth = useAuthStore()
const route = useRoute()
const toast = useToast()
const comments = useMatchComments(toRef(props, 'matchId'))
const ready = useReady(() => comments.loading.value)

const thread = computed(() => buildThread(comments.rows.value))
const count = computed(() => liveCount(comments.rows.value))
const used = computed(() => topLevelUsed(comments.rows.value))
const signedIn = computed(() => auth.isSignedIn)
const banned = computed(() => auth.isBanned)
const canWrite = computed(() => signedIn.value && !banned.value)
const limitReason = computed(() =>
  used.value >= COMMENT_TOP_LEVEL_LIMIT
    ? `You've posted ${COMMENT_TOP_LEVEL_LIMIT} comments on this match. You can still reply to others, or delete one of yours to post again.`
    : null,
)
const meId = computed(() => auth.user?.id ?? null)
/** Everyone who has commented here, newest first: offered after a bare "@". */
const people = computed<MentionPerson[]>(() => {
  const seen = new Map<string, MentionPerson>()
  for (const r of [...comments.rows.value].reverse()) {
    const a = r.author
    if (a?.activisionId && !seen.has(a.id)) seen.set(a.id, { id: a.id, activisionId: a.activisionId, name: playerName(a), avatarUrl: a.avatarUrl })
  }
  return [...seen.values()]
})

// A link to one comment (from a notification): scroll to it once the thread is in, and mark it.
const highlighted = ref<string | null>(null)
watch(
  [ready, () => route.hash],
  async ([isReady, hash]) => {
    if (!isReady || !hash.startsWith('#comment-')) return
    await nextTick()
    const el = document.getElementById(hash.slice(1))
    if (!el) return
    el.scrollIntoView({ block: 'center', behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' })
    highlighted.value = hash.slice('#comment-'.length)
  },
  { immediate: true },
)

const signInLink = computed(() => ({ path: '/login', query: { redirect: `${route.path}#comments` } }))

// Staff removal: one modal for the whole thread.
const removing = ref<MatchComment | null>(null)
const removeOpen = computed({
  get: () => removing.value !== null,
  set: (v: boolean) => {
    if (!v) removing.value = null
  },
})
const reason = ref('')
const removeBusy = ref(false)
const removeError = ref<string | null>(null)
async function confirmRemove() {
  const c = removing.value
  if (!c) return
  removeBusy.value = true
  removeError.value = null
  const r = await comments.staffRemove(c.id, reason.value.trim())
  removeBusy.value = false
  if (r.ok) {
    removing.value = null
    toast.success('Comment removed.')
  } else {
    removeError.value = r.message
  }
}

const ctx: CommentsContext = {
  terms: comments.terms,
  people,
  meId,
  seasonId: computed(() => props.seasonId ?? null),
  matchTeams: computed(() => props.matchTeams ?? []),
  highlighted,
  canWrite,
  signedIn,
  banned,
  canModerate: toRef(props, 'canModerate'),
  active: ref(null),
  reply: (parent, body) => comments.post(body, parent.id),
  edit: (c, body) => comments.edit(c.id, body),
  remove: (c) => comments.remove(c.id),
  askStaffRemove: (c) => {
    reason.value = ''
    removeError.value = null
    removing.value = c
  },
  staffRestore: (c) => comments.staffRestore(c.id),
  vote: (c, value) => comments.vote(c.id, value),
}
provide(COMMENTS_KEY, ctx)
</script>

<template>
  <section id="comments" aria-labelledby="comments-title" class="chamfer relative scroll-mt-24 border border-line bg-surface px-4 py-4 sm:px-5">
    <h2 id="comments-title" class="eyebrow-line text-muted">
      Comments<span v-if="ready && count" class="tnum ml-2 normal-case tracking-normal text-faint">{{ count }}</span>
    </h2>

    <div class="mt-3">
      <MatchCommentForm
        v-if="canWrite"
        :terms="comments.terms.value"
        :people="people"
        :me-id="meId"
        :season-id="props.seasonId ?? null"
        :match-teams="props.matchTeams ?? []"
        label="Add a comment"
        placeholder="Call it, trash talk it, break it down."
        submit-label="Post comment"
        :blocked-reason="limitReason"
        :save="(body) => comments.post(body)"
      />
      <p v-else-if="banned" class="text-sm text-muted">You can't comment while you're banned.</p>
      <div v-else class="flex flex-wrap items-center gap-3 border border-dashed border-line-strong px-3 py-3 text-sm text-muted">
        <span>Sign in with Discord to comment and reply.</span>
        <UiButton size="sm" variant="secondary" :to="signInLink">Sign in</UiButton>
      </div>
    </div>

    <UiLoadGate :ready="ready" size="panel" label="Loading comments…" class="mt-5">
      <p v-if="comments.failed.value" class="text-sm text-muted">
        Comments couldn't be loaded.
        <button type="button" class="link" @click="comments.reload()">Try again</button>
      </p>
      <p v-else-if="!thread.length" class="text-sm text-faint">No comments yet. {{ canWrite ? 'Start the conversation.' : '' }}</p>
      <ol v-else class="flex flex-col gap-5">
        <MatchCommentItem v-for="n in thread" :key="n.id" :node="n" />
      </ol>
    </UiLoadGate>

    <UiModal v-model="removeOpen" title="Remove comment" description="It shows as “[removed by staff]” and still counts toward its author's 3-comment limit. You can restore it later." size="sm">
      <form id="remove-comment-form" class="flex flex-col gap-3 text-sm" @submit.prevent="confirmRemove">
        <blockquote v-if="removing?.body" class="max-h-32 overflow-y-auto whitespace-pre-line break-words border-l-2 border-line-strong pl-3 text-muted">{{ removing.body }}</blockquote>
        <label class="flex flex-col gap-1.5">
          <span class="font-medium">Reason <span class="font-normal text-muted">(public)</span></span>
          <textarea v-model="reason" rows="2" maxlength="300" required class="border border-line-strong bg-surface-2 px-3 py-2 focus-visible:outline-2 focus-visible:outline-accent" />
        </label>
        <p v-if="removeError" class="text-loss" role="alert">{{ removeError }}</p>
        <PublicLogNotice />
      </form>
      <template #footer>
        <UiButton variant="ghost" @click="removeOpen = false">Cancel</UiButton>
        <UiButton type="submit" form="remove-comment-form" variant="danger" :loading="removeBusy" :disabled="reason.trim().length < 3">Remove comment</UiButton>
      </template>
    </UiModal>
  </section>
</template>
