<script setup lang="ts">
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useEventListener } from '@vueuse/core'
import { Search, X } from 'lucide-vue-next'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { useSiteSearch } from '@/composables/useSiteSearch'
import { useAuthStore } from '@/stores/auth'

/**
 * The header's search: a bar (an icon where space is tight) that opens a search panel for teams and
 * players. Ctrl/Cmd+K or "/" opens it; arrows and Enter pick a result.
 */
const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const id = useId()
const { query, results, ready, error, prepare } = useSiteSearch()

const open = ref(false)
const active = ref(0)
const dialog = useTemplateRef<HTMLDialogElement>('dialog')
const input = useTemplateRef<HTMLInputElement>('input')
const list = useTemplateRef<HTMLElement>('list')

const typed = computed(() => query.value.trim().length > 0)
const links = computed(() => [
  ...results.value.teams.map((t) => `/teams/${t.id}`),
  ...results.value.players.map((p) => `/players/${p.id}`),
])
const status = computed(() => {
  if (!typed.value || !ready.value) return ''
  const n = links.value.length
  return n === 0 ? 'No results' : `${n} ${n === 1 ? 'result' : 'results'}`
})
const optionId = (i: number) => `${id}-option-${i}`

async function show() {
  void prepare()
  open.value = true
  await nextTick()
  if (!dialog.value?.open) dialog.value?.showModal()
  input.value?.focus()
  input.value?.select()
}
function hide() {
  dialog.value?.close()
}
function pick(i: number) {
  const to = links.value[i]
  if (!to) return
  hide()
  query.value = ''
  void router.push(to)
}
function move(step: number) {
  const n = links.value.length
  if (!n) return
  active.value = (active.value + step + n) % n
  void nextTick(() => list.value?.querySelector('[aria-selected="true"]')?.scrollIntoView({ block: 'nearest' }))
}
function onKey(e: KeyboardEvent) {
  if (e.isComposing) return
  if (e.key === 'ArrowDown') move(1)
  else if (e.key === 'ArrowUp') move(-1)
  else if (e.key === 'Enter') pick(active.value)
  else return
  e.preventDefault()
}

watch(query, () => (active.value = 0))
watch(() => route.fullPath, hide)
useEventListener(window, 'keydown', (e: KeyboardEvent) => {
  const combo = (e.ctrlKey || e.metaKey) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === 'k'
  const t = e.target as HTMLElement | null
  const typing = t?.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(t?.tagName ?? '')
  const slash = e.key === '/' && !e.ctrlKey && !e.metaKey && !e.altKey && !typing
  // Leave any other open dialog (a form, a menu) alone.
  if ((!combo && !slash) || document.querySelector('dialog[open]')) return
  e.preventDefault()
  void show()
})
</script>

