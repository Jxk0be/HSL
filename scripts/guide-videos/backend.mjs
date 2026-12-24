/**
 * The fake league behind the videos. Every request the page makes is answered here, so nothing ever
 * reaches the real database. All people and teams are made up. Dates are week 1 of a season that
 * starts Monday, February 1, 2027.
 */
import fs from 'node:fs'
import path from 'node:path'
import { chromium } from 'playwright-core'
import sharp from 'sharp'

export const SITE = 'https://thehellsentleague.netlify.app'
export const API = 'https://mockhsl.supabase.co'
const HERE = import.meta.dirname
export const DIST = path.join(HERE, 'dist')
export const art = (name) => path.join(HERE, 'art', name)

export const id = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`
const HOUR = 3_600_000

export const MATCH = id(800)
export const PLAY_BY = '2027-02-08T00:00:00.000Z' // Sunday 7 PM ET
export const SCHEDULE_BY = '2027-02-03T22:00:00.000Z' // Wednesday 5 PM ET
export const AGREED = '2027-02-05T02:00:00.000Z' // Thursday 9 PM ET

/** Everything a scene can change. `reset()` puts it back between scenes. */
export const S = {}
export function reset() {
  Object.assign(S, {
    t: Date.parse('2027-02-02T18:00:00-05:00'),
    me: 1,
    season: 'regular',
    // The match
    status: 'scheduled', at: null, bystaff: false, proposals: [], in: new Set(), veto: null,
    mine: null, theirs: null, mismatches: [], maps: [], noShow: null, reportable: false, dispute: null,
    hours: { 2: [68, 69, 70], 3: [68, 69], 4: [69, 70], 5: [69, 70], 6: [68, 69], 7: [69], 8: [68, 69, 117] },
    // Creating a team
    team: null, roster: [], invites: [], app: null,
    // Finding a team
    fresh: false, post: null, invited: false, joined: false,
  })
}
reset()

const now = () => new Date(S.t).toISOString()
const later = (days) => new Date(S.t + days * 24 * HOUR).toISOString()

const person = (n, name, number, rank, platform, card = null) => ({
  id: id(n), discord_username: name, avatar_url: `${API}/avatar/${n}.png`, activision_id: `${name}#${number}`, platform,
  age_confirmed_at: null, controller_confirmed_at: null, is_free_agent: true, is_player: true, cod_rank: rank, rank_exception_at: null,
  banned_until: null, created_at: '2027-01-02T00:00:00Z', updated_at: '2027-01-02T00:00:00Z', bio: null, main_role: 'Flex', profile_color: 'gold',
  twitch_handle: null, youtube_handle: null, x_handle: null, tiktok_handle: null, calling_card: card, stream_url: null, discord_dms: true,
})
export const PEOPLE = [
  person(1, 'Marrow', 4410927, 'diamond', 'playstation', 'contour'),
  person(2, 'Vantage', 7710245, 'platinum', 'xbox', 'zeroed-in'),
  person(3, 'Kestrel', 3308816, 'diamond', 'pc'),
  person(4, 'Dusk', 9921470, 'crimson_1', 'playstation', 'the-order'),
  person(5, 'Sable', 5520183, 'diamond', 'xbox'),
  person(6, 'Nomad', 1180426, 'platinum', 'pc'),
  person(7, 'Fenix', 6604912, 'diamond', 'playstation'),
  person(8, 'Quill', 2097351, 'diamond', 'xbox'),
]
const COLORS = ['', '#8a6d2b', '#4b6a78', '#6d4f73', '#5c6b45', '#3d5f86', '#7a4a3c', '#55506e', '#3f6b5e']
export const nameOf = (n) => PEOPLE[n - 1].discord_username
/** A signed-in viewer who hasn't filled in their profile yet, for the "find a team" video. */
const viewer = () => {
  const p = PEOPLE[S.me - 1]
  return S.fresh ? { ...p, activision_id: null, platform: null, cod_rank: null, calling_card: null } : p
}

