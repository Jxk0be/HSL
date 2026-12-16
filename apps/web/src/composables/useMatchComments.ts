import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import type { BlockedTerm } from '@/lib/commentFilter'
import { applyVote, type CommentMention, type MatchComment, type Vote } from '@/lib/matchComments'
import { useRealtime } from './useRealtime'

/** The thread's `mentions` jsonb: [{id, handle, kind, is_player}]. */
function toMentions(raw: unknown): CommentMention[] {
  if (!Array.isArray(raw)) return []
  return raw.flatMap((m: { id?: unknown; handle?: unknown; kind?: unknown; is_player?: unknown }) =>
    typeof m?.id === 'string' && typeof m.handle === 'string'
      ? [{ id: m.id, handle: m.handle, kind: m.kind === 'team' ? ('team' as const) : ('player' as const), isPlayer: m.is_player === true }]
      : [],
  )
}

export type CommentResult = { ok: true } | { ok: false; message: string }

/** The word list, loaded once per visit (it changes only with a migration). */
const terms = ref<BlockedTerm[]>([])
let termsLoad: Promise<void> | null = null
function loadTerms() {
  termsLoad ??= (async () => {
    const { data, error } = await supabase.from('comment_blocked_terms').select('term, whole_word')
    if (error) {
      termsLoad = null
      return
    }
    terms.value = (data ?? []).map((t) => ({ term: t.term, wholeWord: t.whole_word }))
  })()
  return termsLoad
}

/**
 * One match's comments (`match_comment_thread`, oldest first) and the actions on them. Every rule is
 * re-checked in Postgres; errors come back as messages for people. Reloads live when anyone
 * comments (realtime on `match_comment_activity`).
 */
export function useMatchComments(matchId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<MatchComment[]>([])
  const loading = ref(true)
  const failed = ref(false)
  void loadTerms()

  async function load() {
    const id = toValue(matchId)
    if (!id) return
    const { data, error } = await supabase.rpc('match_comment_thread', { p_match: id })
    if (id !== toValue(matchId)) return
    failed.value = Boolean(error)
    if (!error) {
      rows.value = (data ?? []).map((r) => ({
        id: r.id,
        parentId: r.parent_id,
        author: r.author_id
          ? {
              id: r.author_id,
              activisionId: r.author_activision_id,
              discordUsername: r.author_discord_username,
              avatarUrl: r.author_avatar_url,
              isPlayer: r.author_is_player,
              teamTag: r.author_team_tag,
              staffRole: r.author_staff_role,
            }
          : null,
        body: r.body,
        createdAt: r.created_at,
        editedAt: r.edited_at,
        deleted: r.deleted,
        removedByStaff: r.removed_by_staff,
        removedReason: r.removed_reason,
        removedBody: r.removed_body,
        mine: r.mine,
        mentions: toMentions(r.mentions),
        likes: r.likes ?? 0,
        dislikes: r.dislikes ?? 0,
        myVote: (r.my_vote === 1 || r.my_vote === -1 ? r.my_vote : 0) as Vote,
      }))
    }
    loading.value = false
  }

  const initial = toValue(matchId)
  useRealtime('match-comments', [{ table: 'match_comment_activity', filter: initial ? `match_id=eq.${initial}` : undefined }], () => void load())
  watch(
    () => toValue(matchId),
    () => {
      loading.value = true
      rows.value = []
      void load()
    },
    { immediate: true },
  )

  async function run(call: PromiseLike<{ error: { code?: string; message: string } | null }>, fallback: string): Promise<CommentResult> {
    const { error } = await call
    if (error) return { ok: false, message: dbErrorMessage(error, fallback) }
    await load()
    return { ok: true }
  }

  return {
    rows,
    terms,
    loading,
    failed,
    reload: load,
    post: (body: string, parentId: string | null = null) => {
      const id = toValue(matchId)
      if (!id) return Promise.resolve<CommentResult>({ ok: false, message: 'Match not found.' })
      return run(
        supabase.rpc('post_match_comment', { p_match: id, p_body: body, ...(parentId ? { p_parent: parentId } : {}) }),
        "Your comment couldn't be posted. Please try again.",
      )
    },
    edit: (commentId: string, body: string) =>
      run(supabase.rpc('edit_match_comment', { p_id: commentId, p_body: body }), "Your edit couldn't be saved. Please try again."),
    remove: (commentId: string) =>
      run(supabase.rpc('delete_match_comment', { p_id: commentId }), "The comment couldn't be deleted. Please try again."),
    staffRemove: (commentId: string, reason: string) =>
      run(supabase.rpc('admin_remove_match_comment', { p_id: commentId, p_reason: reason }), "The comment couldn't be removed. Please try again."),
    /** Like (1), dislike (-1) or clear (0). Shows at once; puts it back if the server says no. */
    vote: async (commentId: string, value: Vote): Promise<CommentResult> => {
      const before = rows.value.find((r) => r.id === commentId)
      if (!before) return { ok: false, message: 'That comment is gone.' }
      rows.value = rows.value.map((r) => (r.id === commentId ? { ...r, ...applyVote(r, value) } : r))
      const { error } = await supabase.rpc('vote_match_comment', { p_comment: commentId, p_value: value })
      if (!error) return { ok: true }
      rows.value = rows.value.map((r) => (r.id === commentId ? { ...r, likes: before.likes, dislikes: before.dislikes, myVote: before.myVote } : r))
      return { ok: false, message: dbErrorMessage(error, "Your vote couldn't be saved. Please try again.") }
    },
    staffRestore: (commentId: string) =>
      run(supabase.rpc('admin_restore_match_comment', { p_id: commentId }), "The comment couldn't be restored. Please try again."),
  }
}
