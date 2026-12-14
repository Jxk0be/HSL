<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import CallingCard from '@/components/cards/CallingCard.vue'
import RarityTag from '@/components/cards/RarityTag.vue'
import CardHolders from '@/components/admin/CardHolders.vue'
import CardLevelField from '@/components/admin/CardLevelField.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { rarityLabel, type CallingCardRarity } from '@/config/callingCards'
import { useCallingCardAdmin, useCallingCards, type ResolvedCallingCard, type UploadedCallingCard } from '@/composables/useCallingCards'
import { useCardHolders, type CardAccount } from '@/composables/useCardHolders'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { ACCEPTED_IMAGE_TYPES, CARD_SIZES } from '@/lib/image'
import { CARD_RATIO, animatedCardProblem } from '@/lib/callingCardArt'
import { parseLevel } from '@/lib/callingCardLevels'
import { webpInfo } from '@/lib/webp'

/**
 * Control center → Calling cards: Admin and Staff upload raster cards players can equip next to the
 * built-in designs. Files are cropped to 15:4 and saved as 1920×512 + 960×256 WebP; animated WebPs
 * are kept as they are (must already be 15:4, under 2 MB) with a still 960×256 first frame.
 */
const auth = useAuthStore()
const toast = useToast()
const { uploaded, builtins, loading, error, reload } = useCallingCards()
const admin = useCallingCardAdmin()
const holders = useCardHolders()
const ready = useReady(() => loading.value || holders.loading.value)
void reload()

const RARITIES: CallingCardRarity[] = ['legendary', 'epic', 'rare', 'common']
const rarityOptions = RARITIES.map((r) => ({ value: r, label: rarityLabel[r] }))
const DESC_MAX = 200
const sampleName = computed(() => auth.displayName || 'Player')

// ---- Picking a file (shared by "new card" and "replace image") -------------------------------
interface Picked {
  file: File
  url: string
  width: number
  height: number
  /** An animated WebP: uploaded as is, so no crop. */
  animated: boolean
}
function usePicked() {
  const picked = ref<Picked | null>(null)
  const focus = ref(50)
  function clear() {
    if (picked.value) URL.revokeObjectURL(picked.value.url)
    picked.value = null
    focus.value = 50
  }
  async function pick(e: Event) {
    const input = e.target as HTMLInputElement
    const file = input.files?.[0]
    input.value = ''
    if (!file) return
    if (!ACCEPTED_IMAGE_TYPES.includes(file.type)) return void toast.error('Use a PNG, JPG or WebP image.')
    if (file.size > 20 * 1024 * 1024) return void toast.error('That file is over 20 MB. Export a smaller one.')
    let animated = false
    if (file.type === 'image/webp') {
      const info = webpInfo(new Uint8Array(await file.arrayBuffer()))
      if (info?.animated) {
        const problem = animatedCardProblem(info.width, info.height, file.size)
        if (problem) return void toast.error(problem)
        animated = true
      }
    }
    clear()
    const url = URL.createObjectURL(file)
    const img = new Image()
    img.onload = () => (picked.value = { file, url, width: img.naturalWidth, height: img.naturalHeight, animated })
    img.onerror = () => {
      URL.revokeObjectURL(url)
      toast.error('Could not read that image.')
    }
    img.src = url
  }
  /** Taller than 15:4: the admin picks which band to keep. */
  const tall = computed(() => !!picked.value && !picked.value.animated && picked.value.width / picked.value.height < CARD_RATIO - 0.01)
  /** The crop would be narrower than the large file: it will look soft on big screens. */
  const soft = computed(() => {
    const p = picked.value
    if (!p) return false
    const cropWidth = p.width / p.height > CARD_RATIO ? p.height * CARD_RATIO : p.width
    return cropWidth < CARD_SIZES.large.width
  })
  const image = computed(() => (picked.value ? { src: picked.value.url, small: picked.value.url, animated: picked.value.animated } : null))
  const position = computed(() => `50% ${focus.value}%`)
  return { picked, focus, pick, clear, tall, soft, image, position }
}

