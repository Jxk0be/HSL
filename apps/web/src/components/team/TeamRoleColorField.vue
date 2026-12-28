<script setup lang="ts">
import { computed, useId } from 'vue'
import { DEFAULT_ROLE_COLOR, ROLE_COLORS, roleColorProblem } from '@/lib/teamColors'

/** The color of the team's Discord role: ready-made swatches, any other color, and a preview. */
const color = defineModel<string | null>({ required: true })

const id = useId()
const isCustom = computed(() => color.value !== null && !ROLE_COLORS.some((c) => c.value === color.value))
const problem = computed(() => roleColorProblem(color.value))
</script>

<template>
  <fieldset class="flex min-w-0 flex-col gap-3" :aria-describedby="`${id}-hint`">
    <legend class="eyebrow mb-1.5 text-muted">Discord role color</legend>
    <div class="flex flex-wrap gap-2">
      <label
        v-for="c in ROLE_COLORS"
        :key="c.value"
        :title="c.name"
        class="grid size-9 cursor-pointer place-items-center border has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-accent"
        :class="color === c.value ? 'border-text' : 'border-line-strong hover:border-muted'"
      >
        <input v-model="color" type="radio" :name="`${id}-color`" :value="c.value" class="sr-only" />
        <span class="size-6" :style="{ backgroundColor: c.value }" />
        <span class="sr-only">{{ c.name }}</span>
      </label>
      <label
        class="flex h-9 cursor-pointer items-center gap-2 border px-2 text-sm has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-accent"
        :class="isCustom ? 'border-text text-text' : 'border-line-strong text-muted hover:border-muted'"
      >
        <input
          type="color"
          class="size-6 cursor-pointer border-0 bg-transparent p-0"
          :value="color ?? DEFAULT_ROLE_COLOR"
          :aria-invalid="problem ? true : undefined"
          @input="color = ($event.target as HTMLInputElement).value.toLowerCase()"
        />
        Other color
      </label>
    </div>
    <!-- Discord's own dark background, so the color looks like it will there. -->
    <p class="truncate bg-[#313338] px-3 py-2 text-sm font-semibold" :style="{ color: color ?? DEFAULT_ROLE_COLOR }">
      <span class="sr-only">Preview: </span>Your players' names in Discord
    </p>
    <p v-if="problem" role="alert" class="text-xs text-loss">{{ problem }}</p>
    <p :id="`${id}-hint`" class="text-xs text-muted">
      Optional. Shows once the team is approved. Captains, co-captains and the manager keep the yellow Captain color on their names.
    </p>
  </fieldset>
</template>
