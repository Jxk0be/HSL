import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { compressImage } from '@/lib/image'
import { casterShotPath, toSheetPayload, type Sheet, type StoredLine } from '@/lib/casterStats'
import type { Board } from '@/lib/scoreboard'
import { useAuthStore } from '@/stores/auth'
import type { Json } from '@/types/database'

type Result<T = undefined> = { ok: true; value: T } | { ok: false; message: string }

/** A player the stat editor can pick (registered player or Discord server member). */
export interface StatPlayerOption {
  key: string
  name: string
  userId: string | null
  teamId: string | null
  sub: boolean
  /** Approved emergency sub for this match (team_id is the team they play for). */
  emergencySub: boolean
  registered: boolean
  inServer: boolean
  banned: boolean
  /** No account yet: imported, or added by name on an earlier sheet. */
  unlinked?: boolean
  /** Tag of the team an unlinked player played for. */
  hint?: string | null
}

/** Rosters first, then people matching `search` (casters, Admin and Staff only). */
export async function searchStatPlayers(matchId: string, search: string | null): Promise<StatPlayerOption[]> {
  const { data } = await supabase.rpc('stat_player_options', { p_match_id: matchId, p_search: search ?? undefined })
  return (data ?? []).map((r) => ({
    key: r.player_key,
    name: r.display_name,
    userId: r.user_id,
    teamId: r.team_id,
    sub: r.is_sub,
    emergencySub: r.is_esub,
    registered: r.registered,
    inServer: r.in_server,
    banned: r.banned,
    unlinked: r.unlinked,
    hint: r.hint,
  }))
}

/** Reads an uploaded scoreboard screenshot (read-scoreboard, Gemini's free tier). Writes nothing. */
export async function readScoreboard(matchId: string, path: string): Promise<Result<Board>> {
  const { data, error } = await supabase.functions.invoke<{ ok: boolean; board?: Board; error?: string }>('read-scoreboard', {
    body: { match_id: matchId, path },
  })
  if (error || !data?.ok || !data.board) {
    return { ok: false, message: data?.error ?? 'The scoreboard couldn’t be read. Try again, or type the numbers in.' }
  }
  return { ok: true, value: data.board }
}

export interface StoredSheet {
  canEdit: boolean
  recused: boolean
  claimedBy: string | null
  enteredBy: string | null
  savedAt: string | null
  notes: string | null
  screenshots: Record<string, string[]>
  lines: StoredLine[]
}

