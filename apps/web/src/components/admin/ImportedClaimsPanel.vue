<script setup lang="ts">
import { computed, ref, useId } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import { useToast } from '@/composables/useToast'
import type { StaffClaim, useStaffImportedClaims } from '@/composables/useImportedClaims'
import { ACTIVISION_COMPARE_LABELS, CLAIM_STATUS_LABELS, activisionCompare, rosterLabel } from '@/lib/importedClaims'
import { importedStatLine, linkConsequence } from '@/lib/importedPlayers'

/** Control center → Imported players → Claims: Season 1 players claiming their imported row. */
const props = defineProps<{ data: ReturnType<typeof useStaffImportedClaims> }>()
const emit = defineEmits<{ changed: [] }>()
const toast = useToast()
const id = useId()
const { claims, review } = props.data

const pending = computed(() => claims.value.filter((c) => c.status === 'pending'))
const reviewed = computed(() => claims.value.filter((c) => c.status !== 'pending'))

const accountName = (c: StaffClaim) => c.user.discordName ?? c.user.activisionId ?? 'Unnamed account'
const when = (iso: string) => new Date(iso).toLocaleString(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })
const teamLine = (c: StaffClaim) =>
  c.imported.team ? `${c.imported.team.name} [${c.imported.team.tag}]${rosterLabel(c.imported) ? ` · ${rosterLabel(c.imported)}` : ''}` : 'No team'

// Approve / deny through one confirm modal.
const target = ref<StaffClaim | null>(null)
const approving = ref(true)
const note = ref('')
const busy = ref(false)
const error = ref<string | null>(null)
const open = ref(false)

function start(c: StaffClaim, approve: boolean) {
  target.value = c
  approving.value = approve
  note.value = ''
  error.value = null
  open.value = true
}

async function confirm() {
  const c = target.value
  if (!c) return
  if (!approving.value && !note.value.trim()) {
    error.value = 'Give a reason. The player sees it.'
    return
  }
  busy.value = true
  const r = await review(c.id, approving.value, note.value)
  busy.value = false
  if (!r.ok) {
    error.value = r.message
    return
  }
  open.value = false
  emit('changed')
  if (!approving.value) toast.success('Claim denied. The bot DMs the player.')
  else if (r.value.result === 'claimed_no_roster') toast.success('Linked, but they weren’t added to the roster: see the note on the player.')
  else toast.success('Approved and linked. The bot DMs the player.')
}

const consequence = computed(() => {
  const c = target.value
  if (!c) return ''
  const base = linkConsequence(
    { name: c.imported.name, role: c.imported.role, isCaptain: c.imported.isCaptain, team: c.imported.team ? { name: c.imported.team.name, status: 'approved', hasCaptain: true } : null },
    accountName(c),
  )
  return c.otherPending ? `${base} The ${c.otherPending === 1 ? 'other claim' : `${c.otherPending} other claims`} on this player are denied.` : base
})
</script>

