<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import { Crosshair, Menu } from 'lucide-vue-next'
import { mainNav, tabBarNav } from '@/config/site'
import { useMyNextMatch } from '@/composables/useMatches'
import { useAuthStore } from '@/stores/auth'
import { isNavActive, navIcons } from './navIcons'

/**
 * Phone and tablet tab bar (below lg): Home, Matches, a raised "My match" button (your team's next
 * match, else the schedule), Rosters, More.
 */
defineEmits<{ more: [] }>()
defineProps<{ moreOpen: boolean }>()

const route = useRoute()
const auth = useAuthStore()
const { matchId } = useMyNextMatch()

const items = computed(() => tabBarNav.map((to) => mainNav.find((i) => i.to === to)).filter((i) => !!i))
const left = computed(() => items.value.slice(0, 2))
const right = computed(() => items.value.slice(2))
const myMatchTo = computed(() => (auth.isSignedIn && matchId.value ? `/matches/${matchId.value}` : '/matches'))
const myMatchActive = computed(() => Boolean(matchId.value) && route.path === `/matches/${matchId.value}`)
const moreActive = computed(
  () => !myMatchActive.value && !items.value.some((i) => isNavActive(i.to, route.path)),
)
</script>

<template>
  <nav
    aria-label="Main"
    class="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-rail/95 pb-[env(safe-area-inset-bottom)] backdrop-blur-md lg:hidden print:hidden"
  >
    <ul class="mx-auto grid max-w-xl grid-cols-5">
      <li v-for="item in left" :key="item.to">
        <RouterLink
          :to="item.to"
          class="tab-link"
          :class="isNavActive(item.to, route.path) && !myMatchActive ? 'is-active' : ''"
          :aria-current="isNavActive(item.to, route.path) && !myMatchActive ? 'page' : undefined"
        >
          <component :is="navIcons[item.icon]" class="size-5" aria-hidden="true" />
          {{ item.label }}
        </RouterLink>
      </li>
      <li class="relative flex justify-center">
        <RouterLink
          :to="myMatchTo"
          class="my-match ring-focus absolute -top-5 flex flex-col items-center gap-0.5 bg-accent px-3 pt-2.5 pb-2 text-on-accent shadow-pop"
          :aria-current="myMatchActive ? 'page' : undefined"
        >
          <Crosshair class="size-6" aria-hidden="true" />
          <span class="eyebrow text-[0.625rem] tracking-[0.12em] whitespace-nowrap">My match</span>
        </RouterLink>
      </li>
      <li v-for="item in right" :key="item.to">
        <RouterLink
          :to="item.to"
          class="tab-link"
          :class="isNavActive(item.to, route.path) ? 'is-active' : ''"
          :aria-current="isNavActive(item.to, route.path) ? 'page' : undefined"
        >
          <component :is="navIcons[item.icon]" class="size-5" aria-hidden="true" />
          {{ item.label }}
        </RouterLink>
      </li>
      <li>
        <button
          type="button"
          class="tab-link w-full"
          :class="moreActive || moreOpen ? 'is-active' : ''"
          aria-haspopup="dialog"
          :aria-expanded="moreOpen"
          @click="$emit('more')"
        >
          <Menu class="size-5" aria-hidden="true" />
          More
        </button>
      </li>
    </ul>
  </nav>
</template>

<style scoped>
.tab-link {
  position: relative;
  display: flex;
  height: var(--spacing-tabbar);
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.25rem;
  font-size: 0.6875rem;
  font-weight: 700;
  letter-spacing: 0.04em;
  color: var(--color-faint);
}
.tab-link:hover {
  color: var(--color-text);
}
.tab-link:focus-visible {
  outline-offset: -4px;
}
.tab-link.is-active {
  color: var(--color-text);
}
/* Active: a short bone bar on the top edge. */
.tab-link.is-active::before {
  content: '';
  position: absolute;
  top: -1px;
  left: 50%;
  width: 1.5rem;
  height: 2px;
  transform: translateX(-50%);
  background: var(--color-text);
}
/* Raised center button: a gold block with one cut corner, like the cards. */
.my-match {
  min-width: 4.75rem;
  clip-path: polygon(0 0, calc(100% - 10px) 0, 100% 10px, 100% 100%, 0 100%);
}
</style>