/** The stored sheet for one match, plus signed screenshot previews. */
export function useCasterSheet(matchId: MaybeRefOrGetter<string | null | undefined>) {
  const sheet = ref<StoredSheet | null>(null)
  const previews = ref<Record<string, string>>({})
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function sign(paths: string[]) {
    if (!paths.length) return
    const { data } = await supabase.storage.from('screenshots').createSignedUrls(paths, 3600)
    const next = { ...previews.value }
    for (const [i, p] of paths.entries()) if (data?.[i]?.signedUrl) next[p] = data[i]!.signedUrl
    previews.value = next
  }

  async function load() {
    const id = toValue(matchId)
    if (!id) return
    const { data, error: err } = await supabase.rpc('caster_sheet', { p_match_id: id })
    if (err) {
      error.value = dbErrorMessage(err)
      loading.value = false
      return
    }
    const d = (data ?? {}) as Record<string, unknown>
    sheet.value = {
      canEdit: d.can_edit === true,
      recused: d.recused === true,
      claimedBy: (d.claimed_by as string | null) ?? null,
      enteredBy: (d.entered_by as string | null) ?? null,
      savedAt: (d.saved_at as string | null) ?? null,
      notes: (d.notes as string | null) ?? null,
      screenshots: (d.screenshots as Record<string, string[]>) ?? {},
      lines: (d.lines as StoredLine[]) ?? [],
    }
    await sign(Object.values(sheet.value.screenshots).flat())
    loading.value = false
  }

  /** Compresses and uploads scoreboard screenshots for one map; returns the new paths. */
  async function upload(mapNumber: number, files: File[]): Promise<{ paths: string[]; failed: number }> {
    const id = toValue(matchId)
    const paths: string[] = []
    let failed = 0
    if (!id) return { paths, failed: files.length }
    for (const [i, file] of files.entries()) {
      try {
        const { blob, ext } = await compressImage(file)
        const path = casterShotPath(id, mapNumber, `${Date.now().toString(36)}${i}`, ext)
        const { error: err } = await supabase.storage.from('screenshots').upload(path, blob, { contentType: blob.type, upsert: false })
        if (err) failed++
        else paths.push(path)
      } catch {
        failed++
      }
    }
    await sign(paths)
    return { paths, failed }
  }

  async function save(form: Sheet): Promise<Result<{ lines: number; warnings: string[] }>> {
    const id = toValue(matchId)
    if (!id) return { ok: false, message: 'Match not found.' }
    const { data, error: err } = await supabase.rpc('caster_save_stats', { p_match_id: id, p_sheet: toSheetPayload(form) as unknown as Json })
    if (err) return { ok: false, message: dbErrorMessage(err) }
    const r = (data ?? {}) as { lines?: number; warnings?: string[] }
    await load()
    return { ok: true, value: { lines: r.lines ?? 0, warnings: r.warnings ?? [] } }
  }

  watch(
    () => toValue(matchId),
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  return { sheet, previews, loading, error, reload: load, upload, save }
}

export interface StatsQueueItem {
  matchId: string
  week: number
  stage: string
  scheduledAt: string
  home: { tag: string; name: string }
  away: { tag: string; name: string }
  resultMaps: number
  sheetMaps: number
  flagged: boolean
  claimedBy: string | null
  enteredBy: string | null
  canEdit: boolean
}

/** "Stats needed": confirmed matches with no sheet, and flagged sheets. Oldest first. */
export function useStatsQueue() {
  const items = ref<StatsQueueItem[]>([])
  const loading = ref(true)
  async function load() {
    const { data } = await supabase.rpc('caster_stats_queue')
    items.value = (data ?? []).map((r) => ({
      matchId: r.match_id,
      week: r.week,
      stage: r.stage,
      scheduledAt: r.scheduled_at,
      home: { tag: r.home_tag, name: r.home_name },
      away: { tag: r.away_tag, name: r.away_name },
      resultMaps: r.result_maps,
      sheetMaps: r.sheet_maps,
      flagged: r.flagged,
      claimedBy: r.claimed_by,
      enteredBy: r.entered_by,
      canEdit: r.can_edit,
    }))
    loading.value = false
  }
  void load()
  return { items, loading, reload: load }
}

/** Caster section → Refresh members: the bot re-reads the Discord member list now. */
export async function refreshServerMembers(): Promise<Result<number>> {
  const { data, error } = await supabase.functions.invoke<{ ok: boolean; members?: number; error?: string }>('discord-sync', {
    body: { action: 'refresh_members' },
  })
  if (error || !data?.ok) return { ok: false, message: data?.error ?? 'The bot couldn’t read the member list. Try again in a minute.' }
  return { ok: true, value: data.members ?? 0 }
}

/** The signed-in caster's stream channel (profiles.stream_url). */
export function useMyStream() {
  const auth = useAuthStore()
  const url = ref<string | null>(null)
  const loading = ref(true)
  async function load() {
    const uid = auth.profile?.id
    if (!uid) return
    const { data } = await supabase.from('profiles').select('stream_url').eq('id', uid).maybeSingle()
    url.value = data?.stream_url ?? null
    loading.value = false
  }
  async function save(next: string): Promise<Result> {
    const uid = auth.profile?.id
    if (!uid) return { ok: false, message: 'Sign in first.' }
    const value = next.trim() || null
    const { error } = await supabase.from('profiles').update({ stream_url: value }).eq('id', uid)
    if (error) return { ok: false, message: dbErrorMessage(error) }
    url.value = value
    return { ok: true, value: undefined }
  }
  void load()
  return { url, loading, save }
}

export interface CasterCard {
  userId: string
  name: string
  avatarUrl: string | null
  streamUrl: string | null
  liveMatchId: string | null
  liveUrl: string | null
  recent: {
    matchId: string
    scheduledAt: string
    week: number
    stage: string
    homeTag: string
    awayTag: string
    homeSeries: number | null
    awaySeries: number | null
    vodUrl: string | null
  }[]
}

/** Public /casters page. */
export function useCasterDirectory() {
  const casters = ref<CasterCard[]>([])
  const loading = ref(true)
  async function load() {
    const { data } = await supabase.rpc('caster_directory')
    casters.value = (data ?? []).map((c) => ({
      userId: c.user_id,
      name: c.name,
      avatarUrl: c.avatar_url,
      streamUrl: c.stream_url,
      liveMatchId: c.live_match_id,
      liveUrl: c.live_url,
      // `recent` is a jsonb list built by caster_directory().
      recent: ((c.recent as unknown as Record<string, unknown>[] | null) ?? []).map((r) => ({
        matchId: String(r.match_id),
        scheduledAt: String(r.scheduled_at),
        week: Number(r.week),
        stage: String(r.stage),
        homeTag: String(r.home_tag),
        awayTag: String(r.away_tag),
        homeSeries: (r.home_series as number | null) ?? null,
        awaySeries: (r.away_series as number | null) ?? null,
        vodUrl: (r.vod_url as string | null) ?? null,
      })),
    }))
    loading.value = false
  }
  void load()
  return { casters, loading, reload: load }
}
