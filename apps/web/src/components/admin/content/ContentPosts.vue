<script setup lang="ts">
import { computed, ref } from 'vue'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useActionsMenu, type RowAction } from '@/composables/useActionsMenu'
import { useContentPosts, type ContentPost } from '@/composables/useAdmin'
import { useToast } from '@/composables/useToast'

const toast = useToast()
const c = useContentPosts()
const { posts, loading, busy } = c
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)
const activeOnly = ref(true)
const shown = computed(() => (activeOnly.value ? posts.value.filter((p) => p.active) : posts.value))

async function setActive(p: ContentPost, active: boolean) {
  const r = await c.setActive(p.id, active)
  if (r.ok) toast.success(active ? 'Post is showing again.' : 'Post hidden.')
  else toast.error(r.message)
}
// Delete, after a confirm modal
const deleteOpen = ref(false)
const deleting = ref<ContentPost | null>(null)
async function confirmDelete() {
  const p = deleting.value
  if (!p) return
  const r = await c.remove(p.id)
  if (!r.ok) return toast.error(r.message)
  deleteOpen.value = false
  toast.success('Post deleted.')
}

// Actions menu (same pattern as Matches & results)
const menu = useActionsMenu()
const openId = menu.openId
type Action = 'active' | 'page' | 'delete'
function actionsFor(p: ContentPost): RowAction<Action>[] {
  return [
    p.active
      ? { key: 'active', label: 'Hide the post', hint: 'Takes it off the Free agents page; you can show it again' }
      : { key: 'active', label: 'Show the post again', hint: 'Puts it back on the Free agents page' },
    { key: 'page', label: 'Open the player page', hint: 'Their profile, stats and match history', to: `/players/${p.userId}` },
    { key: 'delete', label: 'Delete the post', hint: "Removes it for good; this can't be undone", danger: true },
  ]
}
async function run(p: ContentPost, a: Action) {
  if (a === 'delete') {
    deleting.value = p
    deleteOpen.value = true
  } else if (a === 'active') {
    await setActive(p, !p.active)
    menu.close()
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <UiCheckbox v-model="activeOnly" label="Active posts only" />
    <PublicLogNotice />
    <UiLoader v-if="!ready" />
    <ul v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
      <li v-if="!shown.length" class="px-4 py-3 text-sm text-muted">No posts.</li>
      <li v-for="p in shown" :key="p.id" class="px-4 py-3 text-sm">
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2" v-bind="menu.rowProps(p.id)">
          <span class="min-w-48 flex-1">
            <RouterLink :to="`/players/${p.userId}`" class="font-medium link-hover">{{ p.player }}</RouterLink>
            <span class="block text-xs text-muted">{{ p.platform }}<template v-if="p.role"> · {{ p.role }}</template> · <LeagueTime :iso="p.createdAt" /></span>
            <span v-if="p.note" class="mt-1 block text-muted">{{ p.note }}</span>
          </span>
          <UiBadge :variant="p.active ? 'win' : 'neutral'">{{ p.active ? 'Active' : 'Hidden' }}</UiBadge>
          <ActionsButton :id="menu.buttonId(p.id)" :menu-id="menu.menuId(p.id)" :open="openId === p.id" :subject="`${p.player}'s post`" @toggle="menu.toggle(p.id)" />
        </div>
        <ActionsMenu
          v-if="openId === p.id"
          :id="menu.menuId(p.id)"
          :subject="`${p.player}'s post`"
          :actions="actionsFor(p)"
          :disabled="busy"
          @select="run(p, $event)"
          @close="menu.close"
          @escape="menu.closeToButton(p.id)"
        />
      </li>
    </ul>

    <UiModal v-model="deleteOpen" title="Delete this post?">
      <div v-if="deleting" class="flex flex-col gap-4 text-sm">
        <p>{{ deleting.player }}'s free agent post is removed for good. To take it down for now, hide it instead.</p>
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="deleteOpen = false">Cancel</UiButton>
          <UiButton variant="danger" :loading="busy" @click="confirmDelete">Delete post</UiButton>
        </div>
      </div>
    </UiModal>
  </div>
</template>
