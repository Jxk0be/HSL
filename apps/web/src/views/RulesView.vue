<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import SceneArt from '@/components/brand/SceneArt.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import RuleRow from '@/components/rules/RuleRow.vue'
import RuleCallout from '@/components/rules/RuleCallout.vue'
import { useRulebook } from '@/composables/useRulebook'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useToast } from '@/composables/useToast'
import { allRules, ruleMatches } from '@/lib/rulebook'
import { site } from '@/config/site'

const route = useRoute()
const router = useRouter()
const toast = useToast()
const { book, commit, loading } = useRulebook()
const { season, loading: seasonLoading } = useActiveSeason()

// ---- Search -------------------------------------------------------------
const term = ref('')
const searching = computed(() => term.value.trim().length >= 2)
const results = computed(() => (searching.value ? allRules(book.value).filter((r) => ruleMatches(r, term.value)) : []))
const resultSections = computed(() => {
  const groups = new Map<string, { number: string; title: string; rules: typeof results.value }>()
  for (const r of results.value) {
    const g = groups.get(r.section.number) ?? { number: r.section.number, title: r.section.title, rules: [] }
    g.rules.push(r)
    groups.set(r.section.number, g)
  }
  return [...groups.values()]
})

// ---- Deep links ---------------------------------------------------------
const highlighted = ref<string | null>(null)
let highlightTimer: ReturnType<typeof setTimeout> | undefined

async function goTo(id: string, smooth = true) {
  term.value = ''
  await nextTick()
  const el = document.getElementById(id)
  if (!el) return
  el.scrollIntoView({ behavior: smooth ? 'smooth' : 'auto', block: 'start' })
  if (id.includes('.')) {
    highlighted.value = id
    clearTimeout(highlightTimer)
    highlightTimer = setTimeout(() => (highlighted.value = null), 2200)
  }
}

watch(
  [() => route.hash, loading],
  ([hash, isLoading]) => {
    if (!hash || isLoading) return
    void goTo(decodeURIComponent(hash.slice(1)), false)
  },
  { immediate: true, flush: 'post' },
)

async function copyLink(number: string) {
  const url = `${window.location.origin}/rules#${number}`
  await router.replace({ hash: `#${number}` })
  try {
    await navigator.clipboard.writeText(url)
    toast.success(`Link to rule ${number} copied.`)
  } catch {
    toast.show(url)
  }
}

function jump(number: string) {
  void router.replace({ hash: `#${number}` })
  void goTo(number)
}

