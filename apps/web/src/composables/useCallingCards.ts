import { computed, ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { callingCardById, callingCards, type CallingCardRarity } from '@/config/callingCards'
import {
  animatedCardFileName,
  animatedCardProblem,
  isAnimatedCardSrc,
  isUploadedCardId,
  type CardImage,
} from '@/lib/callingCardArt'
import { CARD_SIZES, renderCallingCard, renderCardPoster } from '@/lib/image'
import { webpInfo } from '@/lib/webp'

/**
 * Calling cards from both sources: the built-in SVG designs (config/callingCards.ts) and the cards
 * admins upload (table calling_cards, public read). One shared list for the whole app, loaded the
 * first time something needs an uploaded card; admin actions reload it.
 */
export interface UploadedCallingCard {
  id: string
  name: string
  rarity: CallingCardRarity
  description: string | null
  image: CardImage
  active: boolean
  createdAt: string
}

/** Any card a profile can hold. `image` is set for uploaded cards. */
export interface ResolvedCallingCard {
  id: string
  name: string
  rarity: CallingCardRarity
  description: string
  image: CardImage | null
  active: boolean
  uploaded: boolean
}

const BUCKET = 'calling-cards'
const RARITIES: CallingCardRarity[] = ['common', 'rare', 'epic', 'legendary']

const uploaded = ref<UploadedCallingCard[]>([])
const loading = ref(true)
const error = ref<string | null>(null)
let pending: Promise<void> | null = null
let loadedOnce = false

async function fetchCards(): Promise<void> {
  const { data, error: e } = await supabase
    .from('calling_cards')
    .select('id, name, rarity, description, image_url, image_small_url, active, created_at')
    .order('created_at', { ascending: false })
  if (e) {
    error.value = 'Could not load the uploaded calling cards.'
  } else {
    error.value = null
    uploaded.value = (data ?? []).map((r) => ({
      id: r.id,
      name: r.name,
      rarity: RARITIES.includes(r.rarity as CallingCardRarity) ? (r.rarity as CallingCardRarity) : 'common',
      description: r.description,
      image: { src: r.image_url, small: r.image_small_url, animated: isAnimatedCardSrc(r.image_url) },
      active: r.active,
      createdAt: r.created_at,
    }))
  }
  loading.value = false
  loadedOnce = true
}

/** Loads the shared list once (later calls reuse it). */
function ensureLoaded(): Promise<void> {
  if (loadedOnce) return Promise.resolve()
  pending ??= fetchCards().finally(() => (pending = null))
  return pending
}

function reload(): Promise<void> {
  pending = fetchCards().finally(() => (pending = null))
  return pending
}

function fromUploaded(c: UploadedCallingCard): ResolvedCallingCard {
  return { id: c.id, name: c.name, rarity: c.rarity, description: c.description ?? '', image: c.image, active: c.active, uploaded: true }
}

/** The card behind a profiles.calling_card value; null for none or an unknown (deleted) card. */
export function resolveCallingCard(id: string | null | undefined): ResolvedCallingCard | null {
  if (!id) return null
  if (isUploadedCardId(id)) {
    void ensureLoaded()
    const c = uploaded.value.find((u) => u.id === id)
    return c ? fromUploaded(c) : null
  }
  const b = callingCardById(id)
  return b ? { ...b, image: null, active: true, uploaded: false } : null
}

export function useCallingCards() {
  void ensureLoaded()
  /** What a player can equip: active uploaded cards (newest first), then the built-in designs. */
  const pickable = computed<ResolvedCallingCard[]>(() => [
    ...uploaded.value.filter((c) => c.active).map(fromUploaded),
    ...callingCards.map((b) => ({ ...b, image: null, active: true, uploaded: false })),
  ])
  return { uploaded, pickable, loading, error, reload, resolve: resolveCallingCard }
}

// ---- Admin -----------------------------------------------------------------------------------

type Result = { ok: true } | { ok: false; message: string }

export interface CallingCardInput {
  name: string
  rarity: CallingCardRarity
  description: string
}

function storagePath(publicUrl: string): string | null {
  const i = publicUrl.indexOf(`/${BUCKET}/`)
  return i < 0 ? null : decodeURIComponent(publicUrl.slice(i + BUCKET.length + 2).split('?')[0] ?? '')
}

function dbMessage(e: { code?: string; message: string }): string {
  if (e.code === '23505') return 'There is already a card with that name.'
  if (e.code === '42501') return 'Only Admin and Staff can manage calling cards.'
  if (e.code === '23514') return 'Check the name (2–40 characters) and description (up to 200).'
  return 'Something went wrong. Try again.'
}

type Part = { blob: Blob; ext: string; path: string }

/**
 * The two files for a card. Still images are cropped and re-encoded (renderCallingCard). An
 * animated WebP can't go through the canvas (only its first frame survives), so the original bytes
 * are kept as the large file (`card-<ts>-anim.webp`; it must already be 15:4 and under 2 MB) and
 * the small file is a still first frame for lists and reduced motion.
 */
async function prepareFiles(cardId: string, file: File, focusY: number): Promise<{ ok: true; large: Part; small: Part; soft: boolean } | { ok: false; message: string }> {
  const stamp = Date.now()
  const info = file.type === 'image/webp' || file.name.toLowerCase().endsWith('.webp') ? webpInfo(new Uint8Array(await file.arrayBuffer())) : null
  try {
    if (info?.animated) {
      const problem = animatedCardProblem(info.width, info.height, file.size)
      if (problem) return { ok: false, message: problem }
      const poster = await renderCardPoster(file)
      return {
        ok: true,
        large: { blob: file, ext: 'webp', path: `${cardId}/${animatedCardFileName(stamp)}` },
        small: { ...poster, path: `${cardId}/card-${stamp}-sm.${poster.ext}` },
        soft: info.width < CARD_SIZES.large.width,
      }
    }
    const r = await renderCallingCard(file, focusY)
    return {
      ok: true,
      large: { ...r.large, path: `${cardId}/card-${stamp}.${r.large.ext}` },
      small: { ...r.small, path: `${cardId}/card-${stamp}-sm.${r.small.ext}` },
      soft: r.soft,
    }
  } catch {
    return { ok: false, message: 'Could not read that image. Use a PNG, JPG or WebP.' }
  }
}

/** Renders and uploads both files for a card; returns their public URLs. */
async function uploadFiles(cardId: string, file: File, focusY: number): Promise<{ ok: true; image: CardImage; paths: string[]; soft: boolean } | { ok: false; message: string }> {
  const prepared = await prepareFiles(cardId, file, focusY)
  if (!prepared.ok) return prepared
  const { large, small } = prepared
  const bucket = supabase.storage.from(BUCKET)
  for (const part of [large, small]) {
    // Explicit type: an animated original keeps the browser's File, whose type can be empty.
    const contentType = part.ext === 'webp' ? 'image/webp' : part.blob.type || `image/${part.ext === 'jpg' ? 'jpeg' : part.ext}`
    const { error: e } = await bucket.upload(part.path, part.blob, { contentType, upsert: false })
    if (e) {
      await bucket.remove([large.path, small.path])
      return { ok: false, message: 'Could not upload the image. Each file must be under 2 MB.' }
    }
  }
  const src = bucket.getPublicUrl(large.path).data.publicUrl
  return {
    ok: true,
    image: { src, small: bucket.getPublicUrl(small.path).data.publicUrl, animated: isAnimatedCardSrc(src) },
    paths: [large.path, small.path],
    soft: prepared.soft,
  }
}

/** Admin (is_admin()) actions on uploaded cards. RLS re-checks every write; the audit trigger logs them. */
export function useCallingCardAdmin() {
  const busy = ref(false)

  async function create(input: CallingCardInput, file: File, focusY = 0.5): Promise<Result & { soft?: boolean }> {
    busy.value = true
    try {
      const id = crypto.randomUUID()
      const up = await uploadFiles(id, file, focusY)
      if (!up.ok) return up
      const { error: e } = await supabase.from('calling_cards').insert({
        id,
        name: input.name.trim(),
        rarity: input.rarity,
        description: input.description.trim() || null,
        image_url: up.image.src,
        image_small_url: up.image.small,
      })
      if (e) {
        await supabase.storage.from(BUCKET).remove(up.paths)
        return { ok: false, message: dbMessage(e) }
      }
      await reload()
      return { ok: true, soft: up.soft }
    } finally {
      busy.value = false
    }
  }

  async function update(id: string, patch: Partial<CallingCardInput> & { active?: boolean }): Promise<Result> {
    busy.value = true
    try {
      const row: { name?: string; rarity?: string; description?: string | null; active?: boolean } = {}
      if (patch.name !== undefined) row.name = patch.name.trim()
      if (patch.rarity !== undefined) row.rarity = patch.rarity
      if (patch.description !== undefined) row.description = patch.description.trim() || null
      if (patch.active !== undefined) row.active = patch.active
      const { data, error: e } = await supabase.from('calling_cards').update(row).eq('id', id).select('id')
      if (e) return { ok: false, message: dbMessage(e) }
      if (!data?.length) return { ok: false, message: 'That card is gone. Refresh the page.' }
      await reload()
      return { ok: true }
    } finally {
      busy.value = false
    }
  }

  async function replaceImage(card: UploadedCallingCard, file: File, focusY = 0.5): Promise<Result & { soft?: boolean }> {
    busy.value = true
    try {
      const up = await uploadFiles(card.id, file, focusY)
      if (!up.ok) return up
      const { error: e } = await supabase
        .from('calling_cards')
        .update({ image_url: up.image.src, image_small_url: up.image.small })
        .eq('id', card.id)
      if (e) {
        await supabase.storage.from(BUCKET).remove(up.paths)
        return { ok: false, message: dbMessage(e) }
      }
      const old = [storagePath(card.image.src), storagePath(card.image.small)].filter((p): p is string => !!p)
      if (old.length) await supabase.storage.from(BUCKET).remove(old)
      await reload()
      return { ok: true, soft: up.soft }
    } finally {
      busy.value = false
    }
  }

  /** Deletes the card (the database unequips it from every profile), then its files. */
  async function remove(card: UploadedCallingCard): Promise<Result> {
    busy.value = true
    try {
      const { data, error: e } = await supabase.from('calling_cards').delete().eq('id', card.id).select('id')
      if (e) return { ok: false, message: dbMessage(e) }
      if (!data?.length) return { ok: false, message: 'That card is already gone.' }
      const files = [storagePath(card.image.src), storagePath(card.image.small)].filter((p): p is string => !!p)
      if (files.length) await supabase.storage.from(BUCKET).remove(files)
      await reload()
      return { ok: true }
    } finally {
      busy.value = false
    }
  }

  /** How many players have a card equipped (shown before deleting). */
  async function equippedCount(id: string): Promise<number | null> {
    const { count, error: e } = await supabase.from('profiles').select('id', { count: 'exact', head: true }).eq('calling_card', id)
    return e ? null : (count ?? 0)
  }

  return { busy, create, update, replaceImage, remove, equippedCount }
}