// Season 2 as it is set up on the live site.
const season = () => ({
  id: id(100), name: 'Season 2', status: S.season, starts_on: S.season === 'signups' ? null : '2027-02-01', map_veto_enabled: true, availability_poll_enabled: true,
  matches_per_week: 2, prize_text: null, max_roster: 7, max_starters: 4, max_subs: 3, roster_lock_at: null, playoffs_start_at: null, playoffs_start_by: null,
  match_nights: [], match_time: '21:00', team_scheduling: true, play_by_time: '19:00', timezone: 'America/New_York', playoff_teams: 8, regular_weeks: 6,
  regular_best_of: 5, banner_url: null, team_applications_required: true, crimson_tiers_required: true, iridescent_exception_required: false,
})
const DIVISIONS = [
  { id: id(201), name: 'Ascension', tier: 1, min_rank: 'crimson_2', max_rank: null },
  { id: id(202), name: 'Genesis', tier: 2, min_rank: null, max_rank: 'crimson_1' },
]

const logo = (n) => `${API}/storage/v1/object/public/team-logos/x/${n}.png`
const member = (n) => ({ id: id(300 + n), user_id: id(n), role: 'starter', joined_at: now(), left_at: null, is_emergency: false, profile: PEOPLE[n - 1] })
const team = (n, name, tag, file, first) => ({
  id: id(n), name, tag, description: null, captain_id: id(first), co_captain_id: null, co_captain_2_id: null, season_id: id(100), requested_division_id: id(202), division_id: id(202),
  logo_url: logo(file), banner_url: null, status: 'approved', forfeit_count: 0, review_note: null, banned_at: null, banned_reason: null,
  division: DIVISIONS[1], members: [0, 1, 2, 3].map((i) => member(first + i)),
})
export const HOME = team(500, 'Grave Shift', 'GRV', 'logo', 1)
export const AWAY = team(501, 'Cold Signal', 'CLD', 'logo2', 5)
const withSeason = (t) => t && { ...t, season: season() }
/** The team being created in "create a team". */
const ownTeam = () => S.team && withSeason({ ...S.team, division: DIVISIONS.find((d) => d.id === S.team.division_id) ?? null, members: S.roster.map(member) })
/** The viewer's team right now. */
const myTeam = () => {
  if (S.season === 'signups') return S.joined ? withSeason({ ...HOME, members: [1, 2, 4, 3].map(member) }) : ownTeam()
  return withSeason(S.me <= 4 ? HOME : AWAY)
}
export const mySide = () => (S.me <= 4 ? HOME : AWAY)

// ---- Maps ------------------------------------------------------------------------------------
const MODES = [['Hardpoint', 1], ['Hijack', 2], ['Search & Destroy', 3]].map(([name, s]) => ({ id: id(600 + s), name, sort_order: s, active: true, series_slot: s }))
const POOLS = {
  1: ['Sentry', 'Lotus', 'Munition', 'Lithium', 'Rooftops', 'Reactor'],
  2: ['Lotus', 'Lithium', 'Munition'],
  3: ['Lotus', 'Coal', 'Munition', 'Reactor', 'Rooftops', 'Silkworm'],
}
const MAPS = ['Coal', 'Lithium', 'Lotus', 'Munition', 'Reactor', 'Rooftops', 'Sentry', 'Silkworm'].map((name, i) => ({ id: id(701 + i), name, active: true, image_url: null }))
const mapId = (name) => MAPS.find((m) => m.name === name).id
const LEGAL = Object.entries(POOLS).flatMap(([s, names]) => names.map((n) => ({ mode_id: id(600 + +s), map_id: mapId(n), map: n, in_veto_pool: true })))
/** match_mode_slots(): the regular season's best of 5. */
export const MODE_ORDER = [1, 3, 2, 1, 3]

