import type { InjectionKey, Ref } from 'vue'
import type { BlockedTerm } from '@/lib/commentFilter'
import type { MatchComment } from '@/lib/matchComments'
import type { CommentResult } from '@/composables/useMatchComments'

/** What MatchComments shares with every (nested) MatchCommentItem. */
export interface CommentsContext {
  terms: Ref<BlockedTerm[]>
  /** Signed in and not banned. */
  canWrite: Ref<boolean>
  signedIn: Ref<boolean>
  banned: Ref<boolean>
  /** Admin, or Staff not on either team (the server re-checks recusal). */
  canModerate: Ref<boolean>
  /** The one open editor: replying to or editing a comment (id), or none. */
  active: Ref<{ kind: 'reply' | 'edit'; id: string } | null>
  reply: (parent: MatchComment, body: string) => Promise<CommentResult>
  edit: (c: MatchComment, body: string) => Promise<CommentResult>
  remove: (c: MatchComment) => Promise<CommentResult>
  askStaffRemove: (c: MatchComment) => void
  staffRestore: (c: MatchComment) => Promise<CommentResult>
}

export const COMMENTS_KEY: InjectionKey<CommentsContext> = Symbol('match-comments')
