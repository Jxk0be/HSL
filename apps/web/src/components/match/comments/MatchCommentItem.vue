<script setup lang="ts">
import { ThumbsDown, ThumbsUp } from 'lucide-vue-next'
import { computed, inject, ref } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import MatchCommentForm from './MatchCommentForm.vue'
import { COMMENTS_KEY } from './context'
import { bodySegments, canReply, COMMENT_MAX_INDENT, type CommentMention, type CommentNode } from '@/lib/matchComments'
import { playerName } from '@/lib/players'
import { roleLabel } from '@/lib/roles'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

defineOptions({ name: 'MatchCommentItem' })
const props = defineProps<{ node: CommentNode }>()
const ctx = inject(COMMENTS_KEY)!
const toast = useToast()
const auth = useAuthStore()

const c = computed(() => props.node)
const segments = computed(() => bodySegments(c.value.body ?? '', c.value.mentions))
const myId = computed(() => auth.user?.id ?? null)
const mentionLink = (m: CommentMention) => (m.kind === 'team' ? `/teams/${m.id}` : m.isPlayer ? `/players/${m.id}` : null)
/** You, or your team. */
const isMine = (m: CommentMention) => (m.kind === 'team' ? auth.team?.id === m.id : m.id === myId.value)
const name = computed(() => (c.value.author ? playerName(c.value.author) : null))
const profileLink = computed(() => (c.value.author?.isPlayer ? `/players/${c.value.author.id}` : null))
const canVote = computed(() => ctx.canWrite.value && !c.value.mine && !c.value.deleted && c.value.author !== null)
const voteTitle = computed(() =>
  canVote.value ? undefined : !ctx.signedIn.value ? 'Sign in to vote' : c.value.mine ? "You can't vote on your own comment" : undefined,
)
const votes = computed(() => [
  { value: 1 as const, label: 'Like', icon: ThumbsUp, count: c.value.likes },
  { value: -1 as const, label: 'Dislike', icon: ThumbsDown, count: c.value.dislikes },
])
async function toggleVote(value: 1 | -1) {
  const r = await ctx.vote(c.value, c.value.myVote === value ? 0 : value)
  if (!r.ok) toast.error(r.message)
}
const replyable = computed(() => canReply(c.value, { signedIn: ctx.signedIn.value, banned: ctx.banned.value }))
const replying = computed(() => ctx.active.value?.kind === 'reply' && ctx.active.value.id === c.value.id)
const editing = computed(() => ctx.active.value?.kind === 'edit' && ctx.active.value.id === c.value.id)
/** Replies are indented up to COMMENT_MAX_INDENT; deeper ones line up and say who they answer. */
const indentReplies = computed(() => c.value.depth < COMMENT_MAX_INDENT)
const flattened = computed(() => c.value.depth > COMMENT_MAX_INDENT && c.value.replyingTo)

const count = (n: CommentNode): number => n.replies.reduce((s, r) => s + 1 + count(r), 0)
const replyCount = computed(() => count(c.value))
const collapsed = ref(false)

const confirming = ref(false)
const busy = ref(false)
async function doDelete() {
  busy.value = true
  const r = await ctx.remove(c.value)
  busy.value = false
  confirming.value = false
  if (!r.ok) toast.error(r.message)
}
async function doRestore() {
  busy.value = true
  const r = await ctx.staffRestore(c.value)
  busy.value = false
  if (r.ok) toast.success('Comment restored.')
  else toast.error(r.message)
}
function open(kind: 'reply' | 'edit') {
  confirming.value = false
  ctx.active.value = { kind, id: c.value.id }
}
const close = () => (ctx.active.value = null)
/** Small text buttons under a comment (44px tall touch rows come from the wrapping line). */
const act =
  'min-h-8 px-1.5 font-semibold text-muted underline-offset-4 hover:text-text hover:underline focus-visible:outline-2 focus-visible:outline-accent disabled:opacity-50'
</script>