// ---- Map veto: the bo5_regular order from migration early_veto -------------------------------
const STEPS = [
  ['A', 'ban', 1], ['B', 'ban', 1], ['A', 'pick', 1, 1], ['B', 'side', 1, 1], ['B', 'pick', 1, 4], ['A', 'side', 1, 4],
  ['B', 'ban', 3], ['A', 'ban', 3], ['B', 'pick', 3, 2], ['A', 'side', 3, 2], ['A', 'pick', 3, 5], ['B', 'side', 3, 5],
  ['A', 'ban', 2], ['B', 'ban', 2], [null, 'last', 2, 3], ['B', 'side', 2, 3],
].map(([t, action, slot, map]) => ({ team: t, action, mode_id: id(600 + slot), mode: MODES[slot - 1].name, map: map ?? null }))
/** The choices of the veto in the videos, in turn order ('last' plays itself). */
export const VETO_SCRIPT = ['A', 'Rooftops', 'Lithium', 'Sentry', '1', 'Reactor', '1', 'Silkworm', 'Coal', 'Lotus', '1', 'Munition', '2', 'Lotus', 'Lithium', '1']

export function startVeto() {
  S.veto = {
    match_id: MATCH, season_id: id(100), home_team_id: HOME.id, away_team_id: AWAY.id, seconds: 60, steps: STEPS, pool: LEGAL, chooser_team_id: HOME.id, coin_flip: true,
    team_a_id: null, status: 'running', position: 0, paused_at: null, control_team_id: null, version: 1, started_at: now(),
    cutoff_at: new Date(Date.parse(AGREED) - 8 * HOUR).toISOString(), random_at: new Date(Date.parse(AGREED) - HOUR / 2).toISOString(),
    step_ends_at: new Date(Date.parse(AGREED) - 8 * HOUR).toISOString(), home_seconds: 0, away_seconds: 0, turn_started_at: now(), lineup: [], played: [],
  }
}
const vetoTeam = (v) => {
  if (v.position === 0) return HOME.id
  const t = STEPS[v.position - 1]
  return t.team ? ((t.team === 'A') === (v.team_a_id === HOME.id) ? HOME.id : AWAY.id) : null
}
/** Plays one turn; `after` = how long the team took, in minutes. */
export function playVeto(choice, after = 0) {
  const v = S.veto
  const turn = v.position ? STEPS[v.position - 1] : { action: 'choose', mode_id: null, map: null }
  const by = vetoTeam(v)
  const m = MAPS.find((x) => x.id === choice || x.name === choice)
  v.played.push({ position: v.position, team_id: by, action: turn.action, mode_id: turn.mode_id, map_number: turn.map, map_id: m?.id ?? null, value: m?.name ?? choice, auto: false, by_staff: false })
  if (turn.action === 'choose') v.team_a_id = choice === 'A' ? by : by === HOME.id ? AWAY.id : HOME.id
  if (turn.action === 'pick' || turn.action === 'last') {
    v.lineup.push({ number: turn.map, mode_id: turn.mode_id, mode: turn.mode, map_id: m.id, map: m.name, picked_by: by, team1_id: null })
    v.lineup.sort((a, b) => a.number - b.number)
  }
  if (turn.action === 'side') v.lineup.find((l) => l.number === turn.map).team1_id = choice === '1' ? by : by === HOME.id ? AWAY.id : HOME.id
  v[by === HOME.id ? 'home_seconds' : 'away_seconds'] += Math.round(after * 60)
  v.position++
  v.turn_started_at = now()
  const next = STEPS[v.position - 1]
  if (next?.action === 'last') {
    const used = new Set(v.played.filter((p) => p.mode_id === next.mode_id && p.action === 'ban').map((p) => p.map_id))
    playVeto(LEGAL.find((l) => l.mode_id === next.mode_id && !used.has(l.map_id)).map)
  }
  if (v.position > STEPS.length) Object.assign(v, { status: 'done', completed_at: now(), step_ends_at: null, turn_started_at: null })
}
/** Plays the scripted veto up to (not including) turn `until`; no number = all of it. */
export function runVeto(until = 99) {
  if (!S.veto) startVeto()
  const mins = [3, 6, 11, 4, 9, 5, 14, 3, 7, 6, 12, 2, 8, 4, 10, 3]
  // 'last' takes no choice, so turn 15 is skipped in the script.
  for (const [i, c] of VETO_SCRIPT.entries()) {
    const position = i < 15 ? i : i + 1
    if (position >= until || S.veto.status === 'done') break
    if (position < S.veto.position) continue
    playVeto(c, mins[i])
  }
}

