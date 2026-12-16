<script setup lang="ts">
import { ref, watch } from 'vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import { useMyProfile } from '@/composables/useMyProfile'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

/** My Profile: whether the bot DMs you about replies, mentions and playoff news. Saves on change. */
const auth = useAuthStore()
const toast = useToast()
const { save, saving } = useMyProfile()
const on = ref(auth.profile?.discord_dms ?? true)
watch(
  () => auth.profile?.discord_dms,
  (v) => {
    if (v !== undefined) on.value = v
  },
)

async function change(v: boolean) {
  on.value = v
  if (await save({ discord_dms: v })) toast.success(v ? 'Discord DMs are on.' : 'Discord DMs are off.')
  else {
    on.value = !v
    toast.error("Couldn't save that. Try again.")
  }
}
</script>

<template>
  <section aria-labelledby="profile-notifications">
    <h2 id="profile-notifications" class="eyebrow-line mb-3 text-muted">Notifications</h2>
    <div class="chamfer relative border border-line bg-surface p-4">
      <UiCheckbox
        :model-value="on"
        :disabled="saving"
        label="Send me Discord DMs"
        description="The HSL bot DMs you when someone replies to you or @mentions you, and with your team's playoff news. Everything still shows in the bell on the site."
        @update:model-value="change"
      />
    </div>
  </section>
</template>
