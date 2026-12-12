import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { removePublicFiles } from '@/lib/publicFiles'
import { compressImage } from '@/lib/image'

export interface GameMode {
  id: string
  name: string
  sortOrder: number
  active: boolean
  /** Fixed series map number (1 = map 1 of every series), or null. */
  seriesSlot: number | null
}
export interface GameMap {
  id: string
  name: string
  active: boolean
  /** Admin-uploaded artwork (else the bundled art from lib/mapArt.ts). */
  imageUrl: string | null
}

type Result = { ok: true } | { ok: false; message: string }

/** Game modes, maps and which maps are legal in which mode (owner and admins edit). */
export function useGameData() {
  const modes = ref<GameMode[]>([])
  const maps = ref<GameMap[]>([])
  /** "mapId:modeId" pairs that are legal. */
  const legal = ref(new Set<string>())
  const loading = ref(true)
  const busy = ref(false)
  const TAKEN = 'That name is already in the list.'

  async function load() {
    loading.value = true
    const [m, mp, mm] = await Promise.all([
      supabase.from('game_modes').select('id, name, sort_order, active, series_slot').order('sort_order').order('name'),
      supabase.from('maps').select('id, name, active, image_url').order('name'),
      supabase.from('map_modes').select('map_id, mode_id'),
    ])
    modes.value = (m.data ?? []).map((x) => ({ id: x.id, name: x.name, sortOrder: x.sort_order, active: x.active, seriesSlot: x.series_slot }))
    maps.value = (mp.data ?? []).map((x) => ({ id: x.id, name: x.name, active: x.active, imageUrl: x.image_url }))
    legal.value = new Set((mm.data ?? []).map((x) => `${x.map_id}:${x.mode_id}`))
    loading.value = false
  }

  async function run(fn: () => PromiseLike<{ error: { code?: string; message: string } | null }>, unique?: string): Promise<Result> {
    busy.value = true
    const { error } = await fn()
    busy.value = false
    if (error) return { ok: false, message: dbErrorMessage(error, undefined, unique) }
    await load()
    return { ok: true }
  }

  /**
   * Adds a map to a mode's pool by name. Reuses an existing map with that name (reactivating it if
   * it was retired), otherwise creates it, so one map can be in several modes.
   */
  async function addMapToMode(modeId: string, rawName: string): Promise<Result> {
    const name = rawName.trim()
    if (!name) return { ok: false, message: 'Enter a map name.' }
    busy.value = true
    try {
      const existing = maps.value.find((m) => m.name.toLowerCase() === name.toLowerCase())
      let mapId = existing?.id
      if (!mapId) {
        const { data, error } = await supabase.from('maps').insert({ name }).select('id').single()
        if (error || !data) return { ok: false, message: dbErrorMessage(error, undefined, TAKEN) }
        mapId = data.id
      } else if (existing && !existing.active) {
        const { error } = await supabase.from('maps').update({ active: true }).eq('id', mapId)
        if (error) return { ok: false, message: dbErrorMessage(error) }
      }
      if (legal.value.has(`${mapId}:${modeId}`)) return { ok: false, message: `${existing?.name ?? name} is already in this mode.` }
      const { error } = await supabase.from('map_modes').insert({ map_id: mapId, mode_id: modeId })
      if (error) return { ok: false, message: dbErrorMessage(error, undefined, 'That map is already in this mode.') }
      return { ok: true }
    } finally {
      busy.value = false
      await load()
    }
  }

  /** Points a map at new artwork (null = the bundled art), then removes whichever file ends up unused. */
  async function setMapArt(mapId: string, url: string | null): Promise<Result> {
    const old = maps.value.find((m) => m.id === mapId)?.imageUrl
    const r = await run(() => supabase.from('maps').update({ image_url: url }).eq('id', mapId))
    await removePublicFiles('map-media', [r.ok ? old : url])
    return r
  }

  /** Admins: compress (WebP, 1920px max) and upload a map's artwork to map-media, then save its URL. */
  async function uploadMapArt(mapId: string, file: File): Promise<Result> {
    let blob: Blob
    let ext: string
    try {
      ;({ blob, ext } = await compressImage(file, 1920))
    } catch {
      return { ok: false, message: 'Could not read that image. Use a PNG, JPG or WebP.' }
    }
    busy.value = true
    const path = `${mapId}/art-${Date.now()}.${ext}`
    const { error } = await supabase.storage.from('map-media').upload(path, blob, { contentType: blob.type || `image/${ext}`, upsert: false })
    busy.value = false
    if (error) return { ok: false, message: 'Could not upload the image. It must be under 3 MB.' }
    const { data } = supabase.storage.from('map-media').getPublicUrl(path)
    return setMapArt(mapId, data.publicUrl)
  }

  /** Maps in a mode's pool, alphabetical. */
  const mapsInMode = (modeId: string) => maps.value.filter((m) => legal.value.has(`${m.id}:${modeId}`))

  return {
    addMapToMode,
    uploadMapArt,
    /** Back to the bundled art (or none). */
    clearMapArt: (mapId: string) => setMapArt(mapId, null),
    mapsInMode,
    modes,
    maps,
    legal,
    loading,
    busy,
    load,
    addMode: (name: string) =>
      run(() => supabase.from('game_modes').insert({ name: name.trim(), sort_order: modes.value.length + 1 }), TAKEN),
    updateMode: (id: string, patch: { name?: string; active?: boolean; sort_order?: number; series_slot?: number | null }) =>
      run(() => supabase.from('game_modes').update(patch).eq('id', id), TAKEN),
    addMap: (name: string) => run(() => supabase.from('maps').insert({ name: name.trim() }), TAKEN),
    updateMap: (id: string, patch: { name?: string; active?: boolean }) =>
      run(() => supabase.from('maps').update(patch).eq('id', id), TAKEN),
    setLegal: (mapId: string, modeId: string, on: boolean) =>
      run(() =>
        on
          ? supabase.from('map_modes').insert({ map_id: mapId, mode_id: modeId })
          : supabase.from('map_modes').delete().eq('map_id', mapId).eq('mode_id', modeId),
      ),
  }
}

/**
 * The series_slot of each map's fixed mode for one match (public.match_mode_slots: playoff rounds
 * have their own order), index 0 = map 1; null when it can't be read (the default order is used).
 */
export async function loadModeOrder(matchId: string): Promise<(number | null)[] | null> {
  const { data, error } = await supabase.rpc('match_mode_slots', { p_match_id: matchId })
  return error || !data ? null : data
}