// ---- The match -------------------------------------------------------------------------------
const wins = (side) => S.maps.filter((m) => (side === 'home' ? m.h > m.a : m.a > m.h)).length
const matchRow = () => ({
  id: MATCH, season_id: id(100), division_id: id(202), week: 1, stage: 'regular', playoff_round: null, status: S.status, scheduled_at: S.at ?? PLAY_BY, default_at: PLAY_BY,
  time_tbd: !S.at, play_by: PLAY_BY, schedule_by: SCHEDULE_BY, time_set_by_staff: S.bystaff, best_of: 5, bracket_slot: null,
  home_series: S.maps.length ? wins('home') : null, away_series: S.maps.length ? wins('away') : null,
  winner_team_id: ['confirmed', 'forfeit'].includes(S.status) ? HOME.id : null, forfeit_team_id: S.status === 'forfeit' ? AWAY.id : null, double_forfeit: false, counted: true,
  broadcast_live: false, broadcast_url: null, broadcast_by: null, vod_url: null, confirmed_at: S.status === 'confirmed' ? now() : null, home: HOME, away: AWAY,
})

export const checkinPeople = () =>
  PEOPLE.map((p, i) => ({
    id: p.id, team_id: i < 4 ? HOME.id : AWAY.id, discord_username: p.discord_username, activision_id: p.activision_id, emergency: false,
    checked_in: S.in.has(i + 1), at: S.in.has(i + 1) ? now() : null, by_staff: false,
  }))
const checkinState = () => ({ open: S.t < Date.parse(S.at ?? 0), people: checkinPeople(), may_play: checkinPeople().filter((p) => p.checked_in).map((p) => ({ id: p.id, team_id: p.team_id })) })

/** availability_state(): on the hour, noon to 11 PM ET, from Tuesday, February 2. */
const FIRST = Date.parse('2027-02-02T12:00:00-05:00')
/** S.hours holds hours since Tuesday midnight ET: 69 = Thursday, 9 PM. */
const hourAt = (h) => new Date(Date.parse('2027-02-02T00:00:00-05:00') + h * HOUR).toISOString()
export function pollState() {
  const slots = []
  for (let day = 0; day < 6; day++)
    for (let h = 12; h <= 23; h++) {
      const at = new Date(FIRST + (day * 24 + h - 12) * HOUR)
      if (at.getTime() < S.t + 5 * HOUR || at.getTime() > Date.parse(PLAY_BY)) continue
      const count = (from) => [0, 1, 2, 3].filter((i) => (S.hours[from + i] ?? []).some((x) => hourAt(x) === at.toISOString())).length
      slots.push({ day: `2027-02-0${2 + day}`, at: at.toISOString(), home: count(1), away: count(5) })
    }
  const people = PEOPLE.map((p, i) => ({
    id: p.id, team_id: i < 4 ? HOME.id : AWAY.id, discord_username: p.discord_username, activision_id: p.activision_id,
    answered: Boolean(S.hours[i + 1]?.length), slots: (S.hours[i + 1] ?? []).map(hourAt),
  }))
  const answered = (t) => people.filter((p) => p.team_id === t && p.answered).length
  return { open: !S.at, slots, best: slots.filter((s) => s.home >= 4 && s.away >= 4).map((s) => s.at).slice(0, 3), players: { home: 4, away: 4 }, answered: { home: answered(HOME.id), away: answered(AWAY.id) }, people }
}

const isAway = () => mySide().id === AWAY.id
const missedCalls = new Set()
/** Calls the fake backend has no answer for: worth a look when a page seems empty. */
export const missed = missedCalls

