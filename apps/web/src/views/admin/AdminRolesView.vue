<script setup lang="ts">
import { ref } from 'vue'
import { watchDebounced } from '@vueuse/core'
import PageHeader from '@/components/layout/PageHeader.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import { useReady } from '@/composables/useReady'
import { useStaffRoles, type StaffRole, type UserWithRoles } from '@/composables/useAdmin'
import { ROLE_HELP, roleLabel, sortRoles, STAFF_ROLE_ORDER } from '@/lib/roles'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'

const toast = useToast()
const s = useStaffRoles()
const { staff, results, loading, busy } = s
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the skeleton.
const ready = useReady(() => loading.value)
const query = ref('')
watchDebounced(query, (q) => void s.search(q), { debounce: 300 })

const auth = useAuthStore()
// Every role can be granted, Admin included (several Admins are allowed; the last one can't be removed).
const GRANTABLE: { role: StaffRole; label: string; help: string }[] = STAFF_ROLE_ORDER.map((role) => ({
  role,
  label: roleLabel(role),
  help: ROLE_HELP[role],
}))

async function toggle(u: UserWithRoles, role: StaffRole) {
  const on = !u.roles.includes(role)
  const label = roleLabel(role)
  if (!on && !window.confirm(`Remove ${label} from ${u.name}?`)) return
  if (on && role === 'owner' && !window.confirm(`Make ${u.name} an Admin? Admins can do everything, including changing roles.`)) return
  const r = await s.setRole(u.id, role, on)
  if (r.ok) {
    toast.success(on ? `${u.name} is now ${role === 'owner' ? 'an' : 'a'} ${label}. Their Discord role updates shortly.` : `${label} removed from ${u.name}.`)
    // Removing your own Admin role takes you off this page.
    if (!on && u.id === auth.user?.id) await auth.refresh()
  } else toast.error(r.message)
}

async function togglePlaying(u: UserWithRoles) {
  const next = !u.isPlayer
  if (!next && !window.confirm(`Make ${u.name} non-playing? They come off every player list and can't be on a team.`)) return
  const r = await s.setPlaying(u.id, next)
  if (r.ok) toast.success(next ? `${u.name} can play again.` : `${u.name} no longer plays.`)
  else toast.error(r.message)
}
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Admins only" title="User roles" description="Grant and revoke Admin, Staff, Integrity Director and Caster. Roles sync to Discord automatically." />
    <div class="flex flex-col gap-8 px-4 py-8 sm:px-6">
      <ul class="grid grid-cols-1 gap-3 text-sm sm:grid-cols-2 xl:grid-cols-4">
        <li v-for="g in GRANTABLE" :key="g.role" class="chamfer relative border border-line bg-surface p-4">
          <span class="font-heading text-lg text-text">{{ g.label }}</span>
          <p class="mt-1 text-muted">{{ g.help }}</p>
        </li>
      </ul>

      <section aria-labelledby="find-title" class="flex flex-col gap-3">
        <h2 id="find-title" class="eyebrow-line text-muted">Find someone</h2>
        <div class="max-w-sm"><UiInput v-model="query" label="Search by Discord name" placeholder="At least 2 characters" autocomplete="off" /></div>
        <ul v-if="results.length" class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
          <li v-for="u in results" :key="u.id" class="flex flex-wrap items-center gap-3 px-4 py-3 text-sm">
            <UiAvatar :src="u.avatarUrl" :name="u.name" size="sm" decorative />
            <span class="min-w-40 flex-1">
              <span class="block font-medium">{{ u.name }}</span>
              <span class="text-xs text-muted">{{ u.activisionId ?? 'No Activision ID' }}</span>
            </span>
            <UiButton
              v-for="g in GRANTABLE"
              :key="g.role"
              size="sm"
              :variant="u.roles.includes(g.role) ? 'danger' : 'secondary'"
              :disabled="busy"
              @click="toggle(u, g.role)"
            >
              {{ u.roles.includes(g.role) ? `Remove ${g.label}` : `Make ${g.label}` }}
            </UiButton>
          </li>
        </ul>
        <p v-else-if="query.trim().length >= 2" class="text-sm text-muted">No one found. They need to have logged in to the site once.</p>
      </section>

      <section aria-labelledby="staff-title" class="flex flex-col gap-3">
        <h2 id="staff-title" class="eyebrow-line text-muted">Current staff</h2>
        <div v-if="!ready" role="status" aria-busy="true"><span class="sr-only">Loading…</span><UiPageSkeleton variant="list" :count="3" /></div>
        <ul v-else class="flex flex-col divide-y divide-line chamfer relative border border-line bg-surface">
          <li v-for="u in staff" :key="u.id" class="flex flex-wrap items-center gap-3 px-4 py-3 text-sm">
            <UiAvatar :src="u.avatarUrl" :name="u.name" size="sm" decorative />
            <span class="min-w-40 flex-1 font-medium">{{ u.name }}</span>
            <UiBadge v-for="r in sortRoles(u.roles)" :key="r" :variant="r === 'owner' ? 'accent' : 'neutral'">{{ roleLabel(r) }}</UiBadge>
            <UiBadge v-if="!u.isPlayer" variant="outline">Doesn't play</UiBadge>
            <UiButton size="sm" variant="ghost" :disabled="busy" @click="togglePlaying(u)">
              {{ u.isPlayer ? 'Make non-playing' : 'Let them play' }}<span class="sr-only">: {{ u.name }}</span>
            </UiButton>
            <UiButton v-for="g in GRANTABLE.filter((x) => u.roles.includes(x.role))" :key="g.role" size="sm" variant="ghost" :disabled="busy" @click="toggle(u, g.role)">
              Remove {{ g.label }}<span class="sr-only"> from {{ u.name }}</span>
            </UiButton>
          </li>
        </ul>
        <p class="text-xs text-muted">
          Several people can be Admin, but the last Admin can’t be removed. Non-playing accounts run the league but don’t play: they’re off
          the player, free agent and invite lists and can’t be on a team.
        </p>
        <PublicLogNotice />
      </section>
    </div>
  </div>
</template>
