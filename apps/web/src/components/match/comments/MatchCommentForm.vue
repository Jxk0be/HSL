<script setup lang="ts">
import { computed, nextTick, onMounted, ref, useId, useTemplateRef, watch } from 'vue'
import { useEventListener } from '@vueuse/core'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import type { BlockedTerm } from '@/lib/commentFilter'
import { commentProblem, draftSegments, insertMention, mentionHandle, mentionOptions, mentionQueryAt, COMMENT_MAX_LENGTH, type MentionOption } from '@/lib/matchComments'
import { scorePlayer, scoreTeam } from '@/lib/siteSearch'
import { useSiteSearch } from '@/composables/useSiteSearch'
import type { CommentResult } from '@/composables/useMatchComments'
import type { MentionPerson, MentionTeam } from './context'

/**
 * The comment box: post, reply or edit. Checks length and language as you type (the server
 * re-checks) and suggests players after "@" (arrows to move, Enter or Tab to pick, Esc to close).
 */
const props = withDefaults(
  defineProps<{
    terms: BlockedTerm[]
    submitLabel: string
    label: string
    placeholder?: string
    initial?: string
    autofocus?: boolean
    cancellable?: boolean
    /** Shown instead of the box's own buttons being usable (e.g. the 3-comment limit). */
    blockedReason?: string | null
    /** People in the thread, offered after a bare "@". */
    people?: MentionPerson[]
    /** The viewer, never offered. */
    meId?: string | null
    /** The match's season (its teams can be @mentioned by tag) and its two teams (offered first). */
    seasonId?: string | null
    matchTeams?: MentionTeam[]
    save: (body: string) => Promise<CommentResult>
  }>(),
  { initial: '', placeholder: '', people: () => [], meId: null, seasonId: null, matchTeams: () => [] },
)
const emit = defineEmits<{ done: []; cancel: [] }>()

const id = useId()
const body = ref(props.initial)
const busy = ref(false)
const serverError = ref<string | null>(null)
const box = useTemplateRef<HTMLTextAreaElement>('box')
onMounted(() => {
  if (props.autofocus) box.value?.focus()
})

const length = computed(() => body.value.trim().length)
/** Only problems worth showing while typing (an empty box isn't one yet). */
const problem = computed(() => (body.value.trim() ? commentProblem(body.value, props.terms) : null))
const unchanged = computed(() => props.initial !== '' && body.value.trim() === props.initial.trim())
const disabled = computed(() => !body.value.trim() || Boolean(problem.value) || Boolean(props.blockedReason) || unchanged.value)

// ---- @mention suggestions ----
const search = useSiteSearch()
const mention = ref<{ start: number; query: string } | null>(null)
const active = ref(0)
const allIds = computed(() => (search.index.value?.players ?? []).map((p) => p.activisionId))
/** The season's teams: from the search index, else the match's own two. */
const seasonTeams = computed<MentionTeam[]>(() => {
  const fromIndex = (search.index.value?.teams ?? []).filter((t) => t.seasonId === props.seasonId)
  return fromIndex.length ? fromIndex : props.matchTeams
})
const tags = computed(() => seasonTeams.value.map((t) => t.tag))
const teamOption = (t: MentionTeam, score: number): MentionOption => ({ kind: 'team', id: t.id, name: t.name, handle: t.tag, imageUrl: t.logoUrl, score })
const playerOption = (p: MentionPerson, score: number): MentionOption => ({
  kind: 'player',
  id: p.id,
  name: p.name,
  handle: mentionHandle(p.activisionId, allIds.value, tags.value),
  imageUrl: p.avatarUrl,
  score,
})
const suggestions = computed<MentionOption[]>(() => {
  const m = mention.value
  if (!m) return []
  if (!m.query) {
    // A bare "@": the two teams playing, then people in the thread.
    return mentionOptions([
      ...props.matchTeams.map((t) => teamOption(t, 2)),
      ...props.people.filter((p) => p.id !== props.meId).map((p) => playerOption(p, 1)),
    ])
  }
  const teams = seasonTeams.value.map((t) => teamOption(t, scoreTeam(m.query, t))).filter((o) => o.score > 0)
  const players = (search.index.value?.players ?? [])
    .filter((p) => p.activisionId && p.id !== props.meId)
    .map((p) => ({ p, score: scorePlayer(m.query, p) }))
    .filter((r) => r.score > 0)
    .map(({ p, score }) => playerOption({ id: p.id, activisionId: p.activisionId!, name: p.name, avatarUrl: p.avatarUrl }, score))
  return mentionOptions([...teams, ...players])
})
const listOpen = computed(() => suggestions.value.length > 0)