<template>
  <li :id="`comment-${c.id}`" class="scroll-mt-24">
    <article
      class="flex gap-3"
      :class="ctx.highlighted.value === c.id ? '-ml-3 border-l-2 border-accent pl-2.5' : ''" :aria-label="c.deleted ? 'Deleted comment' : `Comment by ${name}`">
      <RouterLink v-if="profileLink && c.author" :to="profileLink" class="shrink-0 self-start focus-visible:outline-2 focus-visible:outline-accent" :aria-label="`${name}'s player page`">
        <UiAvatar :src="c.author.avatarUrl" :name="name" size="sm" decorative />
      </RouterLink>
      <UiAvatar v-else-if="c.author" :src="c.author.avatarUrl" :name="name" size="sm" decorative class="self-start" />
      <span v-else class="inline-grid size-8 shrink-0 place-items-center self-start rounded-sm border border-dashed border-line-strong text-faint" aria-hidden="true">–</span>

      <div class="min-w-0 flex-1">
        <p class="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted">
          <template v-if="c.author">
            <RouterLink v-if="profileLink" :to="profileLink" class="link-hover max-w-full truncate text-sm font-semibold text-text">{{ name }}</RouterLink>
            <span v-else class="max-w-full truncate text-sm font-semibold text-text">{{ name }}</span>
            <UiBadge v-if="c.author.teamTag" variant="outline">{{ c.author.teamTag }}</UiBadge>
            <UiBadge v-if="c.author.staffRole" variant="accent">{{ roleLabel(c.author.staffRole) }}</UiBadge>
            <UiBadge v-if="c.mine" variant="outline">You</UiBadge>
            <UiBadge v-if="c.top" variant="accent" title="One of the most liked comments">Top</UiBadge>
          </template>
          <span v-else class="text-sm font-semibold text-faint">{{ c.removedByStaff ? 'Removed' : 'Deleted' }}</span>
          <span aria-hidden="true">·</span>
          <LeagueTime :iso="c.createdAt" />
          <span v-if="c.editedAt" class="italic" :title="`Edited`">(edited)</span>
        </p>
        <p v-if="flattened" class="mt-0.5 text-xs text-faint">Replying to {{ playerName(c.replyingTo!) }}</p>

        <MatchCommentForm
          v-if="editing && c.body !== null"
          class="mt-2"
          :terms="ctx.terms.value"
          :people="ctx.people.value"
          :me-id="ctx.meId.value"
          :season-id="ctx.seasonId.value"
          :match-teams="ctx.matchTeams.value"
          :initial="c.body"
          label="Edit your comment"
          submit-label="Save"
          autofocus
          cancellable
          :save="(body) => ctx.edit(c, body)"
          @done="close"
          @cancel="close"
        />
        <p v-else-if="c.body !== null" class="mt-1 whitespace-pre-line break-words text-sm text-text">
          <template v-for="(seg, i) in segments" :key="i">
            <template v-if="'mention' in seg">
              <RouterLink
                v-if="mentionLink(seg.mention)"
                :to="mentionLink(seg.mention)!"
                class="cursor-pointer rounded-sm px-0.5 font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-accent"
                :class="isMine(seg.mention) ? 'bg-accent/30 text-accent hover:bg-accent/45' : 'bg-accent/15 text-accent hover:bg-accent/30'"
                :title="seg.mention.kind === 'team' ? 'Open team page' : 'Open player page'"
              >{{ seg.text }}</RouterLink>
              <span v-else class="rounded-sm bg-accent/15 px-0.5 font-semibold text-accent">{{ seg.text }}</span>
            </template>
            <template v-else>{{ seg.text }}</template>
          </template>
        </p>
        <div v-else class="mt-1 text-sm italic text-faint">
          <p>{{ c.removedByStaff ? '[removed by staff]' : '[deleted]' }}</p>
          <p v-if="c.removedReason" class="not-italic text-xs text-muted">Reason: {{ c.removedReason }}</p>
          <details v-if="c.removedBody" class="mt-1 not-italic text-xs text-muted">
            <summary class="cursor-pointer">Show the removed text (staff only)</summary>
            <p class="mt-1 whitespace-pre-line break-words border-l-2 border-line-strong pl-2">{{ c.removedBody }}</p>
          </details>
        </div>

        <div v-if="!editing" class="mt-1 flex flex-wrap items-center gap-x-1 text-xs">
          <template v-if="!c.deleted">
            <button
              v-for="v in votes"
              :key="v.value"
              type="button"
              class="inline-flex min-h-8 items-center gap-1 px-1.5 text-xs font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-accent disabled:cursor-default"
              :class="c.myVote === v.value ? 'text-accent' : 'text-muted enabled:hover:text-text'"
              :aria-pressed="canVote ? c.myVote === v.value : undefined"
              :aria-label="`${v.label} (${v.count})`"
              :title="voteTitle"
              :disabled="!canVote"
              @click="toggleVote(v.value)"
            >
              <component :is="v.icon" class="size-3.5" :fill="c.myVote === v.value ? 'currentColor' : 'none'" aria-hidden="true" />
              <span class="tnum">{{ v.count }}</span>
            </button>
            <span class="mx-1 h-3 w-px bg-line-strong" aria-hidden="true" />
          </template>
          <button v-if="replyable && ctx.canWrite.value" type="button" :class="act" @click="open('reply')">Reply</button>
          <template v-if="c.mine && !c.deleted">
            <button v-if="ctx.canWrite.value" type="button" :class="act" @click="open('edit')">Edit</button>
            <template v-if="confirming">
              <span class="px-1 text-muted">Delete it?</span>
              <button type="button" :class="[act, '!text-loss']" :disabled="busy" @click="doDelete">Delete</button>
              <button type="button" :class="act" @click="confirming = false">Keep</button>
            </template>
            <button v-else type="button" :class="act" @click="confirming = true">Delete</button>
          </template>
          <button v-if="ctx.canModerate.value && !c.mine && !c.deleted" type="button" :class="act" @click="ctx.askStaffRemove(c)">Remove</button>
          <button v-if="ctx.canModerate.value && c.removedByStaff" type="button" :class="act" :disabled="busy" @click="doRestore">Restore</button>
          <button
            v-if="replyCount"
            type="button"
            :class="[act, '!text-faint']"
            :aria-expanded="!collapsed"
            :aria-controls="`replies-${c.id}`"
            @click="collapsed = !collapsed"
          >
            {{ collapsed ? `Show ${replyCount} ${replyCount === 1 ? 'reply' : 'replies'}` : `Hide ${replyCount === 1 ? 'reply' : 'replies'}` }}
          </button>
        </div>

        <MatchCommentForm
          v-if="replying"
          class="mt-2"
          :terms="ctx.terms.value"
          :people="ctx.people.value"
          :me-id="ctx.meId.value"
          :season-id="ctx.seasonId.value"
          :match-teams="ctx.matchTeams.value"
          :label="`Reply to ${name}`"
          :placeholder="`Reply to ${name}…`"
          submit-label="Reply"
          autofocus
          cancellable
          :save="(body) => ctx.reply(c, body)"
          @done="close"
          @cancel="close"
        />
      </div>
    </article>

    <ol
      v-if="node.replies.length && !collapsed"
      :id="`replies-${c.id}`"
      class="mt-3 flex flex-col gap-4"
      :class="indentReplies ? 'ml-4 border-l border-line pl-3 sm:pl-4' : ''"
    >
      <MatchCommentItem v-for="r in node.replies" :key="r.id" :node="r" />
    </ol>
  </li>
</template>

