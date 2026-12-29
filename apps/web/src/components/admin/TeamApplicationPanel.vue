<script setup lang="ts">
import { computed } from 'vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import {
  answerLength,
  isQuestion,
  proofKind,
  QUESTIONS,
  rankNote,
  readSignals,
  signalSummary,
  type ApplicationReview,
  type QuestionKey,
} from '@/lib/teamApplication'

/** Team approvals: one team's application as Staff read it (answers only once it's submitted). `approved` = read after approval. */
const props = defineProps<{ review: ApplicationReview; proofUrls: Record<string, string>; approved?: boolean }>()

const writer = computed(() => `${props.review.writer ?? 'Someone'} (${props.review.writer_role === 'manager' ? 'Manager' : 'Captain'})`)
// In the form's order, whatever order they were stored in.
const answers = computed(() => {
  const a = props.review.answers ?? {}
  return (Object.keys(QUESTIONS) as QuestionKey[]).filter((k) => isQuestion(k) && answerLength(a[k])).map((k) => ({ key: k, text: a[k]!.trim() }))
})
const signals = computed(() => signalSummary(readSignals(props.review.signals), props.review.answers ?? {}))
const players = computed(() => (props.review.players ?? []).filter((p) => p.proof || p.needs_proof || p.confirmed_rank !== p.rank))
</script>

<template>
  <p v-if="review.recused" class="text-sm text-muted">You're on this team, so its application is hidden from you.</p>
  <p v-else-if="approved && review.status !== 'submitted'" class="text-sm text-muted">This team was approved without a sent application.</p>
  <p v-else-if="review.status === 'none'" class="text-sm text-muted">No application yet. The captain and the manager are told once the team has 4 players.</p>
  <p v-else-if="review.status === 'draft'" class="text-sm text-muted">{{ writer }} is filling it out.</p>
  <div v-else-if="review.status === 'changes'" class="text-sm text-muted">
    <p>Waiting on {{ writer }}. You asked for more:</p>
    <p class="mt-1 whitespace-pre-line text-text [overflow-wrap:anywhere]">{{ review.review_note }}</p>
  </div>
  <div v-else class="@container flex flex-col gap-5">
    <p class="text-sm text-muted">
      Answered by <span class="text-text">{{ writer }}</span><template v-if="review.submitted_at"> · sent <LeagueTime :iso="review.submitted_at" /></template>
      · {{ signals.time }} · rules check <span class="tnum text-text">{{ review.quiz_score }}/3</span>
    </p>
    <div v-if="signals.flags.length" class="card-accent border border-line bg-surface-2 px-3 py-2 text-sm">
      <ul class="flex flex-col gap-1">
        <li v-for="f in signals.flags" :key="f">{{ f }}</li>
      </ul>
      <p class="mt-1 text-xs text-muted">Hints only. Judge the answers.</p>
    </div>

    <dl class="grid grid-cols-1 gap-x-8 gap-y-5 @3xl:grid-cols-2">
      <div v-for="a in answers" :key="a.key" class="min-w-0">
        <dt class="text-sm font-semibold text-text">{{ QUESTIONS[a.key].label }}</dt>
        <dd class="mt-1 text-sm leading-6 whitespace-pre-line text-muted [overflow-wrap:anywhere]">{{ a.text }}</dd>
      </div>
    </dl>

    <div v-if="players.length">
      <p class="eyebrow text-faint">Proof of rank</p>
      <ul class="mt-2 grid grid-cols-1 gap-3 @md:grid-cols-2 @3xl:grid-cols-4">
        <li v-for="p in players" :key="p.user_id" class="min-w-0 border border-line bg-surface-2 text-sm">
          <a v-if="p.proof && proofUrls[p.proof.path]" :href="proofUrls[p.proof.path]" target="_blank" rel="noopener" class="block">
            <img :src="proofUrls[p.proof.path]" :alt="`Rank screenshot for ${p.name}`" loading="lazy" class="aspect-video w-full object-cover" />
          </a>
          <div class="px-3 py-2">
            <p class="truncate font-semibold text-text">{{ p.name }}</p>
            <p class="text-muted">{{ rankNote(p) }}</p>
            <p v-if="p.former" class="text-xs text-muted">Not a player on this team now</p>
            <p v-if="p.proof" class="text-xs text-muted">
              {{ proofKind(p.proof.kind).short }}<template v-if="p.proof.url">
                · <a :href="p.proof.url" target="_blank" rel="noopener noreferrer nofollow" class="link break-all">{{ p.proof.url }}</a>
              </template>
            </p>
            <p v-else-if="p.needs_proof" class="text-xs text-loss">No proof (joined after it was sent)</p>
          </div>
        </li>
      </ul>
    </div>
  </div>
</template>
