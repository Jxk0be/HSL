<script setup lang="ts">
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import ImportedClaimModal from '@/components/profile/ImportedClaimModal.vue'
import { useMyImportedClaims } from '@/composables/useImportedClaims'
import { asksAtSignup } from '@/lib/importedClaims'
import PageHeader from '@/components/layout/PageHeader.vue'
import ProfileForm from '@/components/profile/ProfileForm.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { safeNext } from '@/lib/redirect'

const auth = useAuthStore()
const route = useRoute()
const router = useRouter()
const toast = useToast()

// Season 1 players: after the profile saves, ask "Already on one of the official teams for Season 1?"
// (only until Season 1 ends).
const claims = useMyImportedClaims()
const claimOpen = ref(false)
let finished = false

async function saved() {
  await claims.reload()
  if (!claims.error.value && asksAtSignup(claims.state.value, auth.isPlayer)) claimOpen.value = true
  else await done()
}

async function done(message = "You're all set. Welcome to HSL.") {
  if (finished) return
  finished = true
  toast.success(message)
  await router.replace(safeNext(route.query.next, '/profile'))
}

/** Closing the popup any way (No, Skip, Esc) finishes setup; a claim gets its own message. */
function claimClosed(open: boolean) {
  if (!open) void done()
}
</script>

<template>
  <div>
    <PageHeader
      art="recruit"
      eyebrow="Step 1 of 1"
      title="Set up your player profile"
      description="Captains use this to find and invite you. You need it before you can join or create a team."
    />
    <div class="mx-auto max-w-3xl px-4 py-6 sm:px-6">
      <div class="chamfer relative mb-8 flex items-center gap-4 border border-line bg-surface p-4">
        <UiAvatar :src="auth.avatarUrl" :name="auth.displayName" size="md" decorative />
        <div>
          <p class="eyebrow text-muted">Signed in with Discord</p>
          <p class="font-medium">{{ auth.displayName }}</p>
        </div>
      </div>
      <ProfileForm
        v-if="auth.profile"
        :profile="auth.profile"
        :on-team="Boolean(auth.team)"
        submit-label="Finish setup"
        @saved="saved"
      />
      <div v-else-if="auth.profileError" role="alert" class="border border-loss/40 bg-loss-soft px-4 py-3 text-sm text-loss">
        Your profile couldn't be loaded. Refresh the page; if it keeps happening, tell an admin.
        <UiButton size="sm" variant="secondary" class="mt-3 block" @click="auth.refresh()">Try again</UiButton>
      </div>
      <UiLoader v-else size="panel" />
      <ImportedClaimModal
        v-model="claimOpen"
        :state="claims"
        ask
        @update:model-value="claimClosed"
        @submitted="done('You’re all set. Your Season 1 claim is with League Staff; the bot DMs you their answer.')"
      />
    </div>
  </div>
</template>
