<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { ChevronLeft, ChevronRight } from 'lucide-vue-next'
import { useAuthStore } from '@/stores/auth'
import { useHorizontalScroll } from '@/composables/useHorizontalScroll'
import { useAdminOverview } from '@/composables/useAdmin'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'

/** Admin shell: a grouped section nav (a scrolling tab row on phones) next to the current admin page. */
const auth = useAuthStore()
const { overview } = useAdminOverview()

interface Link {
  to: string
  label: string
  show: boolean
  exact?: boolean
  count?: number
  /** Grayed out, not a link: "Coming soon". */
  soon?: boolean
}

const groups = computed(() => {
  const o = overview.value
  const g: { label: string; links: Link[] }[] = [
    {
      label: 'League',
      links: [
        { to: '/admin', label: 'Overview', show: auth.isStaff, exact: true },
        { to: '/admin/season', label: 'Season & schedule', show: auth.isAdmin, count: o?.pending_teams },
        { to: '/admin/scheduling', label: 'Scheduling', show: auth.isAdmin, count: o?.past_deadline },
        { to: '/admin/preseason', label: 'Preseason', show: auth.isAdmin },
        { to: '/admin/tournaments', label: 'Tournaments', show: auth.isAdmin },
        { to: '/admin/maps', label: 'Modes & maps', show: auth.isAdmin },
        { to: '/admin/awards', label: 'Season awards', show: auth.isAdmin },
        { to: '/admin/announcements', label: 'Announcements', show: auth.isAdmin },
        { to: '/admin/analysis', label: 'Player Analysis', show: auth.isAdmin },
      ],
    },
    {
      label: 'Queues',
      links: [
        { to: '/admin/mismatches', label: 'Mismatch queue', show: auth.isAdmin, count: o?.open_mismatch_matches },
        { to: '/admin/disputes', label: 'Disputes', show: auth.isAdmin, count: o?.open_disputes },
        { to: '/admin/rosters', label: 'Roster approvals', show: auth.isAdmin, count: o?.pending_roster_requests },
        { to: '/admin/integrity', label: 'Player Integrity', show: auth.isIntegrity },
      ],
    },
    {
      label: 'Content',
      links: [
        { to: '/admin/content', label: 'Content', show: auth.isAdmin },
        { to: '/admin/imported', label: 'Imported players', show: auth.isAdmin, count: o?.pending_imported_claims },
        { to: '/admin/calling-cards', label: 'Calling cards', show: auth.isAdmin },
        { to: '/admin/achievements', label: 'Achievements', show: auth.isAdmin },
        { to: '/caster', label: 'Caster section', show: auth.isCaster || auth.isAdmin },
      ],
    },
    {
      label: 'System',
      links: [
        { to: '/admin/health', label: 'Health', show: auth.isOwner },
        { to: '/admin/discord', label: 'Discord sync', show: auth.isOwner },
        { to: '/admin/roles', label: 'User roles', show: auth.isOwner },
      ],
    },
  ]
  return g.map((x) => ({ ...x, links: x.links.filter((l) => l.show) })).filter((x) => x.links.length)
})
const flat = computed(() => groups.value.flatMap((g) => g.links))

// The tab row (below lg) scrolls sideways; make that work with a mouse wheel and arrow buttons, and keep the
// current page's tab in view.
const tabRow = ref<HTMLElement | null>(null)
const { canLeft, canRight, step, update } = useHorizontalScroll(tabRow)
const route = useRoute()
watch(
  [() => route.path, flat],
  async () => {
    await nextTick()
    const row = tabRow.value
    const active = row?.querySelector<HTMLElement>('.router-link-active, .router-link-exact-active')
    if (row && active && row.scrollWidth > row.clientWidth) {
      const left = active.offsetLeft - (row.clientWidth - active.offsetWidth) / 2
      row.scrollTo({ left: Math.max(0, left) })
    }
    update()
  },
  { flush: 'post' },
)
</script>

