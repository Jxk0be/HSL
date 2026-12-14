<script setup lang="ts">
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { onClickOutside, onKeyStroke } from '@vueuse/core'
import { ChevronDown } from 'lucide-vue-next'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import PlayoffsButton from './PlayoffsButton.vue'
import SiteSearch from './SiteSearch.vue'
import UserMenu from './UserMenu.vue'
import { mainNav, site } from '@/config/site'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { isNavActive, navIcons } from './navIcons'

/**
 * The app header: logo left, main nav centered (lg and up, with a "More" menu for the rest), account
 * right. Below lg the nav lives in the phone tab bar and the More sheet, so the header shows only the
 * logo and the account.
 */
const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const toast = useToast()
const id = useId()

const visible = computed(() => mainNav.filter((i) => (!i.auth || auth.isSignedIn) && (!i.staff || auth.isStaff)))
const headerItems = computed(() => visible.value.filter((i) => i.header))
const moreItems = computed(() => visible.value.filter((i) => !i.header))
const moreActive = computed(() => moreItems.value.some((i) => isNavActive(i.to, route.path)))

const open = ref(false)
const root = useTemplateRef<HTMLElement>('root')
const trigger = useTemplateRef<HTMLButtonElement>('trigger')
const menu = useTemplateRef<HTMLElement>('menu')

function links(): HTMLElement[] {
  return Array.from(menu.value?.querySelectorAll<HTMLElement>('a') ?? [])
}
async function toggle() {
  open.value = !open.value
  if (open.value) {
    await nextTick()
    links()[0]?.focus()
  }
}
function close(refocus = true) {
  if (!open.value) return
  open.value = false
  if (refocus) trigger.value?.focus()
}
function onMenuKey(e: KeyboardEvent) {
  const items = links()
  const i = items.indexOf(document.activeElement as HTMLElement)
  if (e.key === 'ArrowDown') items[(i + 1) % items.length]?.focus()
  else if (e.key === 'ArrowUp') items[(i - 1 + items.length) % items.length]?.focus()
  else if (e.key === 'Home') items[0]?.focus()
  else if (e.key === 'End') items[items.length - 1]?.focus()
  else return
  e.preventDefault()
}

onClickOutside(root, () => close(false))
onKeyStroke('Escape', () => close())
watch(() => route.fullPath, () => close(false))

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

      <nav aria-label="Main" class="hidden min-w-0 flex-1 justify-center lg:flex">
        <ul class="flex items-stretch">
          <li v-for="item in headerItems" :key="item.to" class="flex">
            <RouterLink
              :to="item.to"
              class="nav-link"
              :class="isNavActive(item.to, route.path) ? 'is-active' : ''"
              :aria-current="isNavActive(item.to, route.path) ? 'page' : undefined"
            >
              {{ item.label }}
            </RouterLink>
          </li>
          <li ref="root" class="relative flex">
            <button
              ref="trigger"
              type="button"
              class="nav-link gap-1"
              :class="moreActive ? 'is-active' : open ? 'text-text' : ''"
              aria-haspopup="true"
              :aria-expanded="open"
              :aria-controls="`${id}-more`"
              @click="toggle"
            >
              More
              <ChevronDown class="size-3.5 transition-transform" :class="open ? 'rotate-180' : ''" aria-hidden="true" />
            </button>
            <nav
              v-show="open"
              :id="`${id}-more`"
              ref="menu"
              aria-label="More pages"
              class="chamfer absolute top-full left-1/2 z-40 mt-px w-56 -translate-x-1/2 border border-line-strong bg-surface-2 py-1.5 shadow-pop [--chamfer-line:var(--color-line-strong)]"
              @keydown="onMenuKey"
            >
              <RouterLink
                v-for="item in moreItems"
                :key="item.to"
                :to="item.to"
                class="flex items-center gap-3 px-4 py-2.5 text-sm hover:bg-surface-3 focus-visible:bg-surface-3 focus-visible:outline-offset-[-2px]"
                :class="isNavActive(item.to, route.path) ? 'text-text' : 'text-muted hover:text-text'"
                :aria-current="isNavActive(item.to, route.path) ? 'page' : undefined"
              >
                <component :is="navIcons[item.icon]" class="size-4 text-faint" aria-hidden="true" />
                <span class="flex-1">{{ item.label }}</span>
                <span v-if="isNavActive(item.to, route.path)" class="size-1.5 bg-text" aria-hidden="true" />
              </RouterLink>
            </nav>
          </li>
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
        <UserMenu v-else />
      </div>
    </div>
  </header>
</template>

<style scoped>
.nav-link {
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
.nav-link:hover {
  color: var(--color-text);
}
.nav-link:focus-visible {
  outline-offset: -4px;
}
/* Active: bone text and a bone hairline on the header's bottom edge. */
.nav-link.is-active {
  color: var(--color-text);
}
.nav-link.is-active::after {
  content: '';
  position: absolute;
  right: 0.5rem;
  bottom: -1px;
  left: 0.5rem;
  height: 2px;
  background: var(--color-text);
}
@media (min-width: 80rem) {
  .nav-link {
    padding: 0 1rem;
  }
  .nav-link.is-active::after {
    right: 1rem;
    left: 1rem;
  }
}
</style>
