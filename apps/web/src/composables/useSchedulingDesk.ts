import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { useRealtime } from './useRealtime'
import type { Result } from './useAdmin'
import { toPoll, type PollRow, type PollSlot } from '@/lib/availability'
import type { DeskOutcome, DeskProposal, DeskReschedule, DeskRow, ForfeitSide } from '@/lib/schedulingDesk'
import type { Database } from '@/types/database'

type RawRow = Database['public']['Functions']['scheduling_desk']['Returns'][number]
type RawHistory = Database['public']['Functions']['match_time_history']['Returns'][number]

export interface DeskHistoryItem {
  kind: 'proposal' | 'reschedule'
  id: string
  teamTag: string | null
  byName: string | null
  proposedAt: string
  status: string
  createdAt: string
  respondedAt: string | null
  respondedByName: string | null
}

function obj(v: unknown): Record<string, unknown> | null {
  return v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : null
}

function toRow(r: RawRow): DeskRow {
  const p = obj(r.pending_proposal)
  const rs = obj(r.reschedule)
  const pending: DeskProposal | null = p
    ? { id: String(p.id), teamId: String(p.team_id), proposedAt: String(p.proposed_at), createdAt: String(p.created_at), by: (p.by as string | null) ?? null }
    : null
  const reschedule: DeskReschedule | null = rs
    ? {
        id: String(rs.id),
        teamId: (rs.team_id as string | null) ?? null,
        proposedAt: String(rs.proposed_at),
        status: rs.status as DeskReschedule['status'],
        createdAt: String(rs.created_at),
        respondedAt: (rs.responded_at as string | null) ?? null,
      }
    : null
  return {
    id: r.match_id,
    divisionId: r.division_id ?? null,
    divisionName: r.division_name ?? null,
    stage: r.stage as DeskRow['stage'],
    playoffRound: r.playoff_round ?? null,
    week: r.week,
    status: r.status,
    timeTbd: r.time_tbd,
    scheduledAt: r.scheduled_at,
    defaultAt: r.default_at,
    playBy: r.play_by ?? null,
    doubleForfeit: r.double_forfeit,
    forfeitTeamId: r.forfeit_team_id ?? null,
    winnerTeamId: r.winner_team_id ?? null,
    homeSeries: r.home_series ?? null,
    awaySeries: r.away_series ?? null,
    home: { id: r.home_team_id, name: r.home_name, tag: r.home_tag, logoUrl: r.home_logo_url ?? null, forfeits: r.home_forfeits ?? 0, tried: r.home_tried },
    away: { id: r.away_team_id, name: r.away_name, tag: r.away_tag, logoUrl: r.away_logo_url ?? null, forfeits: r.away_forfeits ?? 0, tried: r.away_tried },
    proposalCount: r.proposal_count ?? 0,
    pending,
    outcome: (r.predicted_outcome as DeskOutcome | null) ?? null,
    reschedule,
    channelId: r.discord_match_channel_id ?? null,
    recused: r.recused,
  }
}

/** Admin → Scheduling: every regular-season and playoff match of a season, kept fresh by realtime. */
export function useSchedulingDesk(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<DeskRow[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      rows.value = []
      loading.value = false
      return
    }
    // scheduling_desk doesn't return these columns: read them from matches.
    const [{ data, error: err }, { data: more }] = await Promise.all([
      supabase.rpc('scheduling_desk', { p_season_id: s }),
      supabase.from('matches').select('id, best_of, schedule_by, time_set_by_staff').eq('season_id', s),
    ])
    error.value = err ? dbErrorMessage(err) : null
    const extra = new Map((more ?? []).map((m) => [m.id, m]))
    rows.value = (data ?? []).map((r) => {
      const x = extra.get(r.match_id)
      return { ...toRow(r), bestOf: x?.best_of ?? 3, scheduleBy: x?.schedule_by ?? null, timeSetByStaff: x?.time_set_by_staff ?? false }
    })
    loading.value = false
  }

  watch(
    () => toValue(seasonId),
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  useRealtime('scheduling-desk', [{ table: 'matches' }, { table: 'match_time_proposals' }, { table: 'reschedule_requests' }], () => void load())

  async function run(p: PromiseLike<{ error: { code?: string; message: string } | null }>): Promise<Result> {
    const { error: err } = await p
    if (err) return { ok: false, message: dbErrorMessage(err) }
    void load()
    return { ok: true, value: undefined }
  }

  return {
    rows,
    loading,
    error,
    reload: load,
    /** `override`: Staff confirmed the warnings (deskWarnings). */
    setTime: (matchId: string, at: string, reason: string, override = false) =>
      run(supabase.rpc('admin_set_match_time', { p_match_id: matchId, p_at: at, p_reason: reason, p_override: override })),
    extendDeadline: (matchId: string, playBy: string, reason: string) =>
      run(supabase.rpc('admin_extend_deadline', { p_match_id: matchId, p_play_by: playBy, p_reason: reason })),
    forfeit: (matchId: string, side: ForfeitSide, reason: string) =>
      run(supabase.rpc('admin_forfeit_match', { p_match_id: matchId, p_side: side, p_reason: reason })),
  }
}

/** Hours both teams marked in the availability poll, most players first (4+ from each team). */
export async function loadBothFree(matchId: string): Promise<PollSlot[]> {
  const { data } = await supabase.rpc('match_availability_poll', { p_match_id: matchId })
  if (!data) return []
  return toPoll(data as unknown as PollRow)
    .slots.filter((s) => s.home >= 4 && s.away >= 4)
    .sort((a, b) => b.home + b.away - (a.home + a.away) || a.at.localeCompare(b.at))
}

/** The proposal and reschedule history of one match (loaded when a card is expanded). */
export async function loadMatchTimeHistory(matchId: string): Promise<Result<DeskHistoryItem[]>> {
  const { data, error } = await supabase.rpc('match_time_history', { p_match_id: matchId })
  if (error) return { ok: false, message: dbErrorMessage(error) }
  return {
    ok: true,
    value: (data ?? []).map((h: RawHistory) => ({
      kind: h.kind as DeskHistoryItem['kind'],
      id: h.id,
      teamTag: h.team_tag ?? null,
      byName: h.by_name ?? null,
      proposedAt: h.proposed_at,
      status: h.status,
      createdAt: h.created_at,
      respondedAt: h.responded_at ?? null,
      respondedByName: h.responded_by_name ?? null,
    })),
  }
}
