<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import { scene } from '@/components/brand/scenes'
import DiscordGlyph from '@/components/brand/DiscordGlyph.vue'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/composables/useToast'
import { safeNext } from '@/lib/redirect'

const auth = useAuthStore()
const route = useRoute()
const router = useRouter()
const toast = useToast()
const busy = ref(false)

const redirect = computed(() => safeNext(route.query.redirect, '/dashboard'))

void auth.init().then(() => {
  if (!auth.isSignedIn) return
  void router.replace(auth.isOnboarded ? redirect.value : { name: 'onboarding', query: { next: redirect.value } })
})

async function login() {
  busy.value = true
  try {
    await auth.signInWithDiscord(redirect.value)
  } catch {
    toast.error('Could not start Discord login. Please try again.')
    busy.value = false
  }
}
</script>

<template>
  <div class="relative grid grid-cols-1 min-h-[calc(100dvh-4rem)] lg:grid-cols-2">
    <!-- Pitch (desktop) -->
    <section class="relative isolate hidden overflow-hidden border-r border-line bg-bg lg:flex lg:flex-col lg:justify-end" aria-hidden="true">
      <div class="absolute inset-0 -z-10 bg-cover bg-[50%_20%]" :style="{ backgroundImage: `url(${scene('gate').src})` }" />
      <div class="absolute inset-0 -z-10 bg-gradient-to-t from-bg from-10% via-bg/70 via-35% to-transparent to-60%" />
      <div class="px-12 pb-14 xl:px-20 xl:pb-20">
        <p class="title-xl">Your squad.<br /><span class="text-muted">Your stage.</span></p>
        <p class="mt-5 max-w-md text-lg text-text/85">
          A competitive Call of Duty league with a real season, verified results and every map on the record.
        </p>
      </div>
    </section>

    <!-- Sign-in card -->
    <section class="relative isolate flex items-start justify-center overflow-hidden px-4 pt-36 pb-12 sm:pt-56 sm:pb-16 lg:items-center lg:py-16">
      <!-- Phones and tablets: the squad stands behind the card. -->
      <div
        class="absolute inset-x-0 top-0 -z-10 h-48 bg-cover bg-[right_25%] [mask-image:linear-gradient(to_bottom,#000_60%,transparent)] sm:h-72 lg:hidden"
        :style="{ backgroundImage: `url(${scene('lineup').src})` }"
        aria-hidden="true"
      />
      <div class="chamfer relative w-full max-w-md border border-line bg-surface p-6 text-center shadow-panel [--cut:20px] sm:p-10">
        <div class="flex justify-center"><BrandLogo :size="160" variant="full" /></div>
        <h1 class="mt-6 font-heading text-3xl">Welcome back</h1>
        <p class="mt-2 text-muted">HSL uses your Discord account. Signing in puts you on the free agent list so captains can invite you.</p>
        <button
          type="button"
          class="chamfer chamfer-sm ring-focus relative mt-8 inline-flex h-12 w-full items-center justify-center gap-3 bg-discord px-6 font-heading tracking-wide text-white uppercase [--chamfer-line:var(--color-discord)] hover:brightness-110 disabled:opacity-60"
          :disabled="busy"
          :aria-busy="busy || undefined"
          @click="login"
        >
          <DiscordGlyph class="size-5" />
          {{ busy ? 'Opening Discord…' : 'Continue with Discord' }}
        </button>
        <p class="mt-6 text-xs leading-relaxed text-muted">
          You must live in North America and be ranked Gold to Iridescent.
          <RouterLink to="/rules#2" class="link">Eligibility rules</RouterLink>.
          We use your Discord name, avatar and ID; your email stays private.
        </p>
      </div>
    </section>
  </div>
</template>
