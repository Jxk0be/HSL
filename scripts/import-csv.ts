/**
 * Imports the old HSL site's season from its CSV export (step 11). See docs/IMPORT.md.
 *
 *   pnpm import:csv            # dry run: everything runs in the database, then rolls back
 *   pnpm import:csv --apply    # writes it
 *   pnpm import:csv --dir path # CSV folder (default: ./import, gitignored)
 *
 * Needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the root .env. The work happens in
 * public.import_apply() in one transaction; stable keys ("team:1", "player:42", "match:12"...)
 * and the payload checksum make a second run change nothing.
 */
import { createHash } from 'node:crypto'
import { existsSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

// ---------------------------------------------------------------------------------------------
// Settings (owner decisions, Dec 4, 2026)
// ---------------------------------------------------------------------------------------------
const SOURCE = 'Old HSL site (hellsentleague.netlify.app) CSV export, Dec 2026'
const SEASON = { key: 'season:1', name: 'Season 1', status: 'regular', starts_on: '2026-11-16', regular_weeks: 8, matches_per_week: 2 }
const DIVISION = { key: 'division:1', name: 'Premier' }
const MODE_NAMES: Record<string, string> = { Hardpoint: 'Hardpoint', Hijacked: 'Hijack', Hijack: 'Hijack', 'Search and Destroy': 'Search & Destroy', 'Search & Destroy': 'Search & Destroy' }
const SLOT_MODE: Record<number, string> = { 1: 'Hardpoint', 2: 'Hijack', 3: 'Search & Destroy' }
const MODE_POOL: Record<string, string[]> = {
  Hardpoint: ['Sentry', 'Lotus', 'Munition', 'Lithium', 'Rooftops', 'Reactor'],
  Hijack: ['Lotus', 'Lithium', 'Munition'],
  'Search & Destroy': ['Lotus', 'Coal', 'Munition', 'Reactor', 'Rooftops', 'Silkworm'],
}
/** Pairs that look like one person (old player ids). Flagged for an Admin to merge, not merged. */
const MAYBE_SAME: [number, number, string][] = [
  [85, 87, 'the old site says Snow is LickMyLoadoutFoo'],
  [40, 79, 'the old site says Rome is Rico'],
  [37, 73, 'similar names'],
  [69, 89, 'similar names'],
  [72, 75, 'similar names'],
]
/** Names the owner should look at before they show on the public leaderboard. */
const REVIEW_NAMES = [18]

// ---------------------------------------------------------------------------------------------
// Args and env
// ---------------------------------------------------------------------------------------------
const args = process.argv.slice(2)
const apply = args.includes('--apply')
const dirArg = args.indexOf('--dir')
const repoRoot = fileURLToPath(new URL('..', import.meta.url))
const dir = dirArg >= 0 && args[dirArg + 1] ? args[dirArg + 1]! : join(repoRoot, 'import')
const envPath = join(repoRoot, '.env')
if (existsSync(envPath)) process.loadEnvFile(envPath)
const url = process.env.SUPABASE_URL
const key = process.env.SUPABASE_SERVICE_ROLE_KEY
if (!url || !key) {
  console.error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the root .env (see .env.example).')
  process.exit(1)
}

// ---------------------------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------------------------
type Row = Record<string, string>

/** RFC 4180: quoted fields, doubled quotes, CRLF or LF. */
export function parseCsv(text: string): Row[] {
  const rows: string[][] = []
  let field = ''
  let row: string[] = []
  let quoted = false
  const src = text.replace(/^﻿/, '')
  for (let i = 0; i < src.length; i++) {
    const c = src[i]!
    if (quoted) {
      if (c === '"' && src[i + 1] === '"') { field += '"'; i++ }
      else if (c === '"') quoted = false
      else field += c
    } else if (c === '"') quoted = true
    else if (c === ',') { row.push(field); field = '' }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && src[i + 1] === '\n') i++
      row.push(field); field = ''
      if (row.some((f) => f !== '')) rows.push(row)
      row = []
    } else field += c
  }
  if (field !== '' || row.length) { row.push(field); rows.push(row) }
  const [head, ...body] = rows
  if (!head) return []
  return body.map((r) => Object.fromEntries(head.map((h, i) => [h, r[i] ?? ''])))
}

function read(name: string): Row[] {
  const path = join(dir, `${name}_rows.csv`)
  if (!existsSync(path)) {
    console.error(`Missing ${path}. Copy the CSV export into ${dir} first.`)
    process.exit(1)
  }
  return parseCsv(readFileSync(path, 'utf8'))
}

