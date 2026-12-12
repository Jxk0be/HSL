<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import AchievementMedal from '@/components/achievements/AchievementMedal.vue'
import AchievementFormModal from '@/components/admin/achievements/AchievementFormModal.vue'
import GiveAchievementModal from '@/components/admin/achievements/GiveAchievementModal.vue'
import XpValuesPanel from '@/components/admin/achievements/XpValuesPanel.vue'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useAchievementAdmin, type AdminAchievement } from '@/composables/useAchievementAdmin'
import { useActionsMenu, type RowAction } from '@/composables/useActionsMenu'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { goalLine } from '@/lib/achievementGoals'
import { RARITY_LABELS } from '@/lib/achievements'

/** Control center → Achievements: Admin and Staff manage the achievements players unlock; Admins also set the XP values. */
const toast = useToast()
const admin = useAchievementAdmin()
const { achievements, modes, seasons, loading, failed, busy, xpFor } = admin
const ready = useReady(() => loading.value)

type Filter = 'active' | 'retired' | 'all'
const filter = ref<Filter>('active')
const matches = (a: AdminAchievement, f: Filter) => f === 'all' || a.active === (f === 'active')
const tabs = computed(() =>
  (['active', 'retired', 'all'] as const).map((value) => ({
    value,
    label: { active: 'Active', retired: 'Retired', all: 'All' }[value],
    count: achievements.value.filter((a) => matches(a, value)).length,
  })),
)
const shown = computed(() => achievements.value.filter((a) => matches(a, filter.value)))

const nameOf = (list: readonly { id: string; name: string }[], id: string | null) => list.find((x) => x.id === id)?.name ?? null
const goal = (a: AdminAchievement) => goalLine(a.metric, a.target, nameOf(modes.value, a.modeId), nameOf(seasons.value, a.seasonId))
const holders = (a: AdminAchievement) => (a.holderIds.length === 1 ? '1 player' : `${a.holderIds.length.toLocaleString('en-US')} players`)

// ---- Modals (one achievement at a time) --------------------------------------------------------
const selected = ref<AdminAchievement | null>(null)
const formOpen = ref(false)
const handOpen = ref(false)
const handMode = ref<'give' | 'take'>('give')
const deleteOpen = ref(false)
const deleteError = ref('')
function openForm(a: AdminAchievement | null) {
  selected.value = a
  formOpen.value = true
}