// Every handle that @mentions someone: the season's team tags and every player's short name and ID.
const knownHandles = computed(() => {
  const set = new Set(tags.value.map((t) => t.toLowerCase()))
  for (const p of search.index.value?.players ?? []) {
    if (!p.activisionId) continue
    set.add(p.activisionId.toLowerCase())
    set.add(p.activisionId.replace(/#\d+$/, '').toLowerCase())
  }
  for (const p of props.people) set.add(p.activisionId.replace(/#\d+$/, '').toLowerCase())
  return set
})
const drawn = computed(() => draftSegments(body.value, (h) => knownHandles.value.has(h)))
const mirror = useTemplateRef<HTMLElement>('mirror')
function syncScroll() {
  if (mirror.value && box.value) mirror.value.scrollTop = box.value.scrollTop
}
// Load the player list as soon as the box shows an @, so mentions light up straight away.
watch(
  () => body.value.includes('@'),
  (has) => {
    if (has) void search.prepare()
  },
  { immediate: true },
)

// The list floats over the page (a card's clipped corner would cut it off): above the box, like a
// chat app, or below it when there's no room above. Never taller than five rows, so no scrolling.
const listEl = useTemplateRef<HTMLElement>('list')
const listStyle = ref<Record<string, string>>({ visibility: 'hidden' })
function place() {
  const el = box.value
  if (!el || !listOpen.value) return
  const r = el.getBoundingClientRect()
  const width = Math.min(r.width, 384)
  const height = listEl.value?.offsetHeight ?? 0
  const above = r.top - height - 6 >= 8
  listStyle.value = {
    left: `${Math.max(8, r.left)}px`,
    width: `${width}px`,
    top: above ? `${r.top - height - 6}px` : `${r.bottom + 6}px`,
  }
}
watch([listOpen, suggestions], async () => {
  if (!listOpen.value) {
    listStyle.value = { visibility: 'hidden' }
    return
  }
  await nextTick()
  place()
})
useEventListener(window, 'resize', place)
useEventListener(window, 'scroll', place, { capture: true, passive: true })

function track() {
  const el = box.value
  if (!el || el.selectionStart !== el.selectionEnd) {
    mention.value = null
    return
  }
  const next = mentionQueryAt(body.value, el.selectionStart)
  if (next && !mention.value) void search.prepare()
  if (next?.query !== mention.value?.query) active.value = 0
  mention.value = next
}
async function pick(p: MentionOption) {
  const m = mention.value
  if (!m) return
  const r = insertMention(body.value, m.start, m.query.length + 1, p.handle)
  body.value = r.text
  mention.value = null
  await nextTick()
  box.value?.focus()
  box.value?.setSelectionRange(r.caret, r.caret)
}

async function submit() {
  if (disabled.value || busy.value) return
  busy.value = true
  serverError.value = null
  const r = await props.save(body.value)
  busy.value = false
  if (r.ok) {
    body.value = ''
    mention.value = null
    emit('done')
  } else {
    serverError.value = r.message
  }
}
function onKey(e: KeyboardEvent) {
  if (listOpen.value) {
    const n = suggestions.value.length
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      active.value = (active.value + (e.key === 'ArrowDown' ? 1 : n - 1)) % n
      return
    }
    if (e.key === 'Enter' || e.key === 'Tab') {
      const p = suggestions.value[active.value]
      if (p) {
        e.preventDefault()
        void pick(p)
        return
      }
    }
    if (e.key === 'Escape') {
      e.preventDefault()
      e.stopPropagation()
      mention.value = null
      return
    }
  }
  if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
    e.preventDefault()
    void submit()
  } else if (e.key === 'Escape' && props.cancellable) {
    e.preventDefault()
    emit('cancel')
  }
}
</script>

<template>
  <form class="flex flex-col gap-2" @submit.prevent="submit">
    <label :for="id" class="sr-only">{{ label }}</label>
    <div class="relative bg-surface-2">
      <!-- The text drawn again behind the (see-through) box, so known @mentions show in gold. -->
      <div
        ref="mirror"
        aria-hidden="true"
        class="field-text pointer-events-none absolute inset-0 overflow-hidden border border-transparent px-3 py-2 text-sm leading-6 break-words whitespace-pre-wrap text-text"
      ><template v-for="(seg, i) in drawn" :key="i"><span v-if="seg.mention" class="rounded-sm bg-accent/15 text-accent">{{ seg.text }}</span><template v-else>{{ seg.text }}</template></template>{{ body.endsWith('\n') ? '\u200b' : '' }}</div>
      <textarea
        :id="id"
        ref="box"
        v-model="body"
        rows="3"
        :maxlength="COMMENT_MAX_LENGTH + 200"
        :placeholder="placeholder"
        :aria-invalid="problem ? true : undefined"
        :aria-describedby="`${id}-help`"
        :aria-controls="listOpen ? `${id}-mentions` : undefined"
        :aria-activedescendant="listOpen ? `${id}-mention-${active}` : undefined"
        class="relative min-h-20 w-full resize-y border bg-transparent px-3 py-2 text-sm leading-6 text-transparent caret-text placeholder:text-faint selection:bg-accent/30 selection:text-transparent focus-visible:outline-2 focus-visible:outline-accent"
        :class="problem ? 'border-loss' : 'border-line-strong'"
        @keydown="onKey"
        @input="track"
        @click="track"
        @keyup="(e) => ['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key) && track()"
        @blur="mention = null"
        @scroll="syncScroll"
      />
      <Teleport to="body">
      <div
        v-if="listOpen"
        :id="`${id}-mentions`"
        ref="list"
        role="listbox"
        aria-label="Mention a team or player"
        class="chamfer chamfer-sm fixed z-50 border border-line-strong bg-surface-2 py-1.5 shadow-pop [--chamfer-line:var(--color-line-strong)]"
        :style="listStyle"
      >
        <template v-for="(o, i) in suggestions" :key="o.kind + o.id">
          <p
            v-if="i === 0 || suggestions[i - 1]!.kind !== o.kind"
            role="presentation"
            class="eyebrow px-3 pt-1.5 pb-1 text-faint"
            :class="i > 0 ? 'mt-1 border-t border-line pt-2' : ''"
          >{{ o.kind === 'team' ? 'Teams' : 'Players' }}</p>
          <div
            :id="`${id}-mention-${i}`"
            role="option"
            :aria-selected="i === active"
            class="mx-1.5 flex cursor-pointer items-center gap-2.5 px-2 py-1.5 text-sm"
            :class="i === active ? 'bg-surface-3' : ''"
            @mousedown.prevent="pick(o)"
            @mousemove="active = i"
          >
            <TeamLogo v-if="o.kind === 'team'" :logo-url="o.imageUrl" :name="o.name" :tag="o.handle" size="sm" decorative />
            <UiAvatar v-else :src="o.imageUrl" :name="o.name" size="xs" decorative />
            <span class="min-w-0 flex-1 truncate font-medium text-text">{{ o.name }}</span>
            <span class="max-w-[45%] shrink-0 truncate text-xs text-muted">@{{ o.handle }}</span>
          </div>
        </template>
      </div>
      </Teleport>
    </div>
    <div :id="`${id}-help`" class="flex flex-wrap items-start justify-between gap-x-3 gap-y-1 text-xs" aria-live="polite">
      <p v-if="problem || serverError || blockedReason" class="text-loss">{{ problem ?? serverError ?? blockedReason }}</p>
      <p v-else class="text-faint">Type @ to mention a player or team. Ctrl + Enter to send.</p>
      <p class="tnum ml-auto" :class="length > COMMENT_MAX_LENGTH ? 'text-loss' : 'text-faint'">{{ length }}/{{ COMMENT_MAX_LENGTH }}</p>
    </div>
    <div class="flex flex-wrap justify-end gap-2">
      <UiButton v-if="cancellable" size="sm" variant="ghost" @click="emit('cancel')">Cancel</UiButton>
      <UiButton type="submit" size="sm" :loading="busy" :disabled="disabled">{{ submitLabel }}</UiButton>
    </div>
  </form>
</template>
