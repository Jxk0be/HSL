<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { RouterView, useRoute } from 'vue-router'
import AppHeader from '@/components/layout/AppHeader.vue'
import ResultsStrip from '@/components/layout/ResultsStrip.vue'
import AppTabBar from '@/components/layout/AppTabBar.vue'
import MobileMenu from '@/components/layout/MobileMenu.vue'
import PublicHeader from '@/components/layout/PublicHeader.vue'
import AppFooter from '@/components/layout/AppFooter.vue'
import LiveBanner from '@/components/layout/LiveBanner.vue'
import AccountNotice from '@/components/layout/AccountNotice.vue'
import CardResetNotice from '@/components/layout/CardResetNotice.vue'
import UiToastHost from '@/components/ui/UiToastHost.vue'
import AppSplash from '@/components/layout/AppSplash.vue'
import { useFreshAccess } from '@/composables/useFreshAccess'
import { useUnlockNews } from '@/composables/useUnlockNews'
import { pageKey } from '@/lib/pageKey'
import { pageLoad } from '@/lib/pageLoad'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
void auth.init()

const route = useRoute()
// The home page is the public landing page for visitors and part of the app once signed in.
const isPublic = computed(
  () => route.meta.layout === 'public' || (route.name === 'home' && auth.ready && !auth.isSignedIn),
)
const menuOpen = ref(false)

// Cover the site while a page loads (AppSplash). The first page is covered from the start: wait for
// both the session and the route, so nothing shows in between. Same path (tabs, filters) = same page.
pageLoad.cover()
watch(
  () => (auth.ready && route.matched.length ? route.path : null),
  (path, old) => {
    if (path) pageLoad.begin({ cover: !old })
  },
  { immediate: true, flush: 'sync' },
)
useUnlockNews()
useFreshAccess()
</script>

<template>
  <a
    href="#main"
    class="sr-only z-50 bg-brand px-4 py-2 font-heading text-on-brand focus:not-sr-only focus:fixed focus:top-3 focus:left-3"
  >
    Skip to content
  </a>

  <AppSplash />

  <template v-if="!auth.ready" />
  <div v-else-if="isPublic" class="flex min-h-dvh flex-col">
    <PublicHeader />
    <LiveBanner />
    <AccountNotice />
    <main id="main" tabindex="-1" class="flex-1 focus:outline-none">
      <RouterView v-slot="{ Component, route: r }">
        <Transition name="page" mode="out-in">
          <component :is="Component" :key="pageKey(r)" />
        </Transition>
      </RouterView>
    </main>
    <AppFooter />
  </div>

  <template v-else>
    <div class="flex min-h-dvh flex-col pb-[calc(var(--spacing-tabbar)+env(safe-area-inset-bottom))] lg:pb-0">
      <AppHeader />
      <LiveBanner />
      <ResultsStrip />
      <AccountNotice />
      <CardResetNotice />
      <main id="main" tabindex="-1" class="flex-1 focus:outline-none">
        <RouterView v-slot="{ Component, route: r }">
          <Transition name="page" mode="out-in">
            <component :is="Component" :key="pageKey(r)" />
          </Transition>
        </RouterView>
      </main>
      <AppFooter />
    </div>
    <AppTabBar :more-open="menuOpen" @more="menuOpen = true" />
    <MobileMenu v-model="menuOpen" />
  </template>

  <UiToastHost />
</template>
