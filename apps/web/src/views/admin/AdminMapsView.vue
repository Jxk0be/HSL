<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import { ref } from 'vue'
import GameDataPanel from '@/components/admin/GameDataPanel.vue'
import VetoTemplatesPanel from '@/components/admin/VetoTemplatesPanel.vue'
import UiTabs from '@/components/ui/UiTabs.vue'

const tab = ref('maps')
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Admin"
      title="Modes & maps"
      description="The map pool for league matches and 8s. Each mode has its own maps. Changes show on the public Maps page straight away."
    >
      <template #actions>
        <RouterLink to="/maps" class="text-sm link">View the public page</RouterLink>
      </template>
    </PageHeader>
    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiTabs v-model="tab" hash-sync label="Modes and maps" :tabs="[{ value: 'maps', label: 'Modes & maps' }, { value: 'veto', label: 'Map veto' }]">
        <div class="pt-5">
          <GameDataPanel v-if="tab === 'maps'" />
          <VetoTemplatesPanel v-else />
        </div>
      </UiTabs>
    </div>
  </div>
</template>