<template>
  <button
    type="button"
    class="chamfer chamfer-sm ring-focus relative flex size-10 shrink-0 items-center justify-center gap-2 border border-line bg-surface text-sm text-muted transition-colors hover:border-line-strong hover:text-text xl:w-52 xl:justify-start xl:px-3"
    aria-label="Search teams and players"
    aria-haspopup="dialog"
    :aria-expanded="open"
    @pointerenter="prepare"
    @click="show"
  >
    <Search class="size-4 shrink-0" aria-hidden="true" />
    <span class="hidden truncate xl:inline" aria-hidden="true">Search teams, players</span>
    <kbd class="ml-auto hidden border border-line px-1.5 font-mono text-xs text-faint xl:inline" aria-hidden="true">/</kbd>
  </button>

  <Teleport to="body">
    <dialog
      ref="dialog"
      aria-label="Search teams and players"
      class="search-panel chamfer mx-auto mt-3 mb-0 max-h-[min(40rem,calc(100dvh-1.5rem))] w-[calc(100%-1.5rem)] max-w-xl border border-line-strong bg-surface p-0 text-text shadow-pop [--chamfer-line:var(--color-line-strong)] backdrop:bg-black/75 backdrop:backdrop-blur-[2px] sm:mt-[12dvh] sm:max-h-[min(40rem,76dvh)]"
      @close="open = false"
      @click="(e) => e.target === dialog && hide()"
    >
      <div v-if="open" class="flex max-h-[inherit] flex-col">
        <div class="flex shrink-0 items-center gap-3 border-b border-line pr-5 pl-4">
          <Search class="size-5 shrink-0 text-muted" aria-hidden="true" />
          <input
            ref="input"
            v-model="query"
            type="text"
            role="combobox"
            aria-autocomplete="list"
            aria-label="Search teams and players"
            :aria-expanded="links.length > 0"
            :aria-controls="`${id}-list`"
            :aria-activedescendant="links.length ? optionId(active) : undefined"
            :placeholder="auth.isSignedIn ? 'Team, tag, Activision ID or Discord name' : 'Team, tag or Activision ID'"
            class="h-14 min-w-0 flex-1 bg-transparent text-base outline-none placeholder:text-faint"
            autocomplete="off"
            autocapitalize="off"
            spellcheck="false"
            enterkeyhint="go"
            @keydown="onKey"
          />
          <button type="button" class="grid size-10 shrink-0 place-items-center text-muted hover:text-text" aria-label="Close search" @click="hide">
            <X class="size-5" aria-hidden="true" />
          </button>
        </div>
        <p class="sr-only" role="status">{{ status }}</p>

        <div :id="`${id}-list`" ref="list" role="listbox" aria-label="Results" class="min-h-0 overflow-y-auto">
          <div v-if="results.teams.length" role="group" :aria-labelledby="`${id}-teams`" class="py-2">
            <p :id="`${id}-teams`" class="eyebrow px-4 py-2 text-faint">Teams</p>
            <RouterLink
              v-for="(t, i) in results.teams"
              :id="optionId(i)"
              :key="t.id"
              :to="links[i]!"
              role="option"
              tabindex="-1"
              :aria-selected="active === i"
              class="flex items-center gap-3 px-4 py-2.5"
              :class="active === i ? 'bg-surface-3' : ''"
              @pointermove="active = i"
              @click.exact.prevent="pick(i)"
            >
              <TeamLogo :tag="t.tag" :logo-url="t.logoUrl" size="sm" decorative />
              <span class="min-w-0 flex-1 truncate font-medium">{{ t.name }}</span>
              <span class="shrink-0 text-xs text-muted">{{ t.tag }}<template v-if="t.pastSeason"> · {{ t.pastSeason }}</template></span>
            </RouterLink>
          </div>
          <div v-if="results.players.length" role="group" :aria-labelledby="`${id}-players`" class="py-2" :class="results.teams.length ? 'border-t border-line' : ''">
            <p :id="`${id}-players`" class="eyebrow px-4 py-2 text-faint">Players</p>
            <CardBackdrop v-for="(p, j) in results.players" :key="p.id" :card="p.callingCard" still>
              <RouterLink
                :id="optionId(results.teams.length + j)"
                :to="links[results.teams.length + j]!"
                role="option"
                tabindex="-1"
                :aria-selected="active === results.teams.length + j"
                class="flex items-center gap-3 px-4 py-2.5"
                :class="active === results.teams.length + j ? (p.callingCard ? 'bg-text/15' : 'bg-surface-3') : ''"
                @pointermove="active = results.teams.length + j"
                @click.exact.prevent="pick(results.teams.length + j)"
              >
                <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
                <span class="min-w-0 flex-1">
                  <span class="block truncate font-medium">{{ p.name }}</span>
                  <span v-if="p.activisionId && p.activisionId !== p.name" class="block truncate text-xs text-muted">{{ p.activisionId }}</span>
                </span>
                <span class="max-w-[45%] shrink-0 truncate text-xs text-muted">{{ p.team?.name ?? 'No team' }}</span>
              </RouterLink>
            </CardBackdrop>
          </div>
        </div>

        <div v-if="error" role="alert" class="flex items-center justify-between gap-4 px-4 py-5 text-sm text-loss">
          {{ error }}
          <button type="button" class="link" @click="prepare">Try again</button>
        </div>
        <p v-else-if="typed && !ready" class="px-4 py-5 text-sm text-muted">Loading teams and players…</p>
        <p v-else-if="typed && !links.length" class="px-4 py-5 text-sm text-muted">
          Nothing matches “{{ query.trim() }}”.<template v-if="!auth.isSignedIn"> Sign in to search by Discord name.</template>
        </p>
        <p v-else-if="!typed" class="px-4 py-5 text-sm text-muted">
          Close spellings work too.<template v-if="!auth.isSignedIn"> Sign in to search by Discord name.</template>
        </p>
      </div>
    </dialog>
  </Teleport>
</template>

<style scoped>
.search-panel[open] {
  animation: search-in 160ms cubic-bezier(0.22, 1, 0.36, 1);
}
@keyframes search-in {
  from {
    opacity: 0;
    transform: translateY(-8px);
  }
}
</style>