const RPC = {
  crimson_tier_required: () => true,
  iridescent_exception_required: () => false,
  my_discord_presence: () => [{ in_server: true, checked_at: now() }],
  request_my_discord_sync: () => false,
  my_returning_team: () => null,
  my_imported_claims: () => ({ season_over: true, linked: null, claims: [] }),
  player_xp: () => [{ xp: 900, level: 4, level_xp: 150, level_needs: 350, sources: [] }],
  take_unlock_news: () => ({ level: null, previous_level: null, achievements: [] }),
  division_for_rank: () => DIVISIONS[1].id,
  // Match
  match_captain_team: () => (S.me === 1 || S.me === 5 ? mySide().id : null),
  match_mode_slots: () => MODE_ORDER,
  match_caster_stats: () => [],
  veto_touch: () => now(),
  match_availability_poll: () => (S.at ? null : pollState()),
  save_availability: (b) => {
    S.hours[S.me] = b.p_slots.map((s) => (Date.parse(s) - Date.parse(hourAt(0))) / HOUR)
    return null
  },
  match_propose_time: (b) => {
    S.proposals.unshift({ id: id(850), team_id: mySide().id, proposed_at: b.p_at, status: 'pending', created_at: now(), closed_reason: null })
    return id(850)
  },
  match_respond_time: (b) => {
    S.proposals[0].status = b.p_accept ? 'accepted' : 'declined'
    if (b.p_accept) S.at = S.proposals[0].proposed_at
    return null
  },
  match_checkin_state: () => (S.at ? checkinState() : null),
  player_check_in: (b) => {
    S.in[b.p_in ? 'add' : 'delete'](S.me)
    return { checked_in: b.p_in, count: checkinPeople().filter((p) => p.checked_in && p.team_id === mySide().id).length }
  },
  veto_act: (b) => {
    playVeto(b.p_choice, 2)
    return null
  },
  match_no_show: () => ({ may_report: S.reportable && !S.noShow, problem: null, report: S.noShow }),
  report_no_show: () => {
    S.noShow = { team_id: HOME.id, absent_team_id: AWAY.id, at: now(), overturned_at: null, overturn_reason: null, stands: true }
    S.status = 'forfeit'
    return null
  },
  my_match_report_status: () => ({ status: S.status, result_source: S.status === 'confirmed' ? 'double_entry' : null, home_reported_at: S.mine, away_reported_at: S.theirs, mismatches: S.mismatches }),
  submit_report: () => {
    S[isAway() ? 'theirs' : 'mine'] = now()
    S.status = 'awaiting_reports'
    return S.status
  },
  open_dispute: (b) => {
    S.dispute = { id: id(860), team_id: mySide().id, category: b.p_category, reason: b.p_description, status: 'open', resolution: null, created_at: now(), evidence: (b.p_evidence ?? []).map((e, i) => ({ id: id(870 + i), url: e.url ?? null, storage_path: e.path ?? null, note: e.note ?? null })), comments: [] }
    S.status = 'disputed'
    return S.dispute.id
  },
  // Create a team
  team_discord_presence: () => (myTeam()?.members ?? []).map((m) => ({ user_id: m.user_id, in_server: true })),
  invitable_players: (b) => PEOPLE.slice(1).filter((p) => p.discord_username.toLowerCase().includes(String(b.p_search).toLowerCase()) && !S.roster.some((n) => id(n) === p.id)),
  invite_player: (b) => {
    const n = PEOPLE.findIndex((p) => p.id === b.p_user_id) + 1
    S.invites.unshift(n)
    return id(400 + n)
  },
  team_open_spots: () => {
    const n = myTeam()?.members.length ?? 0
    return [{ open: 7 - n, starters_open: 4 - n, subs_open: 3 }]
  },
  my_team_application: () =>
    S.team?.status === 'pending'
      ? {
          team_id: S.team.id, team_name: S.team.name, tag: S.team.tag, season: 'Season 2', players_needed: Math.max(0, 4 - S.roster.length), status: S.app?.status ?? 'none', writer: 'Marrow', mine: !!S.app,
          questions: ['why', 'no_reply', 'conduct', 'division'], division: 'Genesis', submitted_at: S.app?.status === 'submitted' ? now() : null, review_note: null, answers: S.app?.answers ?? {}, quiz: S.app?.quiz ?? {}, signals: {},
          players: S.roster.map((n) => {
            const p = PEOPLE[n - 1]
            return { user_id: p.id, name: p.discord_username, avatar_url: p.avatar_url, role: 'starter', is_captain: n === 1, rank: p.cod_rank, confirmed_rank: null, needs_proof: n === 4, proof: n === 4 ? (S.app?.proof ?? null) : null }
          }),
        }
      : null,
  start_team_application: () => {
    S.app = { status: 'draft', answers: {}, quiz: {} }
    return null
  },
  save_team_application: (b) => {
    Object.assign(S.app, { answers: b.p_answers, quiz: b.p_quiz })
    return null
  },
  submit_team_application: () => {
    S.app.status = 'submitted'
    return null
  },
  save_rank_proof: (b) => {
    S.app.proof = { kind: b.p_kind, url: null, path: b.p_path }
    return null
  },
  // Find a team
  free_agent_board: () => {
    const others = [
      { n: 6, role: 'AR', availability: 'Weeknights after 9 PM ET', note: 'Calm comms, two seasons of tournaments.' },
      { n: 7, role: 'SMG', availability: 'Weekends any time', note: 'Entry player looking for a committed team.' },
      { n: 8, role: null, availability: null, note: null },
    ]
    const rows = [...(S.post ? [{ n: S.me, role: S.post.preferred_role, availability: S.post.availability, note: S.post.note }] : []), ...others]
    return rows.map(({ n, role, availability, note }) => {
      const p = PEOPLE[n - 1]
      return {
        id: p.id, discord_username: p.discord_username, avatar_url: p.avatar_url, activision_id: p.activision_id, platform: p.platform, preferred_role: role, availability, note,
        post_id: role ? id(840 + n) : null, posted_at: role ? now() : null, calling_card: p.calling_card, division_id: id(202), division_name: 'Genesis', total_count: rows.length,
      }
    })
  },
  recruit_board: () => [
    { post_id: id(830), team_id: HOME.id, team_name: HOME.name, team_tag: HOME.tag, logo_url: HOME.logo_url, team_status: 'pending', looking_for: 'starter', roles: ['Flex'], availability: 'Weeknights 8 to 11 PM ET', note: 'One starter short. Good comms wanted.', open: 4, starters_open: 1, subs_open: 3, updated_at: now(), division_name: 'Genesis', above_division: false },
    { post_id: id(831), team_id: AWAY.id, team_name: AWAY.name, team_tag: AWAY.tag, logo_url: AWAY.logo_url, team_status: 'approved', looking_for: 'sub', roles: [], availability: 'Sundays', note: null, open: 2, starters_open: 0, subs_open: 2, updated_at: now(), division_name: 'Genesis', above_division: false },
  ],
  recruit_interest: () => 'sent',
  respond_to_invite: () => {
    S.invited = false
    S.joined = true
    return null
  },
}

