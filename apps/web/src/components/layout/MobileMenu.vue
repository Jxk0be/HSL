<script setup lang="ts">
import { computed, useTemplateRef, watch } from 'vue'
import { useRoute } from 'vue-router'
import { X } from 'lucide-vue-next'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import { mainNav, site, tabBarNav } from '@/config/site'
import { useAuthStore } from '@/stores/auth'
import PlayoffsButton from './PlayoffsButton.vue'
import { isNavActive, navIcons } from './navIcons'

/** The phone "More" sheet: a full-height native <dialog> with every page not in the tab bar. */
const open = defineModel<boolean>({ required: true })
const route = useRoute()
const auth = useAuthStore()
const dialog = useTemplateRef<HTMLDialogElement>('dialog')

const items = computed(() =>
  mainNav.filter(
    (i) =>
      !(tabBarNav as readonly string[]).includes(i.to) && (!i.auth || auth.isSignedIn) && (!i.staff || auth.isStaff),
  ),
)
const accountLinks = computed(() =>
  auth.isSignedIn
    ? [
        { label: 'My Profile', to: '/profile' },
        { label: 'Calling Cards', to: '/calling-cards' },
        { label: 'My Team', to: '/my-team' },
        ...(auth.isOwner ? [{ label: 'Discord sync', to: '/admin/discord' }] : []),
      ]
    : [],
)

watch(open, (v) => {
  if (v && !dialog.value?.open) dialog.value?.showModal()
  if (!v && dialog.value?.open) dialog.value.close()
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
      <nav aria-label="More pages" class="flex-1 overflow-y-auto px-4 py-5">
        <PlayoffsButton block class="mb-5" />
        <p class="eyebrow mb-3 text-faint">League</p>
        <ul class="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <li v-for="item in items" :key="item.to">
            <RouterLink
              :to="item.to"
              class="chamfer chamfer-sm ring-focus relative flex h-full items-center gap-3 border px-3 py-3.5 font-heading text-lg tracking-[0.06em]"
              :class="
                isNavActive(item.to, route.path)
                  ? 'border-text bg-surface-2 text-text [--chamfer-line:var(--color-text)]'
                  : 'border-line bg-surface text-muted hover:border-line-strong hover:text-text'
              "
              :aria-current="isNavActive(item.to, route.path) ? 'page' : undefined"
            >
              <component :is="navIcons[item.icon]" class="size-5 shrink-0" aria-hidden="true" />
              <span class="min-w-0 truncate">{{ item.label }}</span>
            </RouterLink>
          </li>
        </ul>
        <template v-if="accountLinks.length">
          <p class="eyebrow mt-7 mb-2 text-faint">Account</p>
          <ul class="flex flex-col border-t border-line">
            <li v-for="l in accountLinks" :key="l.to" class="border-b border-line">
              <RouterLink
                :to="l.to"
                class="flex items-center justify-between px-1 py-3 text-base focus-visible:outline-offset-[-2px]"
                :class="isNavActive(l.to, route.path) ? 'text-text' : 'text-muted hover:text-text'"
              >
                {{ l.label }}
                <span aria-hidden="true" class="text-faint">→</span>
              </RouterLink>
            </li>
          </ul>
        </template>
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
