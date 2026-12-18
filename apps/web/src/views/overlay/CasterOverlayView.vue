<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import CasterNameplate from '@/components/caster/CasterNameplate.vue'
import { useCasterOverlay } from '@/composables/useCasterOverlay'
import { overlayOptions } from '@/lib/casterOverlay'

/** A caster's nameplate on a see-through page, for an OBS Browser Source. Public; shows nothing until it's ready. */
const route = useRoute()
const { caster } = useCasterOverlay(String(route.params.id))
const options = computed(() => overlayOptions(route.query))
const name = computed(() => options.value.name || caster.value?.name || '')
const team = computed(() => (options.value.showTeam ? (caster.value?.team ?? null) : null))
</script>

<template>
  <CasterNameplate v-if="caster && name" :name="name" :team="team" :size="options.size" />
</template>