const myInvite = () => ({ id: id(820), role: 'starter', expires_at: later(7), team: { ...HOME, captain: { discord_username: 'Marrow' } } })

const TABLES = {
  player_progress: () => [{ user_id: id(S.me), level: S.fresh ? 1 : 4, xp: 900 }],
  seasons: () => [season()],
  divisions: () => DIVISIONS,
  staff_roles: () => [],
  matches: (q) => (S.season === 'signups' || (/confirmed|forfeit/.test(q.get('status') ?? '') && S.status !== 'confirmed') ? [] : [matchRow()]),
  game_modes: () => MODES,
  maps: (q) => (q.get('image_url') ? [] : MAPS),
  map_modes: () => LEGAL,
  map_vetoes: () => (S.veto ? [S.veto] : []),
  map_veto_steps: () => S.veto?.played ?? [],
  match_time_proposals: () => (S.at && !S.bystaff && !S.proposals.length ? [{ id: id(850), team_id: HOME.id, proposed_at: AGREED, status: 'accepted', created_at: '2027-02-02T23:05:00Z', closed_reason: null }] : S.proposals),
  match_maps: () => S.maps.map((m, i) => ({ id: id(900 + i), match_id: MATCH, map_number: i + 1, home_score: m.h, away_score: m.a, winner_team_id: m.h > m.a ? HOME.id : AWAY.id, mode: { name: MODES[MODE_ORDER[i] - 1].name }, map: { name: m.map, image_url: null } })),
  disputes: () => (S.dispute ? [S.dispute] : []),
  disputes_public: () => (S.dispute ? [S.dispute] : []),
  team_members: (q) => (q.get('user_id') && myTeam() ? [{ role: 'starter', team: myTeam() }] : []),
  free_agent_posts: () => (S.post ? [S.post] : []),
  profiles: (q) => {
    const want = q.get('id') ?? ''
    if (want.startsWith('in.')) return PEOPLE.filter((p) => want.includes(p.id))
    return [want === `eq.${id(S.me)}` || !want ? viewer() : (PEOPLE.find((p) => want.endsWith(p.id)) ?? viewer())]
  },
  team_invites: (q) => {
    if (q.get('team_id')) return S.invites.map((n) => ({ id: id(400 + n), role: null, expires_at: later(7), player: PEOPLE[n - 1] }))
    return S.invited ? [myInvite()] : []
  },
  teams: (q) => {
    if (S.season !== 'signups') return [HOME, AWAY].map(withSeason)
    return q.get('id') && myTeam() ? [myTeam()] : []
  },
}

