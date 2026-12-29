import { computed, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { ACCEPTED_IMAGE_TYPES, compressImage } from '@/lib/image'
import { useAuthStore } from '@/stores/auth'
import {
  applicationState,
  type Answers,
  type ApplicationReview,
  type MyApplication,
  type ProofKind,
  type QuizKey,
  type Signals,
} from '@/lib/teamApplication'
import type { Json } from '@/types/database'

type Result = { ok: true } | { ok: false; message: string }
const result = (error: Parameters<typeof dbErrorMessage>[0]): Result => (error ? { ok: false, message: dbErrorMessage(error) } : { ok: true })

/** Signed links (an hour) for proof screenshots, added to `into` by path. */
async function signProofs(paths: string[], into: Record<string, string>): Promise<Record<string, string>> {
  const missing = paths.filter((p) => !into[p])
  if (!missing.length) return into
  const { data } = await supabase.storage.from('screenshots').createSignedUrls(missing, 3600)
  const next = { ...into }
  for (const d of data ?? []) if (d.path && d.signedUrl) next[d.path] = d.signedUrl
  return next
}

/**
 * The viewer's team application (captain or manager of a pending team; null for everyone else).
 * `failed` = the read didn't work, so pages can say so instead of "nothing to fill out".
 */
export function useTeamApplication() {
  const auth = useAuthStore()
  const application = ref<MyApplication | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  const busy = ref(false)

  async function load() {
    loading.value = true
    if (!auth.team) {
      application.value = null
      failed.value = false
    } else {
      const { data, error } = await supabase.rpc('my_team_application')
      failed.value = Boolean(error)
      if (!error) application.value = data as unknown as MyApplication | null
    }
    loading.value = false
  }
  watch(() => auth.team?.id, load, { immediate: true })

  async function act(fn: () => PromiseLike<{ error: Parameters<typeof dbErrorMessage>[0] }>): Promise<Result> {
    busy.value = true
    const { error } = await fn()
    busy.value = false
    return result(error)
  }

  const start = (takeOver = false) =>
    act(() => supabase.rpc('start_team_application', { p_team_id: application.value!.team_id, p_take_over: takeOver }))

  async function save(answers: Answers, quiz: Partial<Record<QuizKey, string>>, signals: Signals): Promise<Result> {
    const { error } = await supabase.rpc('save_team_application', {
      p_team_id: application.value!.team_id,
      p_answers: answers as NonNullable<Json>,
      p_quiz: quiz as NonNullable<Json>,
      p_signals: signals as unknown as NonNullable<Json>,
    })
    return result(error)
  }

  const submit = (ranksConfirmed: boolean) =>
    act(() => supabase.rpc('submit_team_application', { p_team_id: application.value!.team_id, p_ranks_confirmed: ranksConfirmed }))

  /** Upload a player's rank screenshot and save it; the one it replaces is deleted. */
  async function addProof(userId: string, kind: ProofKind, url: string, file: File): Promise<Result> {
    if (!ACCEPTED_IMAGE_TYPES.includes(file.type)) return { ok: false, message: 'Use a PNG, JPG or WebP image.' }
    const team = application.value!.team_id
    const bucket = supabase.storage.from('screenshots')
    let path: string
    try {
      const { blob, ext } = await compressImage(file)
      path = `applications/${team}/${userId}-${Date.now().toString(36)}.${ext}`
      const { error } = await bucket.upload(path, blob, { contentType: blob.type, upsert: false })
      if (error) return { ok: false, message: 'The screenshot could not be uploaded. Please try again.' }
    } catch {
      return { ok: false, message: 'That image could not be read. Try another file.' }
    }
    const { data: old, error } = await supabase.rpc('save_rank_proof', {
      p_team_id: team,
      p_user_id: userId,
      p_kind: kind,
      p_path: path,
      p_url: url.trim() || undefined,
    })
    if (error) {
      await bucket.remove([path])
      return result(error)
    }
    if (old) await bucket.remove([old])
    const players = application.value!.players
    application.value!.players = players.map((p) => (p.user_id === userId ? { ...p, proof: { kind, url: url.trim() || null, path } } : p))
    return { ok: true }
  }

  const proofUrls = ref<Record<string, string>>({})
  watch(
    () => (application.value?.mine && application.value.status !== 'submitted' ? application.value.players.flatMap((p) => p.proof?.path ?? []) : []),
    async (paths) => (proofUrls.value = await signProofs(paths, proofUrls.value)),
  )

  return { application, loading, failed, busy, proofUrls, reload: load, start, save, submit, addProof }
}

/** Dashboard to-do: the application's title while it waits on the viewer, else null. */
export function useApplicationTodo() {
  const { application } = useTeamApplication()
  return computed(() => {
    const s = application.value ? applicationState(application.value) : null
    return s?.todo ? s.title : null
  })
}

/** Control center → Season → Team approvals: every pending team's application (Staff; recused ones without content). */
export function useApplicationReviews(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const reviews = ref(new Map<string, ApplicationReview>())
  const loading = ref(true)
  const failed = ref(false)
  const busy = ref(false)
  const proofUrls = ref<Record<string, string>>({})

  async function load() {
    const id = toValue(seasonId)
    if (!id) {
      reviews.value = new Map()
      loading.value = false
      return
    }
    loading.value = true
    const { data, error } = await supabase.rpc('admin_team_applications', { p_season_id: id })
    failed.value = Boolean(error)
    const list = (data ?? []) as unknown as ApplicationReview[]
    if (!error) reviews.value = new Map(list.map((r) => [r.team_id, r]))
    loading.value = false
    proofUrls.value = await signProofs(list.flatMap((r) => (r.players ?? []).flatMap((p) => p.proof?.path ?? [])), proofUrls.value)
  }
  watch(() => toValue(seasonId), load, { immediate: true })

  async function askForMore(teamId: string, note: string): Promise<Result> {
    busy.value = true
    const { error } = await supabase.rpc('admin_return_application', { p_team_id: teamId, p_note: note })
    busy.value = false
    if (!error) await load()
    return result(error)
  }
  /** Admins only: approve with no application, with a public reason. */
  async function approveWithout(teamId: string, divisionId: string | null, reason: string): Promise<Result> {
    busy.value = true
    const { error } = await supabase.rpc('admin_approve_without_application', {
      p_team_id: teamId,
      // The function takes null (one division); the generated type doesn't say so.
      p_division_id: divisionId as string,
      p_reason: reason,
    })
    busy.value = false
    return result(error)
  }
  return { reviews, loading, failed, busy, proofUrls, reload: load, askForMore, approveWithout }
}

/** Control center → Season → Team approvals: one approved team's application, read when Staff open it. */
export function useApprovedApplication() {
  const review = ref<ApplicationReview | null>(null)
  const loading = ref(false)
  const error = ref<string | null>(null)
  const proofUrls = ref<Record<string, string>>({})
  let latest = 0

  async function load(teamId: string) {
    const run = ++latest
    review.value = null
    error.value = null
    loading.value = true
    // Signed links last an hour, so each opening gets new ones.
    proofUrls.value = {}
    const { data, error: failed } = await supabase.rpc('admin_approved_application', { p_team_id: teamId })
    if (run !== latest) return
    loading.value = false
    if (failed) {
      error.value = dbErrorMessage(failed)
      return
    }
    const r = data as unknown as ApplicationReview
    review.value = r
    const urls = await signProofs((r.players ?? []).flatMap((p) => p.proof?.path ?? []), {})
    if (run === latest) proofUrls.value = urls
  }
  return { review, loading, error, proofUrls, load }
}
