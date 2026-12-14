<script setup lang="ts">
import { computed, useTemplateRef, watch, type Component } from 'vue'
import { useRoute } from 'vue-router'
import { ChevronRight, Gauge, IdCard, Mic, RefreshCw, Settings2, ShieldUser, Swords, X } from 'lucide-vue-next'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import { usePlayerLevel } from '@/composables/useAchievements'
import { navGroups, site } from '@/config/site'
import { useAuthStore } from '@/stores/auth'
import PlayoffsButton from './PlayoffsButton.vue'
import { isItemActive, isNavActive, navIcons } from './navIcons'

/**
 * The phone "More" sheet: a full-height native <dialog> with every page. Your own pages come first
 * (profile card, then tiles), then the header's categories, then the staff pages. Pages in the tab
 * bar are listed too, so nothing looks missing.
 */
const open = defineModel<boolean>({ required: true })
const route = useRoute()
const auth = useAuthStore()
const dialog = useTemplateRef<HTMLDialogElement>('dialog')
const { level, refresh: refreshLevel } = usePlayerLevel(() => (auth.isPlayer ? auth.user?.id : null))

interface Tile {
  label: string
  to: string
  icon: Component
  active: boolean
}
const tile = (label: string, to: string, icon: Component): Tile => ({
  label,
  to,
  icon,
  active: isNavActive(to, route.path),
})

const mine = computed(() => [
  tile('Dashboard', '/dashboard', Gauge),
  tile('My Team', '/my-team', ShieldUser),
  tile('Calling Cards', '/calling-cards', IdCard),
])
const staff = computed(() => [
  ...(auth.isCaster || auth.isAdmin ? [tile('Caster section', '/caster', Mic)] : []),
  ...(auth.isStaff ? [tile('Control center', '/admin', Settings2)] : []),
  ...(auth.isOwner ? [tile('Discord sync', '/admin/discord', RefreshCw)] : []),
])
const sections = computed(() => [
  ...(auth.isSignedIn ? [{ label: 'You', tiles: mine.value }] : []),
  ...navGroups.map((g) => ({
    label: g.label,
    tiles: [
      // Matches is its own link in the desktop header, so it has no category there.
      ...(g.label === 'Play' ? [tile('Matches', '/matches', Swords)] : []),
      ...g.items.map((i) => ({
        label: i.short ?? i.label,
        to: i.to,
        icon: navIcons[i.icon],
        active: isItemActive(i, route.path),
      })),
    ],
  })),
  ...(staff.value.length ? [{ label: 'Staff', tiles: staff.value }] : []),
])

watch(open, (v) => {
  if (v && !dialog.value?.open) dialog.value?.showModal()
  if (!v && dialog.value?.open) dialog.value.close()
  if (v) void refreshLevel()
})
// Close after navigating.
watch(() => route.fullPath, () => (open.value = false))
</script>

<template>
  <dialog
    ref="dialog"
    aria-label="Menu"
    class="sheet m-0 h-dvh max-h-none w-full max-w-none bg-bg p-0 text-text backdrop:bg-black/70 lg:hidden"
    @close="open = false"
    @click="(e) => e.target === dialog && (open = false)"
  >
    <div class="texture-crack flex h-full flex-col">
      <div class="flex h-topbar shrink-0 items-center justify-between border-b border-line px-4">
        <BrandLogo :size="36" decorative />
        <button
          type="button"
          class="grid size-11 place-items-center text-muted hover:bg-surface-2 hover:text-text"
          aria-label="Close menu"
          @click="open = false"
        >
          <X class="size-5" aria-hidden="true" />
        </button>
      </div>
      <nav aria-label="All pages" class="flex-1 overflow-y-auto px-4 py-4">
        <RouterLink
          v-if="auth.isSignedIn"
          to="/profile"
          class="chamfer ring-focus relative mb-3 block border bg-surface"
          :class="
            isNavActive('/profile', route.path)
              ? 'border-text [--chamfer-line:var(--color-text)]'
              : 'border-line-strong [--chamfer-line:var(--color-line-strong)]'
          "
          :aria-current="isNavActive('/profile', route.path) ? 'page' : undefined"
          @click="open = false"
        >
          <CardBackdrop :card="auth.profile?.calling_card" still eager class="flex items-center gap-3 px-3 py-3">
            <UiAvatar :src="auth.avatarUrl" :name="auth.displayName" size="md" decorative />
            <span class="min-w-0 flex-1">
              <span class="flex items-center gap-2">
                <span class="truncate font-heading text-xl tracking-[0.04em]">{{ auth.displayName }}</span>
                <LevelBadge v-if="level != null" :level="level" size="sm" class="shrink-0" />
              </span>
              <span class="block text-sm text-muted">My Profile</span>
            </span>
            <ChevronRight class="size-5 shrink-0 text-muted" aria-hidden="true" />
          </CardBackdrop>
        </RouterLink>
        <UiButton v-else to="/login" block class="mb-3" @click="open = false">Sign in</UiButton>

        <PlayoffsButton block class="mb-4" />

        <section v-for="section in sections" :key="section.label" class="mb-4">
          <h2 class="eyebrow mb-2 text-faint">{{ section.label }}</h2>
          <ul class="flex gap-2" :class="section.tiles.length > 3 ? 'flex-wrap' : ''">
            <li
              v-for="t in section.tiles"
              :key="t.to"
              class="min-w-0"
              :class="section.tiles.length > 3 ? 'w-[calc((100%-1rem)/3)]' : 'flex-1'"
            >
              <RouterLink
                :to="t.to"
                class="chamfer chamfer-sm ring-focus relative flex h-full min-h-17 flex-col items-center justify-center gap-1.5 border px-1 py-2.5 text-center font-heading text-base leading-none tracking-[0.04em]"
                :class="
                  t.active
                    ? 'border-text bg-surface-2 text-text [--chamfer-line:var(--color-text)]'
                    : 'border-line bg-surface text-text hover:border-line-strong'
                "
                :aria-current="t.active ? 'page' : undefined"
                @click="open = false"
              >
                <component :is="t.icon" class="size-5 shrink-0 text-muted" aria-hidden="true" />
                {{ t.label }}
              </RouterLink>
            </li>
          </ul>
        </section>
      </nav>
      <div class="shrink-0 border-t border-line p-4 pb-[calc(1rem+env(safe-area-inset-bottom))]">
        <UiButton :href="site.discordInviteUrl" variant="secondary" block>Join Discord</UiButton>
      </div>
    </div>
  </dialog>
</template>

<style scoped>
/* Slides up from the bottom; reduced motion gets the global near-zero duration. */
.sheet[open] {
  animation: sheet-up 260ms cubic-bezier(0.22, 1, 0.36, 1);
}
@keyframes sheet-up {
  from {
    transform: translateY(24px);
    opacity: 0;
  }
  to {
    transform: none;
    opacity: 1;
  }
}
</style>
