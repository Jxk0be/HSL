/** Site notifications (the header bell): shapes and pure helpers. Rows come from `public.notifications`. */
export type NoticeKind =
  | 'comment_reply'
  | 'comment_mention'
  | 'match_reminder'
  | 'match_time_proposed'
  | 'match_time_declined'
  | 'match_time_set'
  | 'playoff_seeded'
  | 'playoff_match'
  | 'champion'
  | 'team_application'
  | 'team_invite'
  | 'tournament_invite'
  | 'tournament_match'
  | 'tournament_update'
  | 'scrim_set'
  | 'scrim_canceled'

export interface Notice {
  id: string
  kind: NoticeKind
  title: string
  body: string | null
  link: string | null
  imageUrl: string | null
  /** When the thing happens (a match start), shown in the viewer's time. */
  eventAt: string | null
  createdAt: string
  readAt: string | null
}

/** How many to load and keep in the panel. */
export const NOTICE_LIMIT = 30

export function unreadCount(list: readonly Notice[]): number {
  return list.filter((n) => !n.readAt).length
}

/** "9+" past nine, so the badge stays small. */
export function badgeText(count: number): string {
  return count > 9 ? '9+' : String(count)
}

/** "just now", "5m", "3h", "2d", then the date ("Dec 4"). */
export function relativeTime(iso: string, now: number = Date.now()): string {
  const s = Math.max(0, Math.round((now - new Date(iso).getTime()) / 1000))
  if (s < 60) return 'just now'
  if (s < 3600) return `${Math.floor(s / 60)}m ago`
  if (s < 86_400) return `${Math.floor(s / 3600)}h ago`
  if (s < 7 * 86_400) return `${Math.floor(s / 86_400)}d ago`
  return new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

/** Notices that arrived since the last list (for toasts): new ids, unread, newest first. */
export function arrivals(before: readonly Notice[], after: readonly Notice[]): Notice[] {
  const known = new Set(before.map((n) => n.id))
  return after.filter((n) => !known.has(n.id) && !n.readAt)
}

/** Comment notices show the person; the rest show a team logo or an icon. */
export function isPersonNotice(kind: NoticeKind): boolean {
  return kind === 'comment_reply' || kind === 'comment_mention'
}