<template>
  <section :id="'claims'" :aria-labelledby="`${id}-h`" class="flex scroll-mt-24 flex-col gap-3">
    <h2 :id="`${id}-h`" class="eyebrow-line text-muted">
      Claims<span v-if="pending.length" class="tnum"> · {{ pending.length }} waiting</span>
    </h2>
    <p class="text-sm text-muted">
      Players who signed in and say they're one of these Season 1 players. Compare the account with the old site's row, then approve (links it like Link account) or deny with a reason. The bot DMs them either way.
    </p>
    <p v-if="!pending.length" class="text-sm text-muted">No claims waiting.</p>
    <ul v-else class="grid grid-cols-1 gap-3 xl:grid-cols-2">
      <li
        v-for="c in pending"
        :key="c.id"
        class="chamfer relative flex flex-col gap-3 border border-line bg-surface p-4 card-accent [--chamfer-line:var(--color-line)]"
        :class="c.recused ? 'opacity-70' : ''"
      >
        <div class="flex items-center gap-3">
          <UiAvatar :src="c.user.avatarUrl" :name="accountName(c)" size="md" decorative />
          <div class="min-w-0 flex-1">
            <p class="font-semibold break-all">{{ accountName(c) }}</p>
            <p class="text-xs text-muted">
              Claimed {{ when(c.createdAt) }}<template v-if="c.user.teamTag"> · now on {{ c.user.teamTag }}</template>
            </p>
          </div>
          <RouterLink :to="`/players/${c.user.id}`" class="link text-sm">Profile</RouterLink>
        </div>

        <div class="grid grid-cols-1 gap-2 text-sm sm:grid-cols-2">
          <div class="border border-line bg-surface-2/50 p-3">
            <p class="eyebrow text-muted">This account</p>
            <p class="mt-1 break-all">{{ c.user.activisionId ?? 'No Activision ID' }}</p>
            <p class="text-xs text-muted break-all">Discord: {{ c.user.discordName ?? 'unknown' }}</p>
          </div>
          <div class="border border-line bg-surface-2/50 p-3">
            <p class="eyebrow text-muted">Old site player</p>
            <p class="mt-1 font-semibold break-all">{{ c.imported.name }}</p>
            <p class="break-all">{{ c.imported.activisionId ?? 'No Activision ID' }}</p>
            <p class="text-xs text-muted">{{ teamLine(c) }}</p>
            <p class="tnum text-xs whitespace-normal text-muted">{{ importedStatLine(c.imported.maps, c.imported.kills, c.imported.deaths) }}</p>
          </div>
        </div>

        <ul class="flex flex-wrap gap-2">
          <li>
            <UiBadge :variant="activisionCompare(c.user.activisionId, c.imported.activisionId) === 'same' ? 'win' : activisionCompare(c.user.activisionId, c.imported.activisionId) === 'different' ? 'loss' : 'outline'">
              {{ ACTIVISION_COMPARE_LABELS[activisionCompare(c.user.activisionId, c.imported.activisionId)] }}
            </UiBadge>
          </li>
          <li v-if="c.discordCheck === 'match'"><UiBadge variant="win">Old Discord id matches</UiBadge></li>
          <li v-if="c.discordCheck === 'mismatch'"><UiBadge variant="loss">Old site has a different Discord id</UiBadge></li>
          <li v-if="c.otherPending"><UiBadge variant="loss">{{ c.otherPending }} other {{ c.otherPending === 1 ? 'claim' : 'claims' }} on this player</UiBadge></li>
          <li v-if="c.imported.linked"><UiBadge variant="loss">Already linked</UiBadge></li>
        </ul>

        <p v-if="c.note" class="text-sm">
          <span class="eyebrow text-muted">Their note</span><br />
          {{ c.note }}
        </p>

        <RecusedNotice v-if="c.recused" />
        <div v-else class="flex flex-wrap gap-2">
          <UiButton size="sm" :disabled="c.imported.linked" @click="start(c, true)">Approve<span class="sr-only"> {{ accountName(c) }} as {{ c.imported.name }}</span></UiButton>
          <UiButton size="sm" variant="secondary" @click="start(c, false)">Deny<span class="sr-only"> {{ accountName(c) }}'s claim</span></UiButton>
        </div>
      </li>
    </ul>

    <details v-if="reviewed.length" class="group">
      <summary class="cursor-pointer text-sm font-semibold text-muted hover:text-text">Recently reviewed ({{ reviewed.length }})</summary>
      <ul class="mt-2 flex flex-col gap-1">
        <li v-for="c in reviewed" :key="c.id" class="flex flex-wrap items-center gap-x-2 gap-y-1 border-b border-line py-2 text-sm">
          <UiBadge :variant="c.status === 'approved' ? 'win' : c.status === 'denied' ? 'loss' : 'outline'">{{ CLAIM_STATUS_LABELS[c.status] }}</UiBadge>
          <span class="break-all">{{ accountName(c) }} → {{ c.imported.name }}</span>
          <span class="text-xs text-muted">
            {{ when(c.reviewedAt ?? c.createdAt) }}<template v-if="c.reviewer"> · {{ c.reviewer }}</template><template v-if="c.reviewNote"> · {{ c.reviewNote }}</template>
          </span>
        </li>
      </ul>
    </details>

    <UiModal v-model="open" :title="approving ? 'Approve claim' : 'Deny claim'" :description="target ? `${accountName(target)} as ${target.imported.name}` : undefined" size="sm">
      <form v-if="target" class="flex flex-col gap-4" @submit.prevent="confirm">
        <p v-if="approving" class="text-sm">{{ consequence }}</p>
        <p v-else class="text-sm">The player keeps their account and can send a new claim. They see your reason.</p>
        <div class="flex flex-col gap-1.5">
          <label :for="`${id}-note`" class="eyebrow text-muted">{{ approving ? 'Note for the player (optional)' : 'Reason' }}</label>
          <textarea
            :id="`${id}-note`"
            v-model="note"
            rows="3"
            maxlength="300"
            :required="!approving"
            class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm text-text placeholder:text-faint focus:border-accent-dim focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-0"
          />
          <p class="tnum text-right text-xs text-muted">{{ note.length }}/300</p>
        </div>
        <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
        <PublicLogNotice />
        <div class="flex flex-wrap justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
          <UiButton type="submit" :variant="approving ? 'primary' : 'danger'" :loading="busy">{{ approving ? 'Approve and link' : 'Deny claim' }}</UiButton>
        </div>
      </form>
    </UiModal>
  </section>
</template>