const teamsCsv = read('teams')
const playersCsv = read('players')
const matchesCsv = read('matches')
const mapsCsv = read('maps')
const forfeitsCsv = read('match_forfeits')
const statsCsv = read('player_map_stats')
const linksCsv = read('player_account_links')
const claimsCsv = read('player_claim_requests')
const faCsv = read('free_agent_profiles')
const profilesCsv = read('hsl_player_profiles')
const captainsCsv = read('team_captains')

// ---------------------------------------------------------------------------------------------
// Times: league weeks run Monday 12:00 AM to Sunday ET. November/December are EST (UTC-5).
// ---------------------------------------------------------------------------------------------
const HOUR = 3_600_000
const weekStart = (w: number) => Date.parse(`${SEASON.starts_on}T05:00:00Z`) + (w - 1) * 7 * 24 * HOUR // Monday 00:00 ET
const playBy = (w: number) => weekStart(w) + (6 * 24 + 19) * HOUR // Sunday 7:00 PM ET
const iso = (t: number) => new Date(t).toISOString()

// ---------------------------------------------------------------------------------------------
// Build the payload
// ---------------------------------------------------------------------------------------------
const warnings: string[] = []
const notes: string[] = []
const num = (s: string | undefined) => (s == null || s === '' ? null : Number(s))

// Matches, forfeits, maps
const forfeitByMatch = new Map(forfeitsCsv.map((f) => [f.match_id!, f.outcome!]))
const mapsByMatch = new Map<string, Row[]>()
for (const m of mapsCsv) mapsByMatch.set(m.match_id!, [...(mapsByMatch.get(m.match_id!) ?? []), m])

const teamHasMatches = new Set(matchesCsv.flatMap((m) => [m.team_a!, m.team_b!]))
const teamHasPlayers = new Set(playersCsv.map((p) => p.team_id).filter(Boolean))
const activeTeams = new Set(teamsCsv.filter((t) => t.active === 'true').map((t) => t.id!))

const forfeitCount = new Map<string, number>()
const bump = (t: string) => forfeitCount.set(t, (forfeitCount.get(t) ?? 0) + 1)

// Spread match times: never two matches of one team within 2 hours.
const teamTimes = new Map<string, number[]>()
function placeTime(w: number, created: number, a: string, b: string) {
  const lo = weekStart(w) + 18 * HOUR // Monday 6:00 PM ET
  const hi = playBy(w) - HOUR // Sunday 6:00 PM ET
  let t = Math.min(Math.max(created - HOUR, lo), hi)
  t = Math.round(t / (15 * 60_000)) * 15 * 60_000
  const clash = (x: number) => [a, b].some((team) => (teamTimes.get(team) ?? []).some((y) => Math.abs(y - x) < 2 * HOUR))
  while (clash(t) && t > lo) t -= 2 * HOUR
  while (clash(t)) t += 2 * HOUR
  for (const team of [a, b]) teamTimes.set(team, [...(teamTimes.get(team) ?? []), t])
  return t
}

const matches = matchesCsv
  .slice()
  .sort((x, y) => Number(x.week) - Number(y.week) || Date.parse(x.created_at!) - Date.parse(y.created_at!))
  .map((m) => {
    const week = Number(m.week)
    const at = placeTime(week, Date.parse(m.created_at!.replace(' ', 'T').replace(/\+00$/, 'Z')), m.team_a!, m.team_b!)
    const outcome = forfeitByMatch.get(m.id!)
    const maps = (mapsByMatch.get(m.id!) ?? [])
      .sort((x, y) => Number(x.map_number) - Number(y.map_number))
      .map((mp) => {
        const mode = MODE_NAMES[mp.mode!]
        if (!mode) throw new Error(`Match ${m.id} map ${mp.map_number}: unknown mode "${mp.mode}"`)
        const n = Number(mp.map_number)
        if (SLOT_MODE[n] && SLOT_MODE[n] !== mode) warnings.push(`Match ${m.id}: map ${n} was ${mode} (the fixed order says ${SLOT_MODE[n]}); imported as played.`)
        if (!MODE_POOL[mode]?.includes(mp.map_name!)) warnings.push(`Match ${m.id}: ${mode} on ${mp.map_name} isn't in today's ${mode} pool; imported as played.`)
        return { number: n, mode, map: mp.map_name!, home_score: Number(mp.score_a), away_score: Number(mp.score_b) }
      })
    let forfeit: 'home' | 'away' | 'both' | null = null
    if (outcome) {
      forfeit = outcome === 'double' ? 'both' : outcome === 'team_a' ? 'away' : 'home'
      if (forfeit !== 'away') bump(m.team_a!)
      if (forfeit !== 'home') bump(m.team_b!)
      if (maps.length) warnings.push(`Match ${m.id} is a forfeit but has maps; the maps are skipped.`)
    }
    const homeWins = maps.filter((x) => x.home_score > x.away_score).length
    const awayWins = maps.filter((x) => x.away_score > x.home_score).length
    if (!forfeit && (Math.max(homeWins, awayWins) !== 2 || homeWins === awayWins))
      warnings.push(`Match ${m.id}: maps add up to ${homeWins}–${awayWins}, not a finished best-of-3.`)
    return {
      key: `match:${m.id}`,
      oldId: m.id!,
      week,
      home_key: `team:${m.team_a}`,
      away_key: `team:${m.team_b}`,
      scheduled_at: iso(at),
      play_by: iso(playBy(week)),
      confirmed_at: iso(at + HOUR),
      forfeit,
      home_series: forfeit ? null : homeWins,
      away_series: forfeit ? null : awayWins,
      maps: forfeit ? [] : maps,
    }
  })