// ---- New card ---------------------------------------------------------------------------------
const fresh = usePicked()
const form = reactive({ name: '', rarity: 'rare' as CallingCardRarity, description: '', level: '1', exclusive: false })
const nameError = ref('')
const canCreate = computed(() => !!fresh.picked.value && form.name.trim().length >= 2 && parseLevel(form.level) !== null && !admin.busy.value)

async function create() {
  nameError.value = ''
  const name = form.name.trim()
  if (name.length < 2 || name.length > 40) return void (nameError.value = 'Use 2 to 40 characters.')
  const minLevel = parseLevel(form.level)
  if (!fresh.picked.value || minLevel === null) return
  const r = await admin.create({ name, rarity: form.rarity, description: form.description, minLevel, exclusive: form.exclusive }, fresh.picked.value.file, fresh.focus.value / 100)
  if (!r.ok) return void toast.error(r.message)
  toast.success(form.exclusive ? `${name} is uploaded. Pick who can use it under the card.` : `${name} is live. Players can equip it on Calling cards.`)
  fresh.clear()
  form.name = ''
  form.description = ''
  form.level = '1'
  form.exclusive = false
}

// ---- Edit -------------------------------------------------------------------------------------
/** An uploaded card, or a built-in design (no image to replace). */
const editing = ref<UploadedCallingCard | ResolvedCallingCard | null>(null)
const editOpen = ref(false)
const edit = reactive({ name: '', rarity: 'rare' as CallingCardRarity, description: '', level: '1', exclusive: false })
const replacement = usePicked()
function openEdit(c: UploadedCallingCard | ResolvedCallingCard) {
  editing.value = c
  edit.name = c.name
  edit.rarity = c.rarity
  edit.description = c.description ?? ''
  edit.level = String(c.minLevel)
  edit.exclusive = c.exclusive
  replacement.clear()
  editOpen.value = true
}
watch(editOpen, (open) => {
  if (!open) replacement.clear()
})
async function saveEdit() {
  const c = editing.value
  if (!c) return
  const name = edit.name.trim()
  if (name.length < 2 || name.length > 40) return void toast.error('The name needs 2 to 40 characters.')
  const minLevel = parseLevel(edit.level)
  if (minLevel === null) return
  const input = { name, rarity: edit.rarity, description: edit.description, minLevel }
  const r = await (c.image ? admin.update(c.id, { ...input, exclusive: edit.exclusive }) : admin.updateBuiltin(c.id, input))
  if (!r.ok) return void toast.error(r.message)
  if (replacement.picked.value) {
    const fresh = uploaded.value.find((u) => u.id === c.id)
    if (!fresh) return void toast.error('That card is gone. Refresh the page.')
    const img = await admin.replaceImage(fresh, replacement.picked.value.file, replacement.focus.value / 100)
    if (!img.ok) return void toast.error(img.message)
  }
  toast.success(`${name} saved.`)
  editOpen.value = false
}

async function giveCard(c: UploadedCallingCard, player: CardAccount) {
  if (await holders.give(c.id, player.id)) toast.success(`${player.name} can now equip ${c.name}.`)
  else toast.error(`Could not give ${c.name} to ${player.name}. Refresh the page and try again.`)
}
async function takeBackCard(c: UploadedCallingCard, player: CardAccount) {
  if (await holders.takeBack(c.id, player.id)) toast.success(`${c.name} taken back from ${player.name}.`)
  else toast.error(`Could not take ${c.name} back. Refresh the page and try again.`)
}

async function toggleActive(c: UploadedCallingCard) {
  const r = await admin.update(c.id, { active: !c.active })
  if (!r.ok) return void toast.error(r.message)
  toast.success(c.active ? `${c.name} retired. Players who have it keep it.` : `${c.name} is back in the list.`)
}