<template>
  <div class="flex flex-col lg:flex-row">
    <!-- Desktop: a second, narrower column next to the rail -->
    <nav
      aria-label="Admin"
      class="hidden border-r border-line bg-surface lg:sticky lg:top-topbar lg:block lg:h-[calc(100dvh-var(--spacing-topbar))] lg:w-[200px] lg:shrink-0 lg:overflow-y-auto"
    >
      <p class="eyebrow-line px-5 pt-6 pb-2 text-faint">Control center</p>
      <div v-for="g in groups" :key="g.label" class="px-3 pb-3">
        <p class="eyebrow px-2 pt-3 pb-1.5 text-[0.65rem] text-faint">{{ g.label }}</p>
        <ul class="flex flex-col gap-0.5">
          <li v-for="l in g.links" :key="l.to">
            <span
              v-if="l.soon"
              aria-disabled="true"
              class="flex cursor-not-allowed items-center justify-between gap-2 px-2.5 py-2 text-sm text-faint"
              title="Coming soon"
            >
              <span class="truncate">{{ l.label }}</span>
              <UiBadge variant="outline">Soon</UiBadge>
            </span>
            <RouterLink
              v-else
              :to="l.to"
              class="flex items-center justify-between gap-2 px-2.5 py-2 text-sm text-muted transition-colors hover:bg-surface-2 hover:text-text"
              :active-class="l.exact ? '' : 'bg-surface-2 !text-text shadow-[inset_2px_0_0_var(--color-text)]'"
              exact-active-class="bg-surface-2 !text-text shadow-[inset_2px_0_0_var(--color-text)]"
            >
              <span class="truncate">{{ l.label }}</span>
              <span v-if="l.count" class="tnum bg-brand px-1.5 text-[11px] font-semibold text-on-brand">{{ l.count }}</span>
            </RouterLink>
          </li>
        </ul>
      </div>
    </nav>
    <!-- Phones and tablets: scrolling tabs -->
    <nav aria-label="Admin" class="relative border-b border-line lg:hidden">
      <button
        v-if="canLeft"
        type="button"
        tabindex="-1"
        aria-hidden="true"
        class="absolute inset-y-0 left-0 z-10 hidden w-10 items-center justify-start bg-gradient-to-r from-bg via-bg/90 to-transparent pl-1.5 text-muted hover:text-text [@media(hover:hover)]:flex"
        @click="step(-1)"
      >
        <ChevronLeft class="size-5" />
      </button>
      <button
        v-if="canRight"
        type="button"
        tabindex="-1"
        aria-hidden="true"
        class="absolute inset-y-0 right-0 z-10 hidden w-10 items-center justify-end bg-gradient-to-l from-bg via-bg/90 to-transparent pr-1.5 text-muted hover:text-text [@media(hover:hover)]:flex"
        @click="step(1)"
      >
        <ChevronRight class="size-5" />
      </button>
      <ul ref="tabRow" class="flex gap-1 overflow-x-auto px-4 py-2 [scrollbar-width:none]">
        <li v-for="l in flat" :key="l.to" class="shrink-0">
          <span v-if="l.soon" aria-disabled="true" class="flex cursor-not-allowed items-center gap-1.5 px-3 py-2 text-sm whitespace-nowrap text-faint">
            {{ l.label }} <UiBadge variant="outline">Soon</UiBadge>
          </span>
          <RouterLink
            v-else
            :to="l.to"
            class="flex items-center gap-1.5 px-3 py-2 text-sm whitespace-nowrap text-muted transition-colors hover:bg-surface-2 hover:text-text"
            :active-class="l.exact ? '' : 'bg-surface-2 !text-text shadow-[inset_0_-2px_0_var(--color-text)]'"
            exact-active-class="bg-surface-2 !text-text shadow-[inset_0_-2px_0_var(--color-text)]"
          >
            {{ l.label }}
            <span v-if="l.count" class="tnum bg-brand px-1.5 text-[11px] font-semibold text-on-brand">{{ l.count }}</span>
          </RouterLink>
        </li>
      </ul>
    </nav>
    <div class="min-w-0 flex-1">
      <RouterView v-slot="{ Component, route: r }">
        <Transition name="page" mode="out-in">
          <div v-if="r.meta.staff === 'owner' && !auth.isOwner" :key="`${r.path}:admins-only`" class="px-4 py-12 sm:px-6">
            <UiEmptyState
              title="Admins only"
              :description="`${r.meta.title ?? 'This page'} is for Admins. Staff can handle everything else in the control center.`"
            />
          </div>
          <component :is="Component" v-else :key="r.path" />
        </Transition>
      </RouterView>
    </div>
  </div>
</template>