// Teams (Barons Celadon never played and has nobody: skipped)
const teams = teamsCsv
  .filter((t) => activeTeams.has(t.id!) || teamHasMatches.has(t.id!) || teamHasPlayers.has(t.id!))
  .map((t) => ({
    key: `team:${t.id}`,
    name: t.name!.trim(),
    tag: t.short_name!.trim(),
    status: activeTeams.has(t.id!) ? 'approved' : 'removed',
    forfeit_count: forfeitCount.get(t.id!) ?? 0,
  }))
const skippedTeams = teamsCsv.filter((t) => !teams.some((x) => x.key === `team:${t.id}`)).map((t) => t.name)

// Players: identity from account links, claim requests and profiles
const playerOfUser = new Map(linksCsv.map((l) => [l.user_id!, l.player_id!]))
const activision = new Map<string, string>()
for (const c of claimsCsv) if (c.activision_id && c.status !== 'rejected') activision.set(c.player_id!, c.activision_id.replace(/\s+#/, '#').trim())
for (const f of faCsv) {
  const pid = playerOfUser.get(f.user_id!)
  if (pid && f.activision_id && !activision.has(pid)) activision.set(pid, f.activision_id.trim())
}
const discord = new Map<string, string>()
for (const p of profilesCsv) {
  const pid = playerOfUser.get(p.user_id!)
  if (pid && /^\d{5,25}$/.test(p.discord_user_id ?? '')) discord.set(pid, p.discord_user_id!)
}
const captainOf = new Map<string, string>() // player id → team id
for (const c of captainsCsv) {
  const pid = playerOfUser.get(c.user_id!)
  if (pid) captainOf.set(pid, c.team_id!)
}

const playerNotes = new Map<string, string[]>()
const addNote = (id: number | string, text: string) => playerNotes.set(String(id), [...(playerNotes.get(String(id)) ?? []), text])
const nameOf = (id: number | string) => playersCsv.find((p) => p.id === String(id))?.name ?? `#${id}`
for (const [a, b, why] of MAYBE_SAME) {
  addNote(a, `Maybe the same person as ${nameOf(b)} (${why})`)
  addNote(b, `Maybe the same person as ${nameOf(a)} (${why})`)
}
for (const id of REVIEW_NAMES) addNote(id, 'Name needs a look before it shows publicly')

const players = playersCsv.map((p) => {
  const rostered = p.player_status === 'active' && p.roster_role !== 'inactive' && !!p.team_id && activeTeams.has(p.team_id)
  const captainTeam = captainOf.get(p.id!)
  return {
    key: `player:${p.id}`,
    name: p.name!.trim(),
    activision_id: activision.get(p.id!) ?? null,
    discord_id: discord.get(p.id!) ?? null,
    team_key: rostered ? `team:${p.team_id}` : null,
    role: rostered ? (p.roster_role === 'starter' ? 'starter' : 'sub') : null,
    captain: rostered && captainTeam === p.team_id,
    note: playerNotes.get(p.id!)?.join(' · ') ?? null,
  }
})

// Roster sanity: max 4 starters / 3 subs / 7 players
for (const t of teams.filter((x) => x.status === 'approved')) {
  const r = players.filter((p) => p.team_key === t.key)
  const s = r.filter((p) => p.role === 'starter').length
  const u = r.length - s
  if (s > 4 || u > 3) warnings.push(`${t.name} has ${s} starters and ${u} subs (max 4 and 3).`)
  if (!r.some((p) => p.captain)) notes.push(`${t.name}: no captain in the export; an Admin picks one once a player signs in.`)
}

// Stats: drop 0/0 lines (no data on the old site)
const mapById = new Map(mapsCsv.map((m) => [m.id!, m]))
const matchById = new Map(matches.map((m) => [m.oldId, m]))
let zeroRows = 0
const stats = statsCsv.flatMap((s) => {
  const kills = Number(s.kills)
  const deaths = Number(s.deaths)
  if (kills === 0 && deaths === 0) { zeroRows++; return [] }
  const mp = mapById.get(s.map_id!)
  const match = mp ? matchById.get(mp.match_id!) : undefined
  if (!mp || !match) { warnings.push(`Stat ${s.id}: unknown map ${s.map_id}; skipped.`); return [] }
  const teamKey = `team:${s.team_id_at_match}`
  if (teamKey !== match.home_key && teamKey !== match.away_key) {
    warnings.push(`Stat ${s.id}: team ${s.team_id_at_match} didn't play match ${match.oldId}; skipped.`)
    return []
  }
  return [{ key: `stat:${s.id}`, match_key: match.key, map_number: Number(mp.map_number), team_key: teamKey, player_key: `player:${s.player_id}`, kills, deaths }]
})

const body = {
  source: SOURCE,
  season: SEASON,
  division: DIVISION,
  teams,
  players,
  matches: matches.map(({ oldId: _oldId, ...m }) => m),
  stats,
}
const checksum = createHash('sha256').update(JSON.stringify(body)).digest('hex')
const payload = { ...body, checksum }

// ---------------------------------------------------------------------------------------------
// Report and send
// ---------------------------------------------------------------------------------------------
const rostered = players.filter((p) => p.team_key)
console.log(`\nHSL CSV import: ${apply ? 'APPLY' : 'dry run'} (${dir})`)
console.log(`  Season:   ${SEASON.name}, ${SEASON.status}, week 1 = Mon ${SEASON.starts_on}; division ${DIVISION.name}`)
console.log(`  Teams:    ${teams.length} (${teams.filter((t) => t.status === 'approved').length} approved, ${teams.filter((t) => t.status === 'removed').length} removed)${skippedTeams.length ? `; skipped ${skippedTeams.join(', ')} (no matches, no players)` : ''}`)
console.log(`  Players:  ${players.length} (${rostered.length} rostered, ${players.filter((p) => p.discord_id).length} with a Discord id, ${players.filter((p) => p.activision_id).length} with an Activision ID, ${players.filter((p) => p.captain).length} captains)`)
console.log(`  Matches:  ${matches.length} (${matches.filter((m) => !m.forfeit).length} played, ${matches.filter((m) => m.forfeit && m.forfeit !== 'both').length} forfeits, ${matches.filter((m) => m.forfeit === 'both').length} double), ${matches.reduce((n, m) => n + m.maps.length, 0)} maps`)
console.log(`  Stats:    ${stats.length} lines (${zeroRows} lines with 0 kills and 0 deaths dropped)`)
console.log(`  Forfeits: ${teams.filter((t) => t.forfeit_count).map((t) => `${t.tag} ${t.forfeit_count}`).join(', ') || 'none'}`)
console.log(`  Checksum: ${checksum.slice(0, 16)}…`)
if (warnings.length) console.log(`\nWarnings (${warnings.length}):\n${warnings.map((w) => `  - ${w}`).join('\n')}`)
if (notes.length) console.log(`\nAfter the import:\n${notes.map((w) => `  - ${w}`).join('\n')}`)
const flagged = players.filter((p) => p.note)
if (flagged.length) console.log(`\nFlagged players:\n${flagged.map((p) => `  - ${p.name}: ${p.note}`).join('\n')}`)

const res = await fetch(`${url}/rest/v1/rpc/import_apply`, {
  method: 'POST',
  headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
  body: JSON.stringify({ p_payload: payload, p_apply: apply }),
})
const text = await res.text()
if (!res.ok) {
  console.error(`\nThe database refused the import (${res.status}):\n${text}`)
  process.exitCode = 1
} else {
  const result = JSON.parse(text) as Record<string, unknown>
  console.log(`\nDatabase: ${JSON.stringify(result, null, 2)}`)
  if (!apply && result.status === 'dry_run') console.log('\nNothing was written. Run with --apply to import.')
}