// ---- Delete -----------------------------------------------------------------------------------
const deleting = ref<UploadedCallingCard | null>(null)
const deleteOpen = ref(false)
const deleteCount = ref<number | null>(null)
async function askDelete(c: UploadedCallingCard) {
  deleting.value = c
  deleteCount.value = null
  deleteOpen.value = true
  deleteCount.value = await admin.equippedCount(c.id)
}
async function confirmDelete() {
  const c = deleting.value
  if (!c) return
  const r = await admin.remove(c)
  if (!r.ok) return void toast.error(r.message)
  toast.success(`${c.name} deleted.`)
  deleteOpen.value = false
}

onBeforeUnmount(() => {
  fresh.clear()
  replacement.clear()
})

const fileInputClass =
  'block w-full text-sm text-muted file:mr-3 file:cursor-pointer file:border file:border-line-strong file:bg-surface-2 file:px-3 file:py-2 file:font-semibold file:text-text hover:file:border-text focus-visible:outline-2 focus-visible:outline-accent'
const textareaClass =
  'w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm text-text placeholder:text-faint focus:border-accent-dim focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-0'
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Control center"
      title="Calling cards"
      description="Upload league calling cards. Players equip them on their Calling cards page, next to the built-in designs."
    >
      <template #actions>
        <RouterLink to="/calling-cards" class="text-sm link">View the player page</RouterLink>
      </template>
    </PageHeader>

    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <!-- New card -->
      <section aria-labelledby="new-title" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
        <h2 id="new-title" class="font-heading text-xl"><span class="eyebrow block text-muted">Upload</span>New calling card</h2>
        <p class="mt-1 max-w-3xl text-sm text-muted">
          Best source: a PNG or JPG at least <span class="tnum">1920 × 512</span> px (15:4). Other shapes are cropped to 15:4;
          keep the subject in the middle or on the right, since the player's name sits bottom-left. It's saved as two WebP files
          (<span class="tnum">1920 × 512</span> for big screens, <span class="tnum">960 × 256</span> for lists and phones).
        </p>
        <p class="mt-1 max-w-3xl text-sm text-muted">
          Animated WebP: uploaded as is, not cropped, so export it at 15:4 (<span class="tnum">1920 × 512</span> is best) and
          under <span class="tnum">2 MB</span>. It plays on player pages, profiles and the card list; long lists and players
          who turn off motion see its first frame.
        </p>

        <form class="mt-5 grid grid-cols-1 gap-6 lg:grid-cols-[1fr_22rem]" @submit.prevent="create">
          <div class="flex min-w-0 flex-col gap-3">
            <label class="flex flex-col gap-1.5">
              <span class="eyebrow text-muted">Image<span class="text-text" aria-hidden="true"> *</span></span>
              <input type="file" :accept="ACCEPTED_IMAGE_TYPES.join(',')" :class="fileInputClass" :disabled="admin.busy.value" @change="fresh.pick" />
            </label>
            <template v-if="fresh.image.value">
              <CallingCard
                card="preview"
                :image="fresh.image.value"
                :image-position="fresh.position.value"
                :label="form.name || 'New card'"
                :name="sampleName"
                :tag="auth.team?.tag"
              />
              <label v-if="fresh.tall.value" class="flex flex-col gap-1.5">
                <span class="eyebrow text-muted">Crop position <span class="tnum font-normal normal-case">({{ fresh.focus.value }}% from the top)</span></span>
                <input v-model.number="fresh.focus.value" type="range" min="0" max="100" step="1" class="accent-[var(--color-text)]" />
              </label>
              <p class="tnum text-xs whitespace-normal text-muted">
                Source {{ fresh.picked.value?.width }} × {{ fresh.picked.value?.height }} px<template v-if="fresh.picked.value?.animated">, animated: uploaded as is</template>.
                <span v-if="fresh.soft.value" class="text-loss">Smaller than 1920 × 512: it will look soft on large screens.</span>
              </p>
            </template>
            <div v-else class="texture-crack grid aspect-[15/4] w-full place-items-center border border-dashed border-line-strong text-sm text-muted">
              Pick an image to preview it
            </div>
          </div>

          <div class="flex flex-col gap-4">
            <UiInput v-model="form.name" label="Name" required :error="nameError" placeholder="e.g. Ashen Crown" />
            <UiSelect v-model="form.rarity" label="Rarity" :options="rarityOptions" />
            <UiCheckbox v-model="form.exclusive" label="Exclusive" description="Only players you give it to can equip it, whatever their level." />
            <CardLevelField v-if="!form.exclusive" v-model="form.level" />
            <div class="flex flex-col gap-1.5">
              <label for="cc-desc" class="eyebrow text-muted">Description</label>
              <textarea id="cc-desc" v-model="form.description" rows="3" :maxlength="DESC_MAX" :class="textareaClass" placeholder="One line about the card" />
              <p class="tnum text-right text-xs text-muted">{{ form.description.length }}/{{ DESC_MAX }}</p>
            </div>
            <UiButton type="submit" :loading="admin.busy.value" :disabled="!canCreate">Upload card</UiButton>
            <PublicLogNotice />
          </div>
        </form>
      </section>

      <!-- Uploaded cards -->
      <section aria-labelledby="list-title" class="flex flex-col gap-4">
        <h2 id="list-title" class="eyebrow-line text-muted">Uploaded cards</h2>
        <p v-if="error || holders.error.value" role="alert" class="text-sm text-loss">{{ error ?? holders.error.value }}</p>
        <UiLoadGate :ready="ready">
          <UiEmptyState v-if="!uploaded.length" title="No uploaded cards yet" description="Upload one above. Players still have the built-in designs." />
          <ul v-else class="grid grid-cols-1 gap-6 lg:grid-cols-2" role="list">
            <li v-for="c in uploaded" :key="c.id" class="flex flex-col gap-3">
              <CallingCard :card="c.id" :image="c.image" :label="c.name" :name="sampleName" :tag="auth.team?.tag" :class="c.active ? '' : 'opacity-60'" />
              <div class="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
                <div class="min-w-0 flex-1">
                  <h3 class="flex flex-wrap items-center gap-2 font-heading text-lg">
                    {{ c.name }}
                    <RarityTag :rarity="c.rarity" />
                    <UiBadge variant="outline">{{ c.exclusive ? 'Exclusive' : `Level ${c.minLevel}` }}</UiBadge>
                    <UiBadge v-if="!c.active" variant="neutral">Retired</UiBadge>
                  </h3>
                  <p v-if="c.description" class="text-sm text-muted">{{ c.description }}</p>
                </div>
                <div class="flex flex-wrap gap-2">
                  <UiButton size="sm" variant="secondary" :disabled="admin.busy.value" @click="openEdit(c)">Edit<span class="sr-only"> {{ c.name }}</span></UiButton>
                  <UiButton size="sm" variant="ghost" :disabled="admin.busy.value" @click="toggleActive(c)">
                    {{ c.active ? 'Retire' : 'Bring back' }}<span class="sr-only"> {{ c.name }}</span>
                  </UiButton>
                  <UiButton size="sm" variant="danger" :disabled="admin.busy.value" @click="askDelete(c)">Delete<span class="sr-only"> {{ c.name }}</span></UiButton>
                </div>
              </div>
              <CardHolders
                v-if="c.exclusive"
                :card-name="c.name"
                :accounts="holders.accounts.value"
                :holders="holders.holdersOf(c.id)"
                :busy="holders.busy.value"
                @give="(player) => giveCard(c, player)"
                @take-back="(player) => takeBackCard(c, player)"
              />
            </li>
          </ul>
        </UiLoadGate>
        <p class="text-xs text-muted">Retired cards drop out of the player list; players who have one equipped keep it. Deleting a card removes it from everyone. Taking an exclusive card back also takes it off the player's profile.</p>
      </section>

      <section v-if="ready" aria-labelledby="builtin-title" class="flex flex-col gap-4">
        <h2 id="builtin-title" class="eyebrow-line text-muted">Built-in designs</h2>
        <ul class="grid grid-cols-1 gap-6 sm:grid-cols-2 lg:grid-cols-3" role="list">
          <li v-for="c in builtins" :key="c.id" class="flex flex-col gap-3">
            <CallingCard :card="c.id" :label="c.name" :name="sampleName" :tag="auth.team?.tag" />
            <div class="flex flex-wrap items-center justify-between gap-2">
              <h3 class="flex flex-wrap items-center gap-2 font-heading text-lg">{{ c.name }}<RarityTag :rarity="c.rarity" /><UiBadge variant="outline">Level {{ c.minLevel }}</UiBadge></h3>
              <UiButton size="sm" variant="secondary" :disabled="admin.busy.value" @click="openEdit(c)">Edit<span class="sr-only"> {{ c.name }}</span></UiButton>
            </div>
          </li>
        </ul>
      </section>
    </div>

    <UiModal v-model="editOpen" :title="editing ? `Edit ${editing.name}` : 'Edit card'" size="lg">
      <form v-if="editing" id="cc-edit" class="flex flex-col gap-4" @submit.prevent="saveEdit">
        <CallingCard
          :card="editing.id"
          :image="replacement.image.value ?? editing.image"
          :image-position="replacement.image.value ? replacement.position.value : undefined"
          :label="edit.name"
          :name="sampleName"
          :tag="auth.team?.tag"
        />
        <label v-if="editing.image" class="flex flex-col gap-1.5">
          <span class="eyebrow text-muted">Replace image</span>
          <input type="file" :accept="ACCEPTED_IMAGE_TYPES.join(',')" :class="fileInputClass" :disabled="admin.busy.value" @change="replacement.pick" />
        </label>
        <label v-if="replacement.tall.value" class="flex flex-col gap-1.5">
          <span class="eyebrow text-muted">Crop position <span class="tnum font-normal normal-case">({{ replacement.focus.value }}% from the top)</span></span>
          <input v-model.number="replacement.focus.value" type="range" min="0" max="100" step="1" class="accent-[var(--color-text)]" />
        </label>
        <p v-if="replacement.soft.value" class="text-xs text-loss">Smaller than 1920 × 512: it will look soft on large screens.</p>
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <UiInput v-model="edit.name" label="Name" required />
          <UiSelect v-model="edit.rarity" label="Rarity" :options="rarityOptions" />
        </div>
        <UiCheckbox v-if="editing.image" v-model="edit.exclusive" label="Exclusive" description="Only players you give it to can equip it, whatever their level." />
        <CardLevelField v-if="!edit.exclusive" v-model="edit.level" :card-id="editing.id" :current="editing.minLevel" />
        <div class="flex flex-col gap-1.5">
          <label for="cc-edit-desc" class="eyebrow text-muted">Description</label>
          <textarea id="cc-edit-desc" v-model="edit.description" rows="2" :maxlength="DESC_MAX" :class="textareaClass" />
        </div>
        <PublicLogNotice />
      </form>
      <template #footer>
        <UiButton variant="ghost" @click="editOpen = false">Cancel</UiButton>
        <UiButton type="submit" form="cc-edit" :loading="admin.busy.value" :disabled="parseLevel(edit.level) === null">Save</UiButton>
      </template>
    </UiModal>

    <UiModal v-model="deleteOpen" :title="deleting ? `Delete ${deleting.name}?` : 'Delete card?'" size="sm">
      <p class="text-sm text-muted">
        <template v-if="deleteCount === null">Checking who has it equipped…</template>
        <template v-else-if="deleteCount === 0">Nobody has it equipped.</template>
        <template v-else>
          <span class="tnum">{{ deleteCount }}</span> {{ deleteCount === 1 ? 'player has' : 'players have' }} it equipped; they'll
          have no calling card until they pick another.
        </template>
        This can't be undone. To hide it from the list but let players keep it, retire it instead.
      </p>
      <div class="mt-4"><PublicLogNotice /></div>
      <template #footer>
        <UiButton variant="ghost" @click="deleteOpen = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="admin.busy.value" @click="confirmDelete">Delete card</UiButton>
      </template>
    </UiModal>
  </div>
</template>