const user = () => ({ id: id(S.me), aud: 'authenticated', role: 'authenticated', email: 'player@example.com', app_metadata: { provider: 'discord' }, user_metadata: { full_name: nameOf(S.me) }, created_at: '2027-01-02T00:00:00Z' })

async function answer(route) {
  const r = route.request()
  const url = new URL(r.url())
  const method = r.method()
  const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': '*' }
  const json = (v, status = 200) => route.fulfill({ status, headers: { ...cors, 'content-type': 'application/json', 'content-range': '0-0/0' }, body: JSON.stringify(v ?? null) })
  const png = (body) => route.fulfill({ status: 200, headers: { ...cors, 'content-type': 'image/png' }, body })
  if (method === 'OPTIONS') return route.fulfill({ status: 200, headers: cors })
  const one = (r.headers()['accept'] || '').includes('pgrst.object')
  const p = url.pathname
  const body = () => {
    try {
      return r.postDataJSON() ?? {}
    } catch {
      return {}
    }
  }
  const avatar = p.match(/^\/avatar\/(\d)\.png/)
  if (avatar) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 128 128"><rect width="128" height="128" fill="${COLORS[+avatar[1]]}"/><circle cx="64" cy="50" r="23" fill="#ece7de"/><path d="M18 128c0-32 20-46 46-46s46 14 46 46z" fill="#ece7de"/></svg>`
    return png(await sharp(Buffer.from(svg)).png().toBuffer())
  }
  if (p.startsWith('/auth/v1/user')) return json(user())
  if (p.startsWith('/auth/v1')) return json({})
  if (p.startsWith('/storage/v1/object/public/')) return png(fs.readFileSync(art(p.endsWith('logo2.png') ? 'logo2.png' : 'logo.png')))
  if (p.startsWith('/storage/v1/object/sign/') && method === 'POST')
    return json(body().paths.map((q) => ({ path: q, signedURL: `/object/shot/${/applications/.test(q) ? 'rank' : /map2/.test(q) ? 'board2' : 'board1'}.png`, error: null })))
  if (p.startsWith('/storage/v1/object/shot/')) return png(fs.readFileSync(art(p.split('/').pop())))
  if (p.startsWith('/storage/v1')) return json({ Key: p, path: p.split('/').slice(-2).join('/'), Id: id(900) })
  const fn = p.match(/^\/rest\/v1\/rpc\/(\w+)/)?.[1]
  if (fn) {
    if (RPC[fn]) return json(RPC[fn](method === 'GET' ? Object.fromEntries(url.searchParams) : body()))
    missedCalls.add(`rpc ${fn}`)
    return json(one ? null : [])
  }
  const table = p.match(/^\/rest\/v1\/(\w+)/)?.[1]
  const send = (rows) => (one ? (rows[0] ? json(rows[0]) : json({ code: 'PGRST116', details: 'The result contains 0 rows', message: 'x' }, 406)) : json(rows))
  if (method === 'PATCH' && table === 'profiles') {
    Object.assign(PEOPLE[S.me - 1], body())
    S.fresh = false
    return send([viewer()])
  }
  if (method === 'POST' && table === 'free_agent_posts') {
    S.post = { id: id(840 + S.me), ...body(), created_at: now(), updated_at: now() }
    return json([S.post], 201)
  }
  if (method === 'POST' && table === 'teams') {
    const b = body()
    S.team = { logo_url: null, banner_url: null, status: 'pending', forfeit_count: 0, co_captain_id: null, co_captain_2_id: null, review_note: null, division_id: b.requested_division_id, ...b, id: id(500) }
    S.roster = [1]
    return json({ id: id(500) }, 201)
  }
  if (method === 'PATCH' && table === 'teams') {
    Object.assign(S.team, body())
    return json([{ id: id(500) }])
  }
  if (TABLES[table]) return send(TABLES[table](url.searchParams))
  missedCalls.add(`table ${table}`)
  return send([])
}

