<script setup lang="ts">
import { computed, ref, useId, useTemplateRef, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { onClickOutside, onKeyStroke } from '@vueuse/core'
import { AtSign, Bell, CalendarCheck, CalendarClock, CalendarX, CheckCheck, ClipboardList, Clock, Crown, Handshake, MessageSquare, Network, Swords, Trophy, UserPlus } from 'lucide-vue-next'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useNotifications } from '@/composables/useNotifications'
import { badgeText, relativeTime, type Notice, type NoticeKind } from '@/lib/notifications'

/** The header bell: unread count, and a panel of the latest notifications. */
const { list, unread, loading, markRead } = useNotifications()
const router = useRouter()
const route = useRoute()
const open = ref(false)
const id = useId()
const root = useTemplateRef<HTMLElement>('root')
const trigger = useTemplateRef<HTMLButtonElement>('trigger')

onClickOutside(root, () => (open.value = false))
onKeyStroke('Escape', () => {
  if (!open.value) return
  open.value = false
  trigger.value?.focus()
})
watch(() => route.fullPath, () => (open.value = false))

const icons: Record<NoticeKind, typeof Bell> = {
  comment_reply: MessageSquare,
  comment_mention: AtSign,
  match_reminder: Clock,
  match_time_proposed: CalendarClock,
  match_time_declined: CalendarX,
  match_time_set: CalendarCheck,
  playoff_seeded: Trophy,
  playoff_match: Trophy,
  champion: Crown,
  team_application: ClipboardList,
  team_invite: UserPlus,
  tournament_invite: UserPlus,
  tournament_match: Swords,
  tournament_update: Network,
  scrim_set: Handshake,
  scrim_canceled: CalendarX,
}
const label = computed(() => (unread.value ? `Notifications, ${unread.value} unread` : 'Notifications'))
// Re-read the clock each time the panel opens, so "5m ago" stays right.
const now = ref(Date.now())
watch(open, (o) => {
  if (o) now.value = Date.now()
})

async function go(n: Notice) {
  if (!n.readAt) void markRead([n.id])
  open.value = false
  if (n.link) await router.push(n.link)
}
</script>

<template>
  <div ref="root" class="relative">
    <button
      ref="trigger"
      type="button"
      class="chamfer chamfer-sm ring-focus relative flex size-10 shrink-0 items-center justify-center border border-line bg-surface text-muted transition-colors hover:border-line-strong hover:text-text"
      :class="open ? 'border-line-strong text-text' : ''"
      :aria-label="label"
      :aria-expanded="open"
      :aria-controls="`${id}-panel`"
      @click="open = !open"
    >
      <Bell class="size-4" aria-hidden="true" />
      <span
        v-if="unread"
        class="tnum absolute top-0.5 right-0.5 grid h-4 min-w-4 place-items-center bg-brand px-1 text-[10px] leading-none font-bold text-on-brand"
        aria-hidden="true"
      >{{ badgeText(unread) }}</span>
    </button>

    <section
      v-show="open"
      :id="`${id}-panel`"
      aria-label="Notifications"
      class="chamfer fixed inset-x-3 top-[calc(var(--spacing-topbar)+0.25rem)] z-40 flex max-h-[min(32rem,calc(100dvh-var(--spacing-topbar)-1rem))] flex-col border border-line-strong bg-surface-2 shadow-pop [--chamfer-line:var(--color-line-strong)] sm:absolute sm:inset-x-auto sm:top-auto sm:right-0 sm:mt-2 sm:w-96"
    >
      <header class="flex shrink-0 items-center justify-between gap-3 border-b border-line px-4 py-2.5">
        <h2 class="eyebrow text-muted">Notifications</h2>
        <button
          v-if="unread"
          type="button"
          class="flex min-h-8 items-center gap-1.5 text-xs font-semibold text-muted hover:text-text focus-visible:outline-2 focus-visible:outline-accent"
          @click="markRead()"
        >
          <CheckCheck class="size-3.5" aria-hidden="true" /> Mark all read
        </button>
      </header>

      <p v-if="loading" class="px-4 py-6 text-sm text-muted">Loading…</p>
      <p v-else-if="!list.length" class="px-4 py-6 text-sm text-muted">
        Nothing yet. Team invites, replies, @mentions, match times and reminders, and playoff news show up here.
      </p>
      <ul v-else class="min-h-0 overflow-y-auto">
        <li v-for="n in list" :key="n.id" class="border-b border-line last:border-b-0">
          <button
            type="button"
            class="flex w-full items-start gap-3 px-4 py-3 text-left hover:bg-surface-3 focus-visible:bg-surface-3 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent"
            @click="go(n)"
          >
            <span class="relative grid size-9 shrink-0 place-items-center overflow-hidden rounded-sm border border-line-strong bg-surface-3 text-muted">
              <img v-if="n.imageUrl" :src="n.imageUrl" alt="" class="size-full object-cover" loading="lazy" />
              <component :is="icons[n.kind]" v-else class="size-4" aria-hidden="true" />
            </span>
            <span class="min-w-0 flex-1">
              <span class="block text-sm" :class="n.readAt ? 'text-muted' : 'font-semibold text-text'">{{ n.title }}</span>
              <span v-if="n.body" class="mt-0.5 line-clamp-2 block text-xs break-words text-muted">{{ n.body }}</span>
              <span class="mt-1 flex flex-wrap gap-x-2 text-xs text-faint">
                <span>{{ relativeTime(n.createdAt, now) }}</span>
                <span v-if="n.eventAt">· <LeagueTime :iso="n.eventAt" /></span>
              </span>
            </span>
            <span v-if="!n.readAt" class="mt-1.5 size-2 shrink-0 rounded-full bg-text" aria-hidden="true" />
            <span v-if="!n.readAt" class="sr-only">(unread)</span>
          </button>
        </li>
      </ul>
    </section>
  </div>
</template>
