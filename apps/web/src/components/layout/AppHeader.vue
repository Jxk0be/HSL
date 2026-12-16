<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import NavMenu from './NavMenu.vue'
import NotificationBell from './NotificationBell.vue'
import PlayoffsButton from './PlayoffsButton.vue'
import SiteSearch from './SiteSearch.vue'
import UserMenu from './UserMenu.vue'
import { headerLinks, navGroups, site } from '@/config/site'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { isNavActive } from './navIcons'

/**
 * The app header: logo left (it's the Home link), main nav centered (lg and up: a few direct links,
 * then one menu per category), account right. Below lg the nav lives in the phone tab bar and the More sheet, so the header shows only the
 * logo and the account.
 */
const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const toast = useToast()

const links = computed(() => headerLinks.filter((i) => !i.auth || auth.isSignedIn))
/** The label of the open category: one at a time. */
const openMenu = ref<string | null>(null)
watch(() => route.fullPath, () => (openMenu.value = null))

async function login() {
  try {
    await auth.signInWithDiscord(router.currentRoute.value.fullPath)
  } catch {
    toast.error('Could not start Discord login. Please try again.')
  }
}
</script>

<template>
  <header class="sticky top-0 z-30 border-b border-line bg-rail/95 backdrop-blur-md print:hidden">
    <div class="mx-auto flex h-topbar max-w-[90rem] items-center gap-4 px-4 sm:px-6">
      <RouterLink to="/" class="shrink-0 py-1" :aria-label="`${site.name} home`">
        <BrandLogo :size="38" decorative />
      </RouterLink>

      <nav aria-label="Main" class="main-nav hidden min-w-0 flex-1 justify-center lg:flex">
        <ul class="flex items-stretch">
          <li v-for="item in links" :key="item.to" class="flex">
            <RouterLink
              :to="item.to"
              class="nav-link"
              :class="isNavActive(item.to, route.path) ? 'is-active' : ''"
              :aria-current="isNavActive(item.to, route.path) ? 'page' : undefined"
            >
              {{ item.label }}
            </RouterLink>
          </li>
          <NavMenu
            v-for="group in navGroups"
            :key="group.label"
            :group="group"
            :open="openMenu === group.label"
            @update:open="(v) => (openMenu = v ? group.label : openMenu === group.label ? null : openMenu)"
          />
        </ul>
      </nav>
      <div class="flex-1 lg:hidden" />

      <div class="flex shrink-0 items-center gap-2">
        <!-- Signed-out phones have no room beside "Join the league": it's in the More sheet there. -->
        <span :class="auth.isSignedIn ? 'contents' : 'hidden sm:contents'"><PlayoffsButton /></span>
        <SiteSearch />
        <template v-if="!auth.isSignedIn">
          <span class="hidden sm:block">
            <UiButton variant="ghost" size="sm" @click="login">Sign in</UiButton>
          </span>
          <UiButton :href="site.discordInviteUrl" size="sm">Join the league</UiButton>
        </template>
        <template v-else>
          <NotificationBell />
          <UserMenu />
        </template>
      </div>
    </div>
  </header>
</template>

<style scoped>
.main-nav :deep(.nav-link) {
  position: relative;
  display: inline-flex;
  align-items: center;
  height: var(--spacing-topbar);
  padding: 0 0.5rem;
  font-family: var(--font-display);
  font-weight: 700;
  font-size: 1rem;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--color-muted);
  transition: color 150ms;
}
.main-nav :deep(.nav-link:hover) {
  color: var(--color-text);
}
.main-nav :deep(.nav-link:focus-visible) {
  outline-offset: -4px;
}
/* Active: bone text and a bone hairline on the header's bottom edge. */
.main-nav :deep(.nav-link.is-active) {
  color: var(--color-text);
}
.main-nav :deep(.nav-link.is-active::after) {
  content: '';
  position: absolute;
  right: 0.5rem;
  bottom: -1px;
  left: 0.5rem;
  height: 2px;
  background: var(--color-text);
}
@media (min-width: 80rem) {
  .main-nav :deep(.nav-link) {
    padding: 0 1rem;
  }
  .main-nav :deep(.nav-link.is-active::after) {
    right: 1rem;
    left: 1rem;
  }
}
</style>
