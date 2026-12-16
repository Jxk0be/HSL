import type { InjectionKey, Ref } from 'vue'
import type { BlockedTerm } from '@/lib/commentFilter'
import type { MatchComment, Vote } from '@/lib/matchComments'
import type { CommentResult } from '@/composables/useMatchComments'

/** Someone to offer first after a bare "@" (people already in the thread). */
export interface MentionPerson {
  id: string
  activisionId: string
  name: string
  avatarUrl: string | null
}

/** A team offered after "@". */
export interface MentionTeam {
  id: string
  name: string
  tag: string
  logoUrl: string | null
}

/** What MatchComments shares with every (nested) MatchCommentItem. */
export interface CommentsContext {
  terms: Ref<BlockedTerm[]>
  /** People in the thread, for @ suggestions. */
  people: Ref<MentionPerson[]>
  meId: Ref<string | null>
  /** The match's season and teams, for team @ suggestions. */
  seasonId: Ref<string | null>
  matchTeams: Ref<MentionTeam[]>
  /** The comment a link pointed at (marked with a gold edge). */
  highlighted: Ref<string | null>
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
  vote: (c: MatchComment, value: Vote) => Promise<CommentResult>
}

export const COMMENTS_KEY: InjectionKey<CommentsContext> = Symbol('match-comments')
