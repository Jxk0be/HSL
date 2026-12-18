<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { useTeamBanAdmin, type TeamBanPreview } from '@/composables/useTeamBans'
import { useToast } from '@/composables/useToast'
import { memberRoleLabel, type MemberRole } from '@/lib/teams'
import { roleLabel } from '@/lib/roles'
import { slotName } from '@/lib/bracket'
import { tagMatches } from '@/lib/teamBans'

/**
 * Ban a whole team from the league (Control center → Content → Teams, Admins only): a bottom sheet
 * on phones, a side drawer from 640px. Shows exactly what happens, needs a public reason and the tag typed.
 */
const props = defineProps<{ teamId: string | null }>()
const emit = defineEmits<{ banned: [] }>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const toast = useToast()
const admin = useTeamBanAdmin()
const preview = ref<TeamBanPreview | null>(null)
const loading = ref(false)
const loadError = ref<string | null>(null)
const reason = ref('')
const typed = ref('')
const error = ref<string | null>(null)

watch(open, async (v) => {
  if (!v || !props.teamId) return
  reason.value = ''
  typed.value = ''
  error.value = null
  loadError.value = null
  preview.value = null
  loading.value = true
  const r = await admin.preview(props.teamId)
  loading.value = false
  if (r.ok) preview.value = r.value
  else loadError.value = r.message
})

const staffOnTeam = computed(() => preview.value?.players.find((p) => p.staff_role) ?? null)
const meOnTeam = computed(() => preview.value?.players.some((p) => p.is_me) ?? false)
const blocked = computed(
  () => !preview.value || !!preview.value.team.banned_at || preview.value.team.season_status === 'complete' || !!staffOnTeam.value || meOnTeam.value,
)
const confirmed = computed(() => (preview.value ? tagMatches(typed.value, preview.value.team.tag) : false))
const reasonOk = computed(() => reason.value.trim().length >= 3 && reason.value.trim().length <= 500)

const matchLabel = (m: TeamBanPreview['forfeits'][number]) => (m.bracket_slot ? `${slotName(m.bracket_slot) ?? m.bracket_slot}: ${m.label}` : m.label)
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`

async function onConfirm() {
  const p = preview.value
  if (!p || blocked.value) return
  if (!reasonOk.value) return void (error.value = 'Give a reason (3 to 500 characters).')
  if (!confirmed.value) return void (error.value = `Type ${p.team.tag} to confirm.`)
  error.value = null
  const r = await admin.ban(p.team.id, reason.value.trim(), typed.value)
  if (!r.ok) return void (error.value = r.message)
  open.value = false
  toast.success(
    `${p.team.name} is banned. ${plural(r.value.players, 'player', 'players')} banned, ${plural(r.value.forfeits, 'match', 'matches')} forfeited. Discord cleanup is running.`,
  )
  emit('banned')
}
</script>

<template>
  <UiModal v-model="open" variant="drawer" title="Ban team from the league" :description="preview ? `${preview.team.name} [${preview.team.tag}]` : undefined">
    <p v-if="loading" role="status" class="text-sm text-muted">Checking the team…</p>
    <p v-else-if="loadError" role="alert" class="text-sm text-loss">{{ loadError }}</p>
    <form v-else-if="preview" class="flex flex-col gap-5" @submit.prevent="onConfirm">
      <div v-if="preview.team.banned_at" role="alert" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">This team is already banned.</div>
      <div v-else-if="meOnTeam" role="alert" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">You're on this team, so another Admin has to ban it.</div>
      <div v-else-if="staffOnTeam" role="alert" class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">
        {{ staffOnTeam.name }} is {{ roleLabel(staffOnTeam.staff_role ?? '') }}. Take the role off on User roles first.
      </div>

      <div class="card-accent border border-line bg-surface-2 px-4 py-3 [--card-accent:rgb(236_231_222/0.35)]">
        <p class="eyebrow mb-1 text-muted">What happens</p>
        <ul class="flex list-disc flex-col gap-1 pl-4 text-sm">
          <li>The team is marked banned everywhere on the site: team page, rosters, standings, matches, the bracket and its players' pages. Its results and stats stay as played.</li>
          <li v-if="preview.forfeits.length">
            {{ plural(preview.forfeits.length, 'unplayed match becomes a forfeit loss', 'unplayed matches become forfeit losses') }}, so the opponent wins and advances:
            <ul class="mt-1 flex flex-col gap-0.5 pl-1 text-muted">
              <li v-for="m in preview.forfeits" :key="m.id">{{ matchLabel(m) }}</li>
            </ul>
          </li>
          <li v-else>No unplayed matches to forfeit.</li>
          <li v-if="preview.disputed">{{ plural(preview.disputed, 'disputed match stays', 'disputed matches stay') }} as it is. Settle it on Disputes.</li>
          <li>{{ plural(preview.players.length, 'person on the roster is', 'people on the roster are') }} banned from the league for good and banned from the Discord server:</li>
        </ul>
        <ul class="mt-2 flex flex-col gap-1 text-sm">
          <li v-for="p in preview.players" :key="p.id" class="flex flex-wrap items-center gap-2">
            <span class="font-medium">{{ p.name }}</span>
            <UiBadge variant="outline">{{ memberRoleLabel(p.role as MemberRole) }}</UiBadge>
            <UiBadge v-if="!p.in_discord" variant="neutral">No Discord linked</UiBadge>
          </li>
        </ul>
        <ul class="mt-2 flex list-disc flex-col gap-1 pl-4 text-sm">
          <li>Discord: the team role and {{ plural(preview.channels, 'channel that isn\'t archived is', 'channels that aren\'t archived are') }} deleted (team text and voice, open match channels). Archived match channels stay.</li>
          <li>Its recruiting post, free agent posts and pending invites are closed. The roster is frozen.</li>
        </ul>
        <p class="mt-2 text-xs text-muted">There's no undo button. Player bans can be lifted one by one on Players &amp; bans, but Discord bans have to be lifted in the server.</p>
      </div>

      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-reason`" class="eyebrow text-muted">Reason (public: shown on the team page and in the audit log)</label>
        <textarea
          :id="`${id}-reason`"
          v-model="reason"
          rows="3"
          maxlength="500"
          :disabled="blocked"
          class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>
      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-confirm`" class="eyebrow text-muted">
          Type <span class="text-text normal-case">{{ preview.team.tag }}</span> to confirm
        </label>
        <input
          :id="`${id}-confirm`"
          v-model="typed"
          type="text"
          autocomplete="off"
          spellcheck="false"
          :disabled="blocked"
          class="h-11 border border-line-strong bg-surface-2 px-3 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>

      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" variant="danger" :loading="admin.busy.value" :disabled="blocked || !confirmed || !reasonOk">Ban team</UiButton>
      </div>
    </form>
  </UiModal>
</template>
