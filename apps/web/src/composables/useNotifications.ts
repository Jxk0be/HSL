import { computed, effectScope, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/auth'
import { arrivals, NOTICE_LIMIT, unreadCount, type Notice, type NoticeKind } from '@/lib/notifications'
import { useToast } from './useToast'

// One list and one realtime channel for the whole app (the bell is mounted once, in the header).
const list = ref<Notice[]>([])
const loading = ref(true)
let loadedFor: string | null = null
let channel: RealtimeChannel | null = null
let timer: ReturnType<typeof setTimeout> | undefined
let started = false

async function fetchList(userId: string): Promise<Notice[] | null> {
  const { data, error } = await supabase
    .from('notifications')
    .select('id, kind, title, body, link, image_url, event_at, created_at, read_at')
    .eq('user_id', userId)
    .order('created_at', { ascending: false })
    .limit(NOTICE_LIMIT)
  if (error) return null
  return (data ?? []).map((n) => ({
    id: n.id,
    kind: n.kind as NoticeKind,
    title: n.title,
    body: n.body,
    link: n.link,
    imageUrl: n.image_url,
    eventAt: n.event_at,
    createdAt: n.created_at,
    readAt: n.read_at,
  }))
}

/**
 * The signed-in viewer's notifications: replies, @mentions, match reminders, playoff news. Updates
 * live (realtime on their own rows) and shows a toast for each new one.
 */
export function useNotifications() {
  const auth = useAuthStore()
  const toast = useToast()

  async function load(announce = false) {
    const uid = auth.user?.id ?? null
    if (!uid) return
    const next = await fetchList(uid)
    if (!next || uid !== (auth.user?.id ?? null)) return
    if (announce) for (const n of arrivals(list.value, next).slice(0, 3).reverse()) toast.show(n.title)
    list.value = next
    loading.value = false
  }

  function subscribe(uid: string) {
    if (channel) void supabase.removeChannel(channel)
    channel = supabase
      .channel(`notifications-${uid}-${Math.random().toString(36).slice(2, 8)}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${uid}` }, () => {
        clearTimeout(timer)
        timer = setTimeout(() => void load(true), 400)
      })
      .subscribe()
  }

  if (!started) {
    started = true
    // Detached, so the list and channel outlive the header that first asked for them.
    effectScope(true).run(() => watch(
      () => auth.user?.id ?? null,
      (uid) => {
        if (uid === loadedFor) return
        loadedFor = uid
        list.value = []
        loading.value = true
        if (channel) void supabase.removeChannel(channel)
        channel = null
        if (uid) {
          subscribe(uid)
          void load()
        }
      },
      { immediate: true },
    ))
  }

  /** Mark some as read (all when no ids). Shows at once; the database follows. */
  async function markRead(ids?: string[]) {
    const now = new Date().toISOString()
    const targets = ids ? new Set(ids) : null
    list.value = list.value.map((n) => (!n.readAt && (!targets || targets.has(n.id)) ? { ...n, readAt: now } : n))
    const { error } = await supabase.rpc('mark_notifications_read', ids ? { p_ids: ids } : {})
    if (error) void load()
  }

  return {
    list,
    loading,
    unread: computed(() => unreadCount(list.value)),
    reload: () => load(),
    markRead,
  }
}
