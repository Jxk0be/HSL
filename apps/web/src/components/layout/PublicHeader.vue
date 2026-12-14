<script setup lang="ts">
import BrandLogo from '@/components/brand/BrandLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import PlayoffsButton from './PlayoffsButton.vue'
import SiteSearch from './SiteSearch.vue'
import UserMenu from './UserMenu.vue'
import { site } from '@/config/site'
</script>

<template>
  <header class="sticky top-0 z-30 border-b border-line bg-bg/90 backdrop-blur-md print:hidden">
    <div class="mx-auto flex h-topbar max-w-7xl items-center gap-2 px-4 sm:gap-4 sm:px-6">
      <RouterLink to="/" class="shrink-0 py-1" :aria-label="`${site.name} home`">
        <BrandLogo :size="38" decorative />
      </RouterLink>
      <nav aria-label="Main" class="ml-4 hidden self-stretch sm:flex">
        <ul class="flex items-stretch">
          <li class="flex">
            <RouterLink to="/" class="public-link">Home</RouterLink>
          </li>
          <li class="flex">
            <RouterLink to="/rules" class="public-link">Rules</RouterLink>
          </li>
        </ul>
      </nav>
      <div class="ml-auto flex items-center gap-2">
        <PlayoffsButton />
        <SiteSearch />
        <span class="hidden sm:block">
          <UiButton :href="site.discordInviteUrl" variant="secondary" size="sm">Join Discord</UiButton>
        </span>
        <UserMenu />
      </div>
    </div>
  </header>
</template>

<style scoped>
.public-link {
  position: relative;
  display: inline-flex;
  align-items: center;
  padding: 0 0.875rem;
  font-family: var(--font-display);
  font-weight: 700;
  font-size: 1rem;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--color-muted);
}
.public-link:hover,
.public-link.router-link-exact-active {
  color: var(--color-text);
}
.public-link:focus-visible {
  outline-offset: -4px;
}
.public-link.router-link-exact-active::after {
  content: '';
  position: absolute;
  right: 0.875rem;
  bottom: -1px;
  left: 0.875rem;
  height: 2px;
  background: var(--color-text);
}
</style>
