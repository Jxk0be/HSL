<script setup lang="ts">
import { computed, ref } from 'vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import ImportedClaimModal from '@/components/profile/ImportedClaimModal.vue'
import type { useMyImportedClaims } from '@/composables/useImportedClaims'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { CLAIM_STATUS_LABELS, canClaim, currentClaim } from '@/lib/importedClaims'

/** My Profile: claim a Season 1 player, follow the claim, or see the link once approved. */
const props = defineProps<{ state: ReturnType<typeof useMyImportedClaims> }>()
const auth = useAuthStore()
const toast = useToast()
const { state, loading, cancel } = props.state

const claim = computed(() => currentClaim(state.value))
const offer = computed(() => canClaim(state.value, auth.isPlayer))
const show = computed(() => !loading.value && auth.isPlayer && (state.value.linked || claim.value || offer.value))
const modal = ref(false)
const busy = ref(false)

const teamLabel = (t: { name: string; tag: string } | null) => (t ? `${t.name} [${t.tag}]` : 'no team')
const when = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })

async function cancelClaim(id: string) {
  busy.value = true
  const r = await cancel(id)
  busy.value = false
  if (r.ok) toast.success('Claim canceled.')
  else toast.error(r.message)
}

function sent() {
  toast.success('Claim sent. League Staff will review it and the bot DMs you the answer.')
}
</script>

<template>
  <UiCard v-if="show" eyebrow="Season 1" title="Old site player" :accent="claim?.status === 'denied' && offer ? 'red' : undefined">
    <p v-if="state.linked" class="text-sm">
      Your account is linked to <strong>{{ state.linked.name }}</strong> ({{ teamLabel(state.linked.team) }}). Your Season 1 stats count on your profile.
    </p>

    <template v-else>
      <div v-if="claim" class="mb-4 flex flex-col gap-2 text-sm">
        <p class="flex flex-wrap items-center gap-2">
          <span>You claimed <strong class="break-all">{{ claim.name }}</strong> ({{ teamLabel(claim.team) }}) on {{ when(claim.createdAt) }}.</span>
          <UiBadge :variant="claim.status === 'denied' ? 'loss' : claim.status === 'approved' ? 'win' : 'outline'">
            {{ CLAIM_STATUS_LABELS[claim.status] }}
          </UiBadge>
        </p>
        <p v-if="claim.note" class="text-muted">Your note: {{ claim.note }}</p>
        <p v-if="claim.status === 'pending'" class="text-muted">
          League Staff check it against the old site's rosters. The bot DMs you on Discord when they decide.
        </p>
        <p v-if="claim.status === 'denied' && claim.reviewNote" class="card-accent pt-2">Staff note: {{ claim.reviewNote }}</p>
        <div v-if="claim.status === 'pending'">
          <UiButton size="sm" variant="ghost" :loading="busy" @click="cancelClaim(claim.id)">Cancel claim</UiButton>
        </div>
      </div>

      <template v-if="offer">
        <p v-if="!claim && state.seasonOver" class="mb-4 text-sm text-muted">
          Did you play in Season 1 on the old site? Claim your old player and League Staff link it to this account, so
          your stats from that season count on your profile.
        </p>
        <p v-else-if="!claim" class="mb-4 text-sm text-muted">
          Already on one of the official teams for Season 1? Claim your old player and League Staff link it to this
          account: your roster spot and stats move over.
        </p>
        <UiButton size="sm" :variant="claim ? 'secondary' : 'primary'" @click="modal = true">
          {{ claim ? 'Send a new claim' : state.seasonOver ? 'Claim my Season 1 stats' : 'Claim my Season 1 spot' }}
        </UiButton>
      </template>
    </template>

    <ImportedClaimModal v-model="modal" :state="props.state" @submitted="sent" />
  </UiCard>
</template>