// ---- Row actions -------------------------------------------------------------------------------
const menu = useActionsMenu()
const openId = menu.openId
type Action = 'edit' | 'give' | 'take' | 'retire' | 'restore' | 'delete'
function actionsFor(a: AdminAchievement): RowAction<Action>[] {
  const held = a.holderIds.length > 0
  const list: RowAction<Action>[] = [
    { key: 'edit', label: 'Edit', hint: held ? 'Name, challenge text, rarity and picture' : 'Name, goal, rarity and picture' },
  ]
  if (a.metric === 'manual' && a.active) list.push({ key: 'give', label: 'Give to a player', hint: 'They unlock it right away' })
  if (a.metric === 'manual' && held) list.push({ key: 'take', label: 'Take back', hint: 'Removes it and its XP from a player' })
  list.push(
    a.active
      ? { key: 'retire', label: 'Retire', hint: held ? 'Players who have it keep it; nobody new can unlock it' : 'Takes it off the list; you can bring it back' }
      : { key: 'restore', label: 'Bring back', hint: 'Players can unlock it again' },
  )
  if (!held) list.push({ key: 'delete', label: 'Delete', hint: "Removes it for good; possible because nobody has it", danger: true })
  return list
}
async function run(a: AdminAchievement, action: Action) {
  selected.value = a
  if (action === 'edit') formOpen.value = true
  else if (action === 'give' || action === 'take') {
    handMode.value = action
    handOpen.value = true
  } else if (action === 'delete') {
    deleteError.value = ''
    deleteOpen.value = true
  } else {
    const r = await admin.setActive(a, action === 'restore')
    if (!r.ok) return void toast.error(r.message)
    toast.success(action === 'restore' ? `${a.name} is back.` : `${a.name} is retired.`)
    menu.close()
  }
}
async function confirmDelete() {
  const a = selected.value
  if (!a) return
  const r = await admin.remove(a)
  if (!r.ok) return void (deleteError.value = r.message)
  toast.success(`${a.name} is deleted.`)
  deleteOpen.value = false
}
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Control center" title="Achievements" description="Challenges players unlock for a medal and XP. Progress updates every 2 minutes.">
      <template #actions>
        <UiButton :disabled="!ready || failed" @click="openForm(null)">New achievement</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready" class="flex flex-col gap-8">
        <p v-if="failed" role="alert" class="text-sm text-loss">Couldn't load everything. Refresh the page to try again.</p>
        <section aria-label="Achievements" class="flex flex-col gap-3">
          <PublicLogNotice />
          <UiTabs v-model="filter" :tabs="tabs" label="Filter achievements" variant="pill">
            <ul class="chamfer relative mt-1 flex flex-col divide-y divide-line border border-line bg-surface" role="list">
              <li v-if="!shown.length" class="px-4 py-3 text-sm text-muted">{{ filter === 'retired' ? 'Nothing is retired.' : 'No achievements yet.' }}</li>
              <li v-for="a in shown" :key="a.id" class="px-4 py-3 text-sm">
                <div class="flex flex-wrap items-center gap-x-4 gap-y-2 sm:flex-nowrap" v-bind="menu.rowProps(a.id)">
                  <AchievementMedal :rarity="a.rarity" :icon="a.icon" :image-url="a.imageUrl" :locked="!a.active" :size="52" />
                  <div class="min-w-0 flex-1 basis-40">
                    <h3 class="flex flex-wrap items-center gap-x-2 gap-y-1 font-semibold">
                      {{ a.name }}<UiBadge v-if="!a.active">Retired</UiBadge>
                    </h3>
                    <p class="break-words">{{ a.description }}</p>
                    <p class="text-xs text-muted">{{ goal(a) }}</p>
                  </div>
                  <dl class="flex flex-1 items-baseline gap-x-4 text-xs sm:flex-none sm:text-right">
                    <div class="sm:w-32">
                      <dt class="sr-only">Rarity and XP</dt>
                      <dd>{{ RARITY_LABELS[a.rarity] }} <span class="tnum text-muted">+{{ xpFor(a.rarity).toLocaleString('en-US') }} XP</span></dd>
                    </div>
                    <div class="sm:w-20">
                      <dt class="sr-only">Who has it</dt>
                      <dd class="tnum" :class="a.holderIds.length ? '' : 'text-muted'">{{ holders(a) }}</dd>
                    </div>
                  </dl>
                  <ActionsButton :id="menu.buttonId(a.id)" :menu-id="menu.menuId(a.id)" :open="openId === a.id" :subject="a.name" @toggle="menu.toggle(a.id)" />
                </div>
                <ActionsMenu
                  v-if="openId === a.id"
                  :id="menu.menuId(a.id)"
                  :subject="a.name"
                  :actions="actionsFor(a)"
                  :disabled="busy"
                  @select="run(a, $event)"
                  @close="menu.close"
                  @escape="menu.closeToButton(a.id)"
                />
              </li>
            </ul>
          </UiTabs>
        </section>

        <XpValuesPanel :admin="admin" />
      </UiLoadGate>
    </div>

    <AchievementFormModal v-model="formOpen" :admin="admin" :achievement="selected" />
    <GiveAchievementModal v-model="handOpen" :admin="admin" :achievement="selected" :mode="handMode" />

    <UiModal v-model="deleteOpen" :title="selected ? `Delete ${selected.name}?` : 'Delete achievement?'" size="sm">
      <div class="flex flex-col gap-4 text-sm">
        <p>Nobody has it, so it can be removed for good, picture included. This can't be undone. To keep it for later, retire it instead.</p>
        <p v-if="deleteError" role="alert" class="text-loss">{{ deleteError }}</p>
        <PublicLogNotice />
      </div>
      <template #footer>
        <UiButton variant="ghost" @click="deleteOpen = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="busy" @click="confirmDelete">Delete achievement</UiButton>
      </template>
    </UiModal>
  </div>
</template>