/** The signed-in session as the site stores it. */
export function sessionScript() {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url')
  const exp = Math.floor(Date.parse('2027-06-01') / 1000)
  const token = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: id(S.me), role: 'authenticated', exp })}.c2ln`
  return JSON.stringify({ access_token: token, refresh_token: 'x', token_type: 'bearer', expires_in: 36000, expires_at: exp, user: user() })
}

function browserPath() {
  if (process.env.CHROME_PATH) return process.env.CHROME_PATH
  const root = path.join(process.env.LOCALAPPDATA ?? path.join(process.env.HOME ?? '', '.cache'), 'ms-playwright')
  const dir = fs.readdirSync(root).filter((d) => d.startsWith('chromium_headless_shell-')).sort().pop()
  if (!dir) throw new Error('No Chromium found. Run: npx playwright-core install chromium-headless-shell')
  const file = fs.readdirSync(path.join(root, dir), { recursive: true }).find((f) => /headless[-_]shell(\.exe)?$/i.test(f))
  return path.join(root, dir, file)
}

export async function open({ width = 1280, height = 608 } = {}) {
  const browser = await chromium.launch({ executablePath: browserPath() })
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2, timezoneId: 'America/New_York', locale: 'en-US', colorScheme: 'dark', serviceWorkers: 'block' })
  await ctx.route('**/*', (route) => {
    const u = new URL(route.request().url())
    if (u.protocol === 'data:' || u.protocol === 'blob:') return route.continue()
    if (u.origin === API) return answer(route)
    if (u.origin !== SITE) return route.abort()
    if (u.pathname === '/__discord') return route.fulfill({ contentType: 'text/html', body: '<!doctype html><body></body>' })
    let f = path.join(DIST, decodeURIComponent(u.pathname))
    if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) f = path.join(DIST, 'index.html')
    return route.fulfill({ path: f })
  })
  await ctx.routeWebSocket(/.*/, () => {})
  const page = await ctx.newPage()
  page.setDefaultTimeout(8000)
  page.on('pageerror', (e) => console.log('PAGE ERROR', e.message))
  return { browser, ctx, page }
}