// ---- Recent changes -----------------------------------------------------
const CHANGES_SHOWN = 3
const NEW_FOR_DAYS = 14
const showAllChanges = ref(false)
const changes = computed(() => (showAllChanges.value ? book.value.changes : book.value.changes.slice(0, CHANGES_SHOWN)))
/** Entries dated within the last two weeks get a "New" badge (dates that don't parse never do). */
function isNew(date: string | null) {
  const t = date ? Date.parse(date) : NaN
  return Number.isFinite(t) && Date.now() - t < NEW_FOR_DAYS * 86_400_000
}
/** Rule links in an entry (/rules#3.13) scroll in place instead of reloading the page. */
function onChangeClick(e: MouseEvent) {
  const a = (e.target as HTMLElement | null)?.closest('a')
  const hash = a?.getAttribute('href')?.match(/^\/rules#(.+)$/)?.[1]
  if (!hash) return
  e.preventDefault()
  jump(decodeURIComponent(hash))
}

// ---- Active section (table of contents) -----------------------------------
const active = ref<string | null>(null)
let observer: IntersectionObserver | null = null
/** Sections currently inside the "reading band" near the top of the viewport. */
const inBand = new Set<string>()
function observe() {
  observer?.disconnect()
  inBand.clear()
  if (typeof IntersectionObserver === 'undefined') return
  observer = new IntersectionObserver(
    (entries) => {
      for (const e of entries) {
        if (e.isIntersecting) inBand.add(e.target.id)
        else inBand.delete(e.target.id)
      }
      // First section (in document order) inside the band wins.
      const first = book.value.sections.find((s) => inBand.has(s.number))
      if (first && !atBottom()) active.value = first.number
    },
    { rootMargin: '-80px 0px -60% 0px' },
  )
  for (const s of book.value.sections) {
    const el = document.getElementById(s.number)
    if (el) observer.observe(el)
  }
}
// The last sections are too short to reach the reading band, so at the bottom of the page the
// last section is the active one.
function atBottom() {
  return window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 8
}
function onScroll() {
  if (searching.value || !atBottom()) return
  const last = book.value.sections.at(-1)
  if (last) active.value = last.number
}
onMounted(() => window.addEventListener('scroll', onScroll, { passive: true }))

watch([book, searching], async () => {
  await nextTick()
  if (!searching.value) observe()
}, { immediate: true, flush: 'post' })
onBeforeUnmount(() => {
  window.removeEventListener('scroll', onScroll)
  observer?.disconnect()
  clearTimeout(highlightTimer)
})

const updated = computed(() =>
  commit.value ? new Date(commit.value.date).toLocaleDateString(undefined, { dateStyle: 'long' }) : null,
)
const mobileToc = ref<HTMLDetailsElement | null>(null)
function mobileJump(number: string) {
  if (mobileToc.value) mobileToc.value.open = false
  jump(number)
}
</script>

<template>
  <div>
    <!-- Header -->
    <header class="relative isolate overflow-hidden border-b border-line bg-bg">
      <SceneArt name="judges" class="print:hidden" />
      <div class="mx-auto flex max-w-7xl flex-col justify-center px-4 pt-36 pb-6 sm:px-6 sm:pt-48 sm:pb-8 lg:min-h-56 lg:py-6 xl:min-h-64 xl:py-8 print:pt-0">
        <p v-if="seasonLoading" class="eyebrow-line text-accent" aria-hidden="true">&nbsp;</p>
        <p v-else class="eyebrow-line text-accent">{{ season?.name ?? site.name }}</p>
        <h1 class="mt-2 font-heading text-4xl leading-none sm:text-6xl lg:text-5xl xl:text-6xl">Official Rulebook</h1>
        <div class="mt-4 flex max-w-md flex-wrap lg:mt-3 xl:mt-4 items-center gap-x-4 gap-y-2 text-sm text-muted lg:text-xs xl:text-sm">
          <span v-if="book.effective">Effective {{ book.effective }}</span>
          <span v-if="updated" class="flex items-center gap-2">
            <span aria-hidden="true" class="hidden h-3 w-px bg-line-strong sm:inline-block" />
            Last updated <time :datetime="commit?.date">{{ updated }}</time>
          </span>
        </div>
        <div v-for="(p, i) in book.intro" :key="i" class="mt-4 max-w-md text-pretty lg:mt-3 xl:mt-4 text-muted lg:max-w-sm xl:max-w-md print:max-w-none">
          <!-- eslint-disable-next-line vue/no-v-html -- sanitized inline fragment -->
          <p v-html="p.html" />
        </div>
      </div>
    </header>

    <!-- Recent changes (the "Recent changes:" list at the top of rules/rulebook.md) -->
    <div class="mx-auto flex max-w-7xl flex-col gap-4 px-4 pt-6 sm:px-6 print:hidden">
      <p class="text-sm text-muted">
        Looking for how to do something? The <RouterLink to="/guides" class="link">guides</RouterLink> show it step by step.
      </p>
      <section
        v-if="book.changes.length"
        aria-labelledby="changes-title"
        class="chamfer card-accent texture-crack relative border border-line bg-surface p-4 [--card-accent:rgb(236_231_222/0.35)] [--chamfer-line:rgb(236_231_222/0.35)] sm:p-5"
      >
        <div class="flex items-center justify-between gap-3">
          <h2 id="changes-title" class="eyebrow-line text-faint">Recent changes</h2>
          <button
            v-if="book.changes.length > CHANGES_SHOWN"
            type="button"
            class="text-xs font-semibold link"
            :aria-expanded="showAllChanges"
            @click="showAllChanges = !showAllChanges"
          >
            {{ showAllChanges ? 'Show fewer' : `Show all ${book.changes.length}` }}
          </button>
        </div>
        <ol class="mt-3 flex flex-col divide-y divide-line" @click="onChangeClick">
          <li v-for="(c, i) in changes" :key="i" class="flex flex-col gap-1 py-2.5 first:pt-0 last:pb-0 sm:flex-row sm:items-baseline sm:gap-4">
            <span class="flex shrink-0 items-center gap-2 sm:w-44">
              <time v-if="c.date" class="tnum font-heading text-sm whitespace-nowrap text-accent">{{ c.date }}</time>
              <UiBadge v-if="isNew(c.date)" variant="accent">New</UiBadge>
            </span>
            <!-- eslint-disable-next-line vue/no-v-html -- sanitized inline fragment; rule numbers are links -->
            <p class="rule-prose max-w-4xl text-sm text-muted [&_a]:font-mono" v-html="c.html" />
          </li>
        </ol>
      </section>
    </div>

    <div class="mx-auto grid grid-cols-1 max-w-7xl gap-10 px-4 py-6 sm:px-6 lg:grid-cols-[15rem_1fr]">
      <!-- Desktop table of contents -->
      <nav aria-label="Rulebook sections" class="hidden lg:block print:hidden">
        <div class="sticky top-24">
          <p class="eyebrow mb-3 text-muted">Sections</p>
          <ol class="flex flex-col border-l border-line">
            <li v-for="s in book.sections" :key="s.number">
              <a
                :href="`#${s.number}`"
                class="-ml-px flex gap-3 border-l-2 py-1.5 pl-4 text-sm transition-colors"
                :class="active === s.number && !searching ? 'border-accent text-text' : 'border-transparent text-muted hover:text-text'"
                :aria-current="active === s.number && !searching ? 'location' : undefined"
                @click.prevent="jump(s.number)"
              >
                <span class="tnum w-5" :class="active === s.number && !searching ? 'text-accent' : 'text-faint'">{{ s.number }}</span>
                <span>{{ s.title }}</span>
              </a>
            </li>
          </ol>
        </div>
      </nav>

      <div class="min-w-0">
        <!-- Toolbar: search + mobile jump -->
        <div class="mb-8 flex flex-col gap-3 print:hidden" role="search">
          <UiInput v-model="term" label="Search the rules" placeholder="Search the rules, e.g. sub, schedule, 4.2" hide-label>
            <template #prefix>
              <svg viewBox="0 0 20 20" class="size-4" fill="none" aria-hidden="true">
                <circle cx="9" cy="9" r="5.5" stroke="currentColor" stroke-width="1.5" />
                <path d="M13 13l4 4" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
              </svg>
            </template>
          </UiInput>
          <div v-if="searching" class="flex items-center gap-3 text-sm" aria-live="polite">
            <span class="tnum text-muted">{{ results.length }} {{ results.length === 1 ? 'rule matches' : 'rules match' }} “{{ term.trim() }}”</span>
            <button type="button" class="font-heading tracking-wider link" @click="term = ''">Clear</button>
          </div>

          <details ref="mobileToc" class="chamfer group relative border border-line bg-surface lg:hidden">
            <summary class="flex cursor-pointer list-none items-center justify-between px-4 py-3 font-heading text-sm tracking-wider">
              Jump to section
              <svg viewBox="0 0 16 16" class="size-4 text-muted transition-transform group-open:rotate-180" fill="none" aria-hidden="true">
                <path d="M4 6l4 4 4-4" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
              </svg>
            </summary>
            <ol class="grid grid-cols-1 gap-px border-t border-line sm:grid-cols-2">
              <li v-for="s in book.sections" :key="s.number">
                <a
                  :href="`#${s.number}`"
                  class="flex gap-3 px-4 py-2.5 text-sm text-muted hover:bg-surface-2 hover:text-text"
                  @click.prevent="mobileJump(s.number)"
                >
                  <span class="tnum w-5 text-accent">{{ s.number }}</span>{{ s.title }}
                </a>
              </li>
            </ol>
          </details>
        </div>

        <!-- Search results -->
        <div v-if="searching">
          <p v-if="results.length === 0" class="texture-crack border border-dashed border-line-strong px-6 py-10 text-center text-muted">
            No rules match “{{ term.trim() }}”.
          </p>
          <section v-for="g in resultSections" :key="g.number" class="chamfer relative mb-6 border border-line bg-surface p-4 sm:p-6 print:[clip-path:none]">
            <h2 class="mb-2 flex items-baseline gap-3 font-heading text-lg">
              <span class="tnum text-accent">{{ g.number }}</span>{{ g.title }}
            </h2>
            <RuleRow v-for="r in g.rules" :key="r.number" :rule="r" :term="term" @copy="jump" />
          </section>
        </div>

        <!-- Full rulebook -->
        <div v-else class="flex flex-col gap-6">
          <section
            v-for="s in book.sections"
            :id="s.number"
            :key="s.number"
            :aria-labelledby="`section-${s.number}-title`"
            class="chamfer relative scroll-mt-24 border border-line bg-surface p-4 sm:p-8 print:border-0 print:p-0 print:[clip-path:none] print:before:hidden"
          >
            <header class="mb-4 flex items-baseline gap-4 border-b border-line pb-4">
              <span class="tnum text-4xl leading-none font-bold text-accent sm:text-5xl print:text-black" aria-hidden="true">
                {{ s.number.padStart(2, '0') }}
              </span>
              <h2 :id="`section-${s.number}-title`" class="font-heading text-2xl sm:text-3xl">
                <span class="sr-only">Section {{ s.number }}: </span>{{ s.title }}
              </h2>
            </header>
            <template v-for="(b, i) in s.blocks" :key="i">
              <RuleRow v-if="b.kind === 'rule'" :rule="b" :highlighted="highlighted === b.number" @copy="copyLink" />
              <RuleCallout v-else-if="b.kind === 'callout'" :variant="b.variant" :html="b.html" />
              <!-- eslint-disable-next-line vue/no-v-html -- sanitized inline fragment -->
              <p v-else class="rule-prose px-2 py-2 text-muted" v-html="b.html" />
            </template>
          </section>

          <p class="flex flex-wrap items-center gap-2 text-xs text-muted print:hidden">
            <UiBadge variant="outline">Changes</UiBadge>
            Rule changes are announced in Discord and listed under Recent changes at the top of this page.
          </p>
        </div>
      </div>
    </div>
  </div>
</template>
