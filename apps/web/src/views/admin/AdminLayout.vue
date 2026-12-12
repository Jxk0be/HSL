<script setup lang="ts">
import { computed } from 'vue'
import { useAuthStore } from '@/stores/auth'
import { useAdminOverview } from '@/composables/useAdmin'
import { useIntegrityStatus } from '@/composables/useIntegrity'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'

/** Admin shell: a grouped section nav (a scrolling tab row on phones) next to the current admin page. */
const auth = useAuthStore()
const { overview } = useAdminOverview()
// Player Integrity is off for some seasons (Season 1): the link shows grayed out as "Coming soon".
const integrity = useIntegrityStatus(() => auth.isIntegrity)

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
        { to: '/admin/scheduling', label: 'Scheduling', show: auth.isAdmin, count: o?.needs_time },
        { to: '/admin/preseason', label: 'Preseason', show: auth.isAdmin },
        { to: '/admin/maps', label: 'Modes & maps', show: auth.isAdmin },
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
        { to: '/admin/integrity', label: 'Player Integrity', show: auth.isIntegrity, soon: !integrity.enabled.value },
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
              title="Coming soon: Player Integrity isn't running this season"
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
    <nav aria-label="Admin" class="border-b border-line lg:hidden">
      <ul class="flex gap-1 overflow-x-auto px-4 py-2 [scrollbar-width:none]">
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
