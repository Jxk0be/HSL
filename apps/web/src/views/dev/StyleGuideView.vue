<script setup lang="ts">
import LoaderCartoon from '@/components/ui/LoaderCartoon.vue'
import { ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import BrandLogo from '@/components/brand/BrandLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import RarityTag from '@/components/cards/RarityTag.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiTable from '@/components/ui/UiTable.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import ScoreChip from '@/components/ui/ScoreChip.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiStepper from '@/components/ui/UiStepper.vue'
import UiStatTile from '@/components/ui/UiStatTile.vue'
import UiPodium from '@/components/ui/UiPodium.vue'
import ChampionCard from '@/components/stats/ChampionCard.vue'
import LeaderboardTable from '@/components/stats/LeaderboardTable.vue'
import PodiumPlayer from '@/components/stats/PodiumPlayer.vue'
import { formatKd, rankMap, statOf, type LeaderboardRow } from '@/lib/leaderboard'
import UiDateTimePicker from '@/components/ui/UiDateTimePicker.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiPagination from '@/components/ui/UiPagination.vue'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import type { TableSort } from '@/components/ui/types'
import NoShowCard from '@/components/match/NoShowCard.vue'
import PlayerCheckInCard from '@/components/match/PlayerCheckInCard.vue'
import type { CheckinState } from '@/lib/checkin'
import type { NoShowState } from '@/lib/noShow'
import AvailabilityGrid from '@/components/match/AvailabilityGrid.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import { withAnswer, type Poll } from '@/lib/availability'
import VetoBoard from '@/components/match/veto/VetoBoard.vue'
import { toVeto } from '@/lib/veto'
import BanNotice from '@/components/team/BanNotice.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import type { TeamBan } from '@/lib/teamBans'
import MapCallingCard from '@/components/maps/MapCallingCard.vue'
import StandingsTable from '@/components/stats/StandingsTable.vue'
import PlayoffBracket from '@/components/stats/PlayoffBracket.vue'
import RosterList from '@/components/team/RosterList.vue'
import type { RosterPlayer } from '@/lib/teams'
import FlyerField from '@/components/team/FlyerField.vue'
import TeamIdentityForm from '@/components/team/TeamIdentityForm.vue'
import RecruitFlyer from '@/components/team/RecruitFlyer.vue'
import TeamCard from '@/components/team/TeamCard.vue'
import TeamApplicationCard from '@/components/team/TeamApplicationCard.vue'
import TeamApplicationPanel from '@/components/admin/TeamApplicationPanel.vue'
import BlockedPlayers from '@/components/team/BlockedPlayers.vue'
import TeamPaymentCard from '@/components/team/TeamPaymentCard.vue'
import TeamPaymentStatus from '@/components/admin/TeamPaymentStatus.vue'
import type { ApplicationReview, MyApplication } from '@/lib/teamApplication'
import CallingCard from '@/components/cards/CallingCard.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import PlayerRankStrip from '@/components/players/PlayerRankStrip.vue'
import AchievementCard from '@/components/achievements/AchievementCard.vue'
import AchievementMedal from '@/components/achievements/AchievementMedal.vue'
import AchievementShowcase from '@/components/achievements/AchievementShowcase.vue'
import TrophyCase from '@/components/trophies/TrophyCase.vue'
import type { SeasonTrophy } from '@/lib/trophies'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import DashboardHero from '@/components/dashboard/DashboardHero.vue'
import { ACHIEVEMENT_ICONS } from '@/config/achievementIcons'
import { RARITIES, type Achievement, type LevelInfo } from '@/lib/achievements'
import sgEmblem from '@/assets/brand/emblem-192.webp'
import type { EightsCard } from '@/lib/eightsTiers'
import EightsLobby from '@/components/eights/EightsLobby.vue'
import EightsMatchCard from '@/components/eights/EightsMatchCard.vue'
import type { EightsMatch, QueuedPlayer } from '@/composables/useEights'
import CasterNameplate from '@/components/caster/CasterNameplate.vue'
import CasterStatSide from '@/components/caster/CasterStatSide.vue'
import ScoreboardReadPanel from '@/components/caster/ScoreboardReadPanel.vue'
import DeskMatchCard from '@/components/admin/scheduling/DeskMatchCard.vue'
import ForfeitDrawer from '@/components/admin/scheduling/ForfeitDrawer.vue'
import DeskTimeModal from '@/components/admin/scheduling/DeskTimeModal.vue'
import CrimsonTierModal from '@/components/profile/CrimsonTierModal.vue'
import type { DeskRow } from '@/lib/schedulingDesk'
import { addDays, isoDate, mondayOf, zonedToUtc } from '@/lib/time'
import type { StatPlayerOption } from '@/composables/useCaster'
import type { StatLine } from '@/lib/casterStats'
import { callingCards } from '@/config/callingCards'
import sgCardLarge from '@/assets/maps/reactor.webp'
import sgCardSmall from '@/assets/maps/reactor-sm.webp'
import type { MatchCardData } from '@/composables/useMatches'
import type { Champion, StandingRow } from '@/composables/useStats'
import type { BracketMatchIn } from '@/lib/bracket'
import type { TeamSummary } from '@/composables/useTeams'
import { useToast } from '@/composables/useToast'

const toast = useToast()
const modalOpen = ref(false)
function sendInvite() {
  modalOpen.value = false
  toast.success('Invite sent.')
}
const tab = ref<'standings' | 'kd' | 'score'>('standings')
const sgFlyer = ref<File | null>()
const sgRoster: RosterPlayer[] = [
  { name: 'huetty', activisionId: 'donk#9426987', role: 'sub' as const, isCaptain: true, isCoCaptain: false, callingCard: 'the-order' },
  { name: 'A long player name', activisionId: 'LongPlayerName#5165656', role: 'starter' as const, isCaptain: false, isCoCaptain: true, callingCard: null },
  { name: 'Oliphant', activisionId: 'Oliphant#4316867', role: 'starter' as const, isCaptain: false, isCoCaptain: false, callingCard: null },
].map((p, i) => ({ ...p, memberId: `m${i}`, userId: `u${i}`, joinedAt: '2026-12-20T00:00:00Z', avatarUrl: null, platform: 'pc' as const }))
const sgIdentity = { name: 'Seraphim', tag: 'SRPH', logoUrl: null, description: null, roleColor: '#4d9dff' }
const pill = ref<'all' | 'recruiting' | 'premier'>('all')
const steps = [
  { key: 'signups', label: 'Signups' },
  { key: 'pre', label: 'Preseason' },
  { key: 'w1', label: 'Week 1' },
  { key: 'w2', label: 'Week 2' },
  { key: 'w3', label: 'Week 3' },
  { key: 'playoffs', label: 'Playoffs' },
]
const sgBoard: LeaderboardRow[] = ['Viper#1234567', 'Nyx#7654321', 'Grit#1111111', 'Moth#2222222'].map((name, i) => ({
  player_key: `lb${i}`, user_id: i === 3 ? null : `lb${i}`, name, avatar_url: null, team_id: 't', team_name: ['Seraphs', 'Ashborn', 'Gatekeepers', 'Seraphs'][i]!,
  team_tag: ['SRPH', 'ASH', 'GATE', 'SRPH'][i]!, team_logo_url: null, maps_played: 12 - i, kills: 310 - i * 31, deaths: 218 + i * 4, kd: 1.42 - i * 0.14,
  map_wins: 9 - i, win_pct: 75 - i * 8.4, incomplete: i === 3, incomplete_reason: i === 3 ? 'One map is being checked' : null, calling_card: ['contour', null, 'zeroed-in', null][i],
}))
const sgBoardSort = ref<TableSort>({ key: 'kd', dir: 'desc' })
const sgTrophies: SeasonTrophy[] = ['Season 2 Ascension', 'Season 1'].map((name, i) => ({
  key: name, seasonId: 's', seasonName: `Season ${2 - i}`, title: `${name} champion`, team: { id: 't', name: 'Seraphs', tag: 'SRPH', logoUrl: null },
  final: { opponent: 'Ashborn', score: '4–2', at: new Date(Date.now() - (i * 120 + 1) * 86400_000).toISOString() },
}))
const sgChampion: Champion = {
  season_id: 's', season_name: 'Season 1', division_name: 'Premier', team_id: 't', team_name: 'Seraphs', team_tag: 'SRPH', logo_url: '',
  champion_series: 4, opponent_series: 2, opponent_name: 'Ashborn', opponent_tag: 'ASH', final_at: new Date(Date.now() - 86400_000).toISOString(), starters: ['Viper#1234567', 'Nyx#7654321', 'Grit#1111111', 'Moth#2222222'],
}
const platform = ref<'playstation' | 'xbox' | 'pc' | ''>('')
const search = ref('')
const activision = ref('')
const sort = ref<TableSort | null>({ key: 'wins', dir: 'desc' })
const countdownTo = new Date(Date.now() + 2 * 86400_000 + 5 * 3600_000).toISOString()

const columns = [
  { key: 'rank', label: '#', numeric: true },
  { key: 'team', label: 'Team', sortable: true },
  { key: 'wins', label: 'W', sortable: true, numeric: true },
  { key: 'losses', label: 'L', sortable: true, numeric: true },
  { key: 'mapDiff', label: 'Map +/-', sortable: true, numeric: true, hideOnMobile: true },
  { key: 'last', label: 'Last', hideOnMobile: true },
] as const
const rows = [
  { rank: 1, team: 'Seraphim', tag: 'SRPH', wins: 6, losses: 1, mapDiff: 11, last: { s: 2, o: 1 } },
  { rank: 2, team: 'Halo Theory', tag: 'HALO', wins: 5, losses: 2, mapDiff: 6, last: { s: 1, o: 3 } },
  { rank: 3, team: 'Gatekeepers', tag: 'GATE', wins: 4, losses: 3, mapDiff: 2, last: { s: 2, o: 0 } },
  { rank: 4, team: 'Nimbus', tag: 'NMB', wins: 1, losses: 6, mapDiff: -9, last: { s: 0, o: 3 } },
]

const agree = ref(true)
const sgPicked = ref<Date | null>(null)
const sgPickMin = new Date(Date.now() + 3_600_000)
const sgPickMax = new Date(Date.now() + 9 * 86_400_000)
const page = ref(0)

const swatches = [
  ['bg · ink', 'bg-bg', '#0A0A0B'],
  ['surface', 'bg-surface', '#121214'],
  ['surface-2', 'bg-surface-2', '#19191C'],
  ['surface-3', 'bg-surface-3', '#222226'],
  ['line', 'bg-line', '#2A2A2F'],
  ['line-strong', 'bg-line-strong', '#3A3A40'],
  ['text · bone', 'bg-text', '#ECE7DE'],
  ['muted · ash', 'bg-muted', '#A29D95'],
  ['faint', 'bg-faint', '#8D8983'],
  ['accent · gold', 'bg-accent', '#D5A945'],
  ['win', 'bg-win', '#6FCF97'],
  ['loss', 'bg-loss', '#F08A6C'],
] as const
/** Contrast of each text token on each surface (also in main.css). */
const contrast = [
  ['text', 'text-text', ['16.07', '15.19', '14.24', '12.87']],
  ['muted', 'text-muted', ['7.34', '6.94', '6.51', '5.88']],
  ['faint', 'text-faint', ['5.69', '5.38', '5.04', '4.56']],
  ['accent', 'text-accent', ['9.04', '8.54', '8.01', '7.24']],
  ['win', 'text-win', ['10.41', '9.84', '9.23', '8.34']],
  ['loss', 'text-loss', ['8.06', '7.62', '7.15', '6.46']],
] as const
const surfaces = [
  ['bg', 'bg-bg'],
  ['surface', 'bg-surface'],
  ['surface-2', 'bg-surface-2'],
  ['surface-3', 'bg-surface-3'],
] as const
// Sample league data for the "League components" section (dev only; the real pages read Supabase).
const sgStatRoster: StatPlayerOption[] = ['Kairo', 'Vex', 'Moth', 'Ashen'].map((name, i) => ({
  key: `10000000000000000${i}`, name, userId: null, teamId: 't1', sub: i === 3, emergencySub: false, registered: true, inServer: true, banned: false,
}))
const sgStatLines = ref<StatLine[]>([
  { key: '100000000000000000', name: 'Kairo', kills: 31, deaths: 22 },
  { key: '100000000000000001', name: 'Vex', kills: 24, deaths: 25 },
  { key: '', name: '', kills: null, deaths: null },
  { key: '', name: '', kills: null, deaths: null },
])
// Team application: My Team's card in three states, and what Staff read on Team approvals.
const sgApplication = (p: Partial<MyApplication>): MyApplication => ({
  team_id: 't1', team_name: 'Night Owls', tag: 'OWL', season: 'Season 2', players_needed: 0, status: 'none', writer: null, mine: false,
  questions: [], division: null, submitted_at: null, review_note: null, answers: {}, quiz: {}, signals: {}, players: [], ...p,
})
const sgApplications = [sgApplication({}), sgApplication({ status: 'draft', writer: 'Kairo' }), sgApplication({ status: 'submitted', mine: true })]
const sgReview: ApplicationReview = {
  team_id: 't1', status: 'submitted', recused: false, writer: 'Kairo', writer_role: 'manager', submitted_at: new Date().toISOString(), quiz_score: 2,
  signals: { seconds: 1260, pastes: 2, bursts: 1, burst_chars: 310 },
  answers: {
    why: 'We have scrimmed together since last year and want real matches with a schedule. I do the planning so the other four can play.',
    no_reply: 'Message their co-captain, propose a time with /schedule so it is on record, then ask Staff on Sunday morning.',
  },
  players: [
    { user_id: 'a', name: 'Vex#7654321', avatar_url: null, role: 'starter', is_captain: true, rank: 'diamond', confirmed_rank: 'platinum', needs_proof: true, proof: { kind: 'cmg', url: 'https://example.com/profile/vex', path: 'sample' } },
    { user_id: 'b', name: 'Moth#1112223', avatar_url: null, role: 'sub', is_captain: false, rank: 'gold', confirmed_rank: null, needs_proof: true, proof: null },
    { user_id: 'c', name: 'Rook#3334445', avatar_url: null, role: 'former', is_captain: false, rank: 'gold', confirmed_rank: 'gold', needs_proof: true, former: true, proof: { kind: 'current_cod', url: null, path: 'sample' } },
  ],
}
// Uploaded calling card sample (bundled map art stands in for a 1920×512 + 960×256 upload).
const sgCardImage = { src: sgCardLarge, small: sgCardSmall }
const sgBackdropShapes = [
  { label: 'list row (still)', cls: 'flex h-11 max-w-80 items-center px-3', still: true },
  { label: 'profile card', cls: 'flex h-20 items-center p-3', still: false },
  { label: 'podium entry', cls: 'flex h-44 items-end p-5 sm:max-w-80', still: false },
  { label: 'hero', cls: 'flex min-h-72 items-end p-6', still: false },
]
// The player header's bottom strip: a normal rank, Iridescent, and no 8s games yet.
const sgEightsCard: EightsCard = { played: 12, wins: 7, losses: 5, win_pct: 58.3, rating: 1142, place: 5, iridescent_place: 4 }
const sgQueue = ref<QueuedPlayer[]>(['Kairo', 'Vex', 'averyverylongdisplayname_moth', 'Ashen', 'Rook'].map((name, i) => ({ user_id: `q${i}`, name, joined_at: '' })))
const sgEightsSoon = new Date(Date.now() + 25_000).toISOString()
const sgPool = ['Kairo', 'Vex', 'Moth', 'Ashen', 'Rook', 'Nyx', 'Grit', 'Viper'].map((name, i) => ({ name, rating: 1120 - i * 21 }))
const sgBo3 = [['Hardpoint', 'Sentry'], ['Search & Destroy', 'Rooftops'], ['Hijack', 'Lithium']].map(([mode, map], i) => ({ number: i + 1, mode: mode!, map: map! }))
const sgEights: EightsMatch[] = [
  { id: 'e1', number: 41, status: 'voting', vote_stage: 'format', vote_ends_at: sgEightsSoon, mode: null, map: null, pool: sgPool, team_a: [], team_b: [] },
  { id: 'e2', number: 40, status: 'drafting', best_of: 3, team_method: 'captains', mode: null, map: null, maps: sgBo3, picking: 'b', pick_ends_at: sgEightsSoon, captain_a: 'Kairo', captain_b: 'Vex', pool: sgPool.slice(3), team_a: ['Kairo', 'Moth'], team_b: ['Vex'] },
  { id: 'e3', number: 39, status: 'live', best_of: 1, team_method: 'balanced', mode: 'Hardpoint', map: 'Lotus', rating_a: 1041, rating_b: 1043, team_a: ['Kairo', 'Ashen', 'Rook', 'Viper'], team_b: ['Vex', 'Moth', 'Nyx', 'Grit'] },
]
const sgLevel: LevelInfo = { level: 12, xp: 5390, into: 240, needs: 750 }
const sgTopLevel: LevelInfo = { level: 50, xp: 70000, into: 1400, needs: null }
// Every rarity unlocked and locked; the last pair uses an uploaded image instead of the drawn medal.
const sgAchievements: Achievement[] = [...RARITIES, 'rare' as const].flatMap((rarity, i) =>
  [true, false].map((unlocked) => ({
    id: `${i}-${unlocked}`,
    name: ['Centurion', 'Hill Holder', 'Grand Theft', 'Champion', 'Uploaded image'][i]!,
    description: ['100 league kills', '30 kills in one Hardpoint map', '50 kills in one Hijack map', 'Win an HSL season', 'Art from the Control center'][i]!,
    metric: i === 4 ? 'manual' : 'kills',
    target: 40,
    rarity,
    icon: ['crosshair', 'mountain', 'key', 'crown', 'medal'][i]!,
    imageUrl: i === 4 ? sgEmblem : null,
    active: i !== 1,
    sortOrder: i,
    xp: [100, 250, 500, 1000, 250][i]!,
    progress: unlocked ? 40 : 31,
    unlockedAt: unlocked ? `2026-12-0${i + 1}T12:00:00Z` : null,
    pinned: null,
  })),
)
const sgRankStrips: { card: EightsCard | null; calling: string | null }[] = [
  { card: sgEightsCard, calling: callingCards[0]?.id ?? null },
  { card: { played: 41, wins: 29, losses: 12, win_pct: 70.7, rating: 1310, place: 1, iridescent_place: 1 }, calling: callingCards[1]?.id ?? null },
  { card: null, calling: null },
]
const sgTeams = [
  { id: 't1', name: 'Seraphs', tag: 'SRPH', logoUrl: null },
  { id: 't2', name: 'Gatekeepers', tag: 'GATE', logoUrl: null },
  { id: 't3', name: 'Ashborn', tag: 'ASH', logoUrl: null },
  { id: 't4', name: 'Cinder Kings', tag: 'CNDR', logoUrl: null },
] as const
const sgSoon = new Date(Date.now() + 26 * 3600_000).toISOString()
const sgPast = new Date(Date.now() - 50 * 3600_000).toISOString()
function sgMatch(id: string, over: Partial<MatchCardData>): MatchCardData {
  return {
    id, seasonId: 's', divisionId: null, week: 3, stage: 'regular', playoffRound: null, status: 'scheduled',
    scheduledAt: sgSoon, defaultAt: sgSoon, timeTbd: false, playBy: null,
    home: { ...sgTeams[0] }, away: { ...sgTeams[1] }, homeSeries: null, awaySeries: null, winnerTeamId: null,
    forfeitTeamId: null, doubleForfeit: false, counted: true, broadcastLive: false, broadcastUrl: null, broadcastBy: null, vodUrl: null, confirmedAt: null,
    bestOf: 3, bracketSlot: null,
    ...over,
  }
}
// Availability poll: you and your team answered, the other team is one player short of a third time.
const sgPollSlots = ['2027-01-12', '2027-01-13', '2027-01-14'].flatMap((day, d) =>
  Array.from({ length: 12 }, (_, h) => ({ day, at: new Date(Date.UTC(2027, 0, 12 + d, 17 + h)).toISOString(), home: h > 6 && h < 10 ? 5 : 1, away: h > 7 && h < 10 ? 4 : 0 })),
)
const sgPoll = ref<Poll>({
  open: true,
  slots: sgPollSlots,
  best: [sgPollSlots[8]!, sgPollSlots[9]!],
  players: { home: 6, away: 5 },
  answered: { home: 5, away: 4 },
  people: [
    { id: 'me', teamId: 'h', name: 'cowboy27', answered: true, slots: sgPollSlots.slice(7, 10).map((s) => s.at) },
    { id: 'p2', teamId: 'a', name: 'Rook', answered: true, slots: sgPollSlots.slice(8, 10).map((s) => s.at) },
    { id: 'p3', teamId: 'a', name: 'Vandal', answered: false, slots: [] },
  ],
})

// Player check-in: open and waiting for you, then closed as Staff see it.
const sgCheckinPeople = [
  ['p1', 'h', 'Rook'], ['p2', 'h', 'Vandal'], ['p3', 'h', 'xX_LongestNameInTheLeague_Xx'], ['me', 'h', 'cowboy27', false],
  ['a1', 'a', 'Mako'], ['a2', 'a', 'Drift'], ['a3', 'a', 'Sable'], ['a4', 'a', 'Pike'], ['a5', 'a', 'Onyx', false],
].map(([id, teamId, name, isIn = true]) => ({ id, teamId, name, emergency: id === 'a4', checkedIn: isIn, byStaff: id === 'a3' })) as CheckinState['people']
const sgCheckin = ref<CheckinState>({ open: true, people: sgCheckinPeople, mayPlay: new Set() })
const sgSetCheckin = (isIn: boolean) => (sgCheckin.value = { ...sgCheckin.value, people: sgCheckin.value.people.map((p) => (p.id === 'me' ? { ...p, checkedIn: isIn } : p)) })

const sgNoShow: NoShowState = { mayReport: false, problem: null, report: { teamId: 'h', absentTeamId: 'a', at: sgPast, overturned: null, stands: true } }

// Map veto: your turn to ban, then the finished lineup.
const sgVetoTeams = { home: { id: 'h', tag: 'ALP', name: 'Alpha Squad' }, away: { id: 'a', tag: 'BRV', name: 'Bravo Nation' } }
const sgVetoPool = ['Sentry', 'Lotus', 'Munition', 'Lithium', 'Rooftops', 'Reactor'].map((map, i) => ({ mode_id: 'hp', map_id: String(i), map }))
const sgVetoRow = {
  match_id: 'm', home_team_id: 'h', away_team_id: 'a', seconds: 60, chooser_team_id: 'a', coin_flip: true, team_a_id: 'a', status: 'running', position: 2,
  step_ends_at: new Date(Date.now() + 600_000).toISOString(), paused_at: null, pool: sgVetoPool, lineup: [],
  steps: ['A', 'B', 'A'].map((team, i) => ({ team, action: i === 2 ? 'pick' : 'ban', mode_id: 'hp', mode: 'Hardpoint', map: i === 2 ? 1 : null })),
}
const sgVetoSteps = [
  { position: 0, team_id: 'a', action: 'choose', mode_id: null, map_number: null, map_id: null, value: 'A', auto: false, by_staff: false },
  { position: 1, team_id: 'a', action: 'ban', mode_id: 'hp', map_number: null, map_id: '0', value: 'Sentry', auto: true, by_staff: false },
]
const sgVeto = toVeto(sgVetoRow, sgVetoSteps)
// Regular season: no clock per turn, a cutoff and each team's turn time; then one team choosing the rest.
const sgHours = (h: number) => new Date(Date.now() + h * 3600_000).toISOString()
const sgEarlyRow = { ...sgVetoRow, step_ends_at: sgHours(43), cutoff_at: sgHours(43), random_at: sgHours(50.5), home_seconds: 1500, away_seconds: 11400, turn_started_at: sgHours(-0.7), control_team_id: null }
const sgEarly = toVeto(sgEarlyRow, sgVetoSteps)
const sgEarlyControl = toVeto(
  { ...sgEarlyRow, step_ends_at: sgHours(7.4), turn_started_at: sgHours(0), control_team_id: 'h', position: 3, steps: [sgVetoRow.steps[0], { team: null, action: 'control', mode_id: null, mode: null, map: null }, sgVetoRow.steps[2]] },
  [...sgVetoSteps, { position: 2, team_id: 'h', action: 'control', mode_id: null, map_number: null, map_id: null, value: 'cutoff', auto: false, by_staff: false }],
)
const sgVetoDone = toVeto(
  { ...sgVetoRow, status: 'done', step_ends_at: null, lineup: ['Lotus', 'Lithium', 'Coal'].map((map, i) => ({ number: i + 1, mode_id: 'x', mode: ['Hardpoint', 'Hijack', 'Search & Destroy'][i], map_id: 'x' + i, map, picked_by: i === 1 ? null : i ? 'h' : 'a', team1_id: i ? 'a' : 'h' })) },
  sgVetoSteps,
)

const sgMatches: MatchCardData[] = [
  sgMatch('m1', { status: 'confirmed', scheduledAt: sgPast, homeSeries: 2, awaySeries: 1, winnerTeamId: 't1', vodUrl: 'https://twitch.tv/videos/1' }),
  sgMatch('m2', { home: { ...sgTeams[2] }, away: { ...sgTeams[3] }, broadcastLive: true, broadcastUrl: 'https://twitch.tv/hsl', status: 'live' }),
  sgMatch('m3', { home: { ...sgTeams[1] }, away: { ...sgTeams[2] }, timeTbd: true, playBy: sgSoon }),
  sgMatch('m4', { home: { ...sgTeams[3] }, away: { ...sgTeams[0] }, status: 'confirmed', scheduledAt: sgPast, homeSeries: 0, awaySeries: 2, winnerTeamId: 't1', counted: false }),
]
const sgStandings: StandingRow[] = sgTeams.map((t, i) => ({
  team_id: t.id, name: t.name, tag: t.tag, logo_url: '', rank: i + 1, wins: 6 - i * 2, losses: i * 2, played: 6, win_pct: Math.round(((6 - i * 2) / 6) * 1000) / 10,
  maps_won: 18 - i * 4, maps_lost: 6 + i * 3, map_diff: 12 - i * 7, h2h_wins: 0, deciding_diff: 0,
  last5: ['W', 'W', 'L', 'W', 'L'].slice(i), needs_admin_decision: i === 3,
}))
const sgTeam = (i: number) => ({ id: sgTeams[i]!.id, tag: sgTeams[i]!.tag, name: sgTeams[i]!.name, logoUrl: null })
const sgSeeds = [0, 1, 2, 3, 0, 1, 2, 3].map((i, n) => ({ ...sgTeam(i), id: `seed${n + 1}`, name: `${sgTeams[i]!.name} ${n + 1}` }))
const sgPo = (id: string, slot: string, h: number, a: number, done: boolean, bestOf = 5): BracketMatchIn => ({
  id, slot, scheduledAt: done ? sgPast : sgSoon, timeTbd: false, status: done ? 'confirmed' : 'scheduled', bestOf,
  home: sgSeeds[h]!, away: sgSeeds[a]!, homeSeries: done ? 3 : null, awaySeries: done ? 1 : null,
  winnerTeamId: done ? sgSeeds[h]!.id : null, forfeitTeamId: null,
})
const sgBracket: BracketMatchIn[] = [
  sgPo('p1', 'QF1', 0, 7, true), sgPo('p2', 'QF2', 3, 4, true), sgPo('p3', 'QF3', 1, 6, true), sgPo('p4', 'QF4', 2, 5, true),
  sgPo('p5', 'SF1', 0, 3, true), sgPo('p6', 'SF2', 1, 2, false),
]
const sgDeskTeam = (i: number, forfeits = 0) => ({ id: sgTeams[i]!.id, name: sgTeams[i]!.name, tag: sgTeams[i]!.tag, logoUrl: null, forfeits, tried: false })
const sgDeskBase: DeskRow = {
  id: 'd1', divisionId: null, divisionName: null, stage: 'regular', playoffRound: null, week: 3, status: 'scheduled', timeTbd: true,
  scheduledAt: sgSoon, playBy: sgSoon, doubleForfeit: false, forfeitTeamId: null, winnerTeamId: null, homeSeries: null, awaySeries: null,
  home: sgDeskTeam(0), away: sgDeskTeam(1, 1), proposalCount: 2, outcome: 'away_forfeits', reschedule: null, channelId: '1', recused: false,
  pending: { id: 'p1', teamId: 't1', proposedAt: sgSoon, createdAt: new Date(Date.now() - 3 * 3600_000).toISOString(), by: 'Kairo' },
}
const sgWeekEnd = zonedToUtc(addDays(mondayOf(isoDate(new Date(Date.now() + 3 * 86_400_000))), 6), '19:00').toISOString()
const sgDesk: DeskRow[] = [
  sgDeskBase,
  { ...sgDeskBase, id: 'd3', home: sgDeskTeam(0), away: sgDeskTeam(3), pending: null, outcome: null, bestOf: 5, scheduleBy: sgPast, playBy: sgWeekEnd, scheduledAt: sgWeekEnd },
  { ...sgDeskBase, id: 'd2', home: sgDeskTeam(2), away: sgDeskTeam(3), timeTbd: false, pending: null, outcome: null, proposalCount: 1, recused: true },
]
const sgDeskOpen = ref(false)
const sgTimeOpen = ref(false)
const sgTierOpen = ref(false)
const sgDeskSubmit = async () => ({ ok: false, message: 'Sample only: nothing is saved.' })
const sgTeamCard: TeamSummary = {
  id: 't1', name: 'Seraphs', tag: 'SRPH', logoUrl: null, bannerUrl: null, status: 'approved', division: 'Premier', divisionId: 'd1', rosterSize: 6,
  starters: [{ avatarUrl: null, name: 'Kairo' }, { avatarUrl: null, name: 'Lumen' }, { avatarUrl: null, name: 'Vex' }, { avatarUrl: null, name: 'Nine' }],
}

// Team ban sample (admin_ban_team).
const sgBan: TeamBan = {
  teamId: 'sg-ban',
  seasonId: 'sg',
  name: 'Sample Squad',
  tag: 'SMP',
  bannedAt: '2026-12-17T20:00:00Z',
  reason: 'Cronus device found on stream (rule 11.1).',
  userIds: [],
}
</script>


<template>
  <div>
    <PageHeader title="Style guide" eyebrow="Dev only" description="Bone & Ash: every UI primitive in one place. Not included in production builds." art="lineup" />

    <div class="mx-auto flex max-w-7xl flex-col gap-14 px-4 py-10 sm:px-6">
      <section aria-labelledby="sg-brand">
        <h2 id="sg-brand" class="eyebrow-line mb-4 text-muted">Brand</h2>
        <div class="chamfer texture-crack relative flex flex-wrap items-end gap-10 border border-line bg-surface p-6">
          <BrandLogo :size="200" variant="full" />
          <BrandLogo :size="56" variant="emblem" />
          <BrandLogo :size="44" />
        </div>
      </section>

      <section aria-labelledby="sg-color">
        <h2 id="sg-color" class="eyebrow-line mb-4 text-muted">Color</h2>
        <div class="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-6">
          <div v-for="[name, cls, hex] in swatches" :key="name" class="border border-line">
            <div class="h-14" :class="cls" />
            <div class="bg-surface px-2.5 py-2">
              <p class="text-xs font-semibold">{{ name }}</p>
              <p class="tnum text-xs text-faint">{{ hex }}</p>
            </div>
          </div>
        </div>
        <div class="mt-6 overflow-x-auto border border-line">
          <table class="w-full min-w-[34rem] text-sm">
            <caption class="sr-only">Contrast ratio of each text token on each surface</caption>
            <thead>
              <tr class="border-b border-line-strong bg-surface-2">
                <th scope="col" class="eyebrow px-4 py-3 text-left text-faint">Token</th>
                <th v-for="[name] in surfaces" :key="name" scope="col" class="eyebrow px-4 py-3 text-left text-faint">{{ name }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="[name, cls, ratios] in contrast" :key="name" class="border-b border-line last:border-b-0">
                <th scope="row" class="bg-surface px-4 py-3 text-left font-semibold">{{ name }}</th>
                <td v-for="([sname, scls], i) in surfaces" :key="sname" class="px-4 py-3" :class="scls">
                  <span :class="cls">Aa</span> <span class="tnum ml-2 text-xs text-muted">{{ ratios[i] }}:1</span>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p class="mt-3 max-w-3xl text-sm text-muted">
          Gold is only for live, the one primary action on a screen and focus rings; gold and bone fills carry ink text.
          Win and loss are for results only.
        </p>
      </section>

      <section aria-labelledby="sg-type">
        <h2 id="sg-type" class="eyebrow-line mb-4 text-muted">Type</h2>
        <div class="grid grid-cols-1 gap-4 lg:grid-cols-3">
          <div class="chamfer relative border border-line bg-surface p-6 lg:col-span-2">
            <p class="eyebrow text-faint">Display · Big Shoulders Display 800</p>
            <p class="title-xl mt-3">Hell sent</p>
            <p class="mt-4 font-heading text-3xl">Section heading</p>
            <p class="eyebrow-line mt-6 text-muted">Eyebrow with hairline</p>
          </div>
          <div class="chamfer relative flex flex-col gap-4 border border-line bg-surface p-6">
            <div>
              <p class="eyebrow text-faint">Body · Manrope</p>
              <p class="mt-2">Teams of four starters play two best-of-five series a week.</p>
              <p class="mt-1 text-sm text-muted">Muted supporting text for details.</p>
            </div>
            <div>
              <p class="eyebrow text-faint">Numbers · JetBrains Mono (tnum)</p>
              <p class="tnum mt-2 text-3xl font-semibold">250–187</p>
              <p class="tnum text-sm text-muted">1.42 K/D · +38 · 61.5%</p>
            </div>
          </div>
        </div>
      </section>

      <section aria-labelledby="sg-shape">
        <h2 id="sg-shape" class="eyebrow-line mb-4 text-muted">Shape &amp; texture</h2>
        <div class="grid grid-cols-1 gap-4 md:grid-cols-3">
          <div class="chamfer relative border border-line bg-surface p-5">
            <p class="eyebrow text-faint">chamfer</p>
            <p class="mt-2 font-heading text-2xl">One cut corner</p>
            <p class="mt-1 text-sm text-muted">The border follows the cut (--chamfer-line).</p>
          </div>
          <div class="chamfer texture-crack relative border border-line bg-surface p-5">
            <p class="eyebrow text-faint">texture-crack</p>
            <p class="mt-2 font-heading text-2xl">Cracked stone</p>
            <p class="mt-1 text-sm text-muted">For heroes and empty states.</p>
          </div>
          <div class="chamfer card-accent relative border border-line bg-surface p-5 [--chamfer-line:var(--color-accent)]">
            <p class="eyebrow text-faint">card-accent</p>
            <p class="mt-2 font-heading text-2xl">Gold hairline</p>
            <p class="mt-1 text-sm text-muted">Only on the card that needs your action.</p>
          </div>
          <div class="texture-crack-ink chamfer relative bg-brand p-5 text-on-brand [--chamfer-line:var(--color-brand)] md:col-span-2">
            <p class="eyebrow">texture-crack-ink · bone band</p>
            <p class="mt-2 font-heading text-3xl">Gold to Iridescent. Prove it.</p>
          </div>
          <div class="flex flex-col gap-3 border border-line bg-rail p-5">
            <p class="eyebrow text-faint">rail · chip · track</p>
            <span class="w-fit border border-line bg-chip px-3 py-1 text-sm text-muted">Chip</span>
            <div class="h-1 bg-track"><div class="h-full w-2/3 bg-text" /></div>
          </div>
        </div>
      </section>

      <section aria-labelledby="sg-buttons">
        <h2 id="sg-buttons" class="eyebrow-line mb-4 text-muted">Buttons &amp; badges</h2>
        <div class="flex flex-wrap items-center gap-3">
          <UiButton variant="accent">Check in</UiButton>
          <UiButton>Primary</UiButton>
          <UiButton variant="secondary">Secondary</UiButton>
          <UiButton variant="ghost">Ghost</UiButton>
          <UiButton variant="danger">Danger</UiButton>
          <UiButton loading>Saving</UiButton>
          <UiButton disabled>Disabled</UiButton>
          <UiButton size="sm">Small</UiButton>
          <UiButton size="lg">Large</UiButton>
        </div>
        <div class="mt-5 flex flex-wrap items-center gap-2">
          <UiBadge>Neutral</UiBadge>
          <UiBadge variant="accent">Captain</UiBadge>
          <UiBadge variant="win">Confirmed</UiBadge>
          <UiBadge variant="loss">Disputed</UiBadge>
          <UiBadge variant="outline">Sub</UiBadge>
          <UiBadge variant="live">Live</UiBadge>
          <RarityTag v-for="r in RARITIES" :key="r" :rarity="r" />
          <PlatformBadge platform="playstation" />
          <PlatformBadge platform="pc" />
          <ScoreChip :score="2" :opponent="1" />
          <ScoreChip :score="1" :opponent="2" />
          <ScoreChip :score="0" :opponent="2" result="FF" />
        </div>
      </section>

      <section aria-labelledby="sg-kit">
        <h2 id="sg-kit" class="eyebrow-line mb-4 text-muted">Cards, tabs, stepper, tiles, podium</h2>
        <div class="grid grid-cols-1 gap-4 md:grid-cols-3">
          <UiCard accent="red" eyebrow="Needs you" title="Accent card">Gold hairline: the one card that needs your action.</UiCard>
          <UiCard accent="neutral" striped title="Neutral + texture">Information only.</UiCard>
          <UiCard interactive title="Interactive">Brightens on hover.</UiCard>
        </div>
        <div class="mt-6">
          <UiTabs
            v-model="pill"
            variant="pill"
            label="Pill tabs"
            :tabs="[
              { value: 'all', label: 'All', count: 12 },
              { value: 'recruiting', label: 'Recruiting', count: 3 },
              { value: 'premier', label: 'Premier' },
            ]"
          >
            <p class="text-sm text-muted">Pill tab: {{ pill }}</p>
          </UiTabs>
        </div>
        <div class="mt-6 border border-line bg-surface p-5">
          <UiStepper :steps="steps" current-key="w2" label="Season progress" />
        </div>
        <div class="mt-6 grid grid-cols-2 gap-3 md:grid-cols-4">
          <UiStatTile label="Record" value="6–1" hint="Series W–L" />
          <UiStatTile label="Map diff" value="+11" accent="neutral" />
          <UiStatTile label="Standing" value="#1" accent="neutral" />
          <UiStatTile label="To report" value="1" accent="red" to="/dev/ui" />
        </div>
        <div class="mt-8">
          <UiPodium :entries="sgBoard.map((row) => ({ key: row.player_key, row }))" label="Top K/D">
            <template #default="{ entry, rank }"><PodiumPlayer :row="entry.row" :rank="rank" label="K/D" :value="formatKd(entry.row.kd)" /></template>
          </UiPodium>
          <LeaderboardTable v-model:sort="sgBoardSort" class="mt-3" :rows="sgBoard" :ranks="rankMap(sgBoard, statOf(sgBoardSort.key))" :stat="statOf(sgBoardSort.key)" caption="Sample leaderboard" me="lb1" can-hide />
          <div class="mt-3 grid grid-cols-1 gap-3 md:grid-cols-2">
            <ChampionCard :champion="sgChampion" featured class="md:col-span-2" />
            <ChampionCard :champion="sgChampion" />
          </div>
        </div>
      </section>

      <section aria-labelledby="sg-forms">
        <h2 id="sg-forms" class="eyebrow-line mb-4 text-muted">Forms</h2>
        <div class="grid grid-cols-1 gap-5 border border-line bg-surface p-6 sm:grid-cols-3">
          <UiInput v-model="activision" label="Activision ID" placeholder="Name#1234567" required hint="Shown on your public profile." />
          <UiSelect
            v-model="platform"
            label="Platform"
            placeholder="Choose a platform"
            :options="[
              { value: 'playstation', label: 'PlayStation' },
              { value: 'xbox', label: 'Xbox' },
              { value: 'pc', label: 'PC' },
            ]"
          />
          <UiInput v-model="search" label="Search players" placeholder="Discord or Activision name" error="No players match that name.">
            <template #prefix>
              <svg viewBox="0 0 20 20" class="size-4" fill="none" aria-hidden="true">
                <circle cx="9" cy="9" r="5.5" stroke="currentColor" stroke-width="1.5" />
                <path d="M13 13l4 4" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
              </svg>
            </template>
          </UiInput>
          <div class="sm:col-span-3">
            <UiCheckbox v-model="agree" label="List me as a free agent" description="Captains can find and invite you." />
          </div>
          <div class="text-sm sm:col-span-3">
            <UiDateTimePicker v-model="sgPicked" label="Start time" :min="sgPickMin" :max="sgPickMax" />
          </div>
        </div>
      </section>

      <section aria-labelledby="sg-data">
        <h2 id="sg-data" class="eyebrow-line mb-4 text-muted">Tabs, table, scores</h2>
        <UiTabs
          v-model="tab"
          label="Leaderboards"
          :tabs="[
            { value: 'standings', label: 'Standings', count: 4 },
            { value: 'kd', label: 'K/D' },
            { value: 'win', label: 'Win %' },
          ]"
        >
          <template #default="{ active }">
            <UiTable
              v-if="active === 'standings'"
              v-model:sort="sort"
              :columns="columns"
              :rows="rows"
              row-key="team"
              caption="Season 1 standings"
              sort-rows
            >
              <template #cell-team="{ row }">
                <span class="flex items-center gap-3">
                  <TeamLogo :tag="row.tag" :name="row.team" size="sm" decorative />
                  <span class="font-semibold">{{ row.team }}</span>
                </span>
              </template>
              <template #cell-mapDiff="{ value }">
                <span :class="Number(value) > 0 ? 'text-win' : Number(value) < 0 ? 'text-loss' : ''">
                  {{ Number(value) > 0 ? `+${value}` : value }}
                </span>
              </template>
              <template #cell-last="{ row }">
                <ScoreChip :score="row.last.s" :opponent="row.last.o" />
              </template>
            </UiTable>
            <UiEmptyState v-else title="No stats yet" description="Leaderboards fill in once the first matches are confirmed." />
          </template>
        </UiTabs>
        <div class="mt-6">
          <UiPagination v-model="page" :pages="5" :total="142" label="Example pages" />
        </div>
      </section>

      <section aria-labelledby="sg-misc">
        <h2 id="sg-misc" class="eyebrow-line mb-4 text-muted">Cards, people, feedback</h2>
        <div class="grid grid-cols-1 gap-4 md:grid-cols-3">
          <UiCard eyebrow="Week 3 · Tue" title="Next match">
            <div class="flex items-center justify-between gap-3">
              <TeamLogo tag="SRPH" name="Seraphim" />
              <span class="eyebrow text-faint">vs</span>
              <TeamLogo tag="GATE" name="Gatekeepers" />
            </div>
            <div class="mt-5"><UiCountdown :to="countdownTo" /></div>
          </UiCard>
          <UiCard eyebrow="Roster" title="Seraphim">
            <ul class="space-y-3">
              <li v-for="p in ['Kairo', 'Vex Nine', 'Lumen', 'Ash']" :key="p" class="flex items-center gap-3">
                <UiAvatar :name="p" size="sm" decorative />
                <span class="flex-1 text-sm">{{ p }}</span>
                <UiBadge v-if="p === 'Kairo'" variant="accent">Captain</UiBadge>
              </li>
            </ul>
          </UiCard>
          <UiCard eyebrow="Loading" title="Loader (panel size, both scenes)">
            <LoaderCartoon size="panel" only="gunfight" />
            <LoaderCartoon size="panel" only="tank" />
            <div class="mt-6 flex flex-wrap gap-2">
              <UiButton size="sm" variant="secondary" @click="toast.success('Invite sent to Lumen.')">Success toast</UiButton>
              <UiButton size="sm" variant="secondary" @click="toast.error('Your roster is full (max 7 players).')">Error toast</UiButton>
              <UiButton size="sm" variant="secondary" @click="toast.unlock({ eyebrow: 'Achievement unlocked', title: 'Untouchable', detail: '+1,000 XP', to: '/dev/ui', medal: { rarity: 'legendary', icon: 'flame', imageUrl: null } })">Unlock toast</UiButton>
              <UiButton size="sm" variant="secondary" @click="toast.unlock({ eyebrow: 'Level up', title: 'Level 12', detail: 'Calling cards unlocked: Tokyo and Cosmic', to: '/dev/ui', level: 12 })">Level toast</UiButton>
              <UiButton size="sm" @click="modalOpen = true">Open modal</UiButton>
            </div>
          </UiCard>
        </div>
      </section>

      <section aria-labelledby="sg-league">
        <h2 id="sg-league" class="eyebrow-line mb-4 text-muted">League components (sample data)</h2>
        <div class="mb-6 flex flex-col gap-3">
          <p class="flex flex-wrap items-center gap-3 text-sm">Team ban: <BannedTag :ban="sgBan" /> <BannedTag :ban="sgBan" size="xs" player /></p>
          <BanNotice :ban="sgBan" kind="team" />
          <BanNotice :ban="sgBan" kind="player" />
        </div>
        <div class="grid grid-cols-1 gap-4 md:grid-cols-3">
          <MatchCard v-for="m in sgMatches" :key="m.id" :match="m" />
        </div>
        <ul class="mt-4 flex flex-col gap-2">
          <li v-for="m in sgMatches" :key="m.id"><MatchCard :match="m" layout="row" /></li>
        </ul>
        <h3 class="eyebrow mt-8 mb-3 text-muted">Team application</h3>
        <div class="flex flex-col gap-3">
          <TeamApplicationCard v-for="a in sgApplications" :key="a.status" :application="a" />
          <BlockedPlayers
            :players="[
              { id: 'b1', name: 'sample', avatarUrl: null, activisionId: 'Sample#1234567', reason: 'Their profile rank is Bronze, which can\'t play in the league (rule 2.8). If that\'s wrong, they can change it on their profile.' },
              { id: 'b2', name: 'averylongplayername', avatarUrl: null, activisionId: 'AVeryLongPlayerName#7654321', reason: 'Already on Alpha this season.' },
            ]"
          />
          <TeamPaymentCard :paid-at="null" :approved="false" />
          <TeamPaymentCard paid-at="2026-12-23T18:00:00Z" :approved="false" />
          <UiCard title="Entry fee">
            <div class="flex flex-col gap-4">
              <TeamPaymentStatus team-name="Seraphs" can-edit />
              <TeamPaymentStatus team-name="Seraphs" can-edit :payment="{ paidAt: '2026-12-23T18:00:00Z', note: 'Kairo sent it for the whole team', markedBy: 'jake' }" />
            </div>
          </UiCard>
          <UiCard title="As Staff read it"><TeamApplicationPanel :review="sgReview" :proof-urls="{ sample: sgCardLarge }" /></UiCard>
        </div>
        <h3 class="eyebrow mt-8 mb-3 text-muted">Availability poll</h3>
        <UiCard class="max-w-sm" title="When can you play?">
          <AvailabilityGrid :poll="sgPoll" v-bind="sgVetoTeams" :mine="sgPoll.people[0]!" can-propose @pick="(s) => (sgPoll = withAnswer(sgPoll, 'me', 'home', s))" />
        </UiCard>
        <h3 class="eyebrow mt-8 mb-3 text-muted">Player check-in</h3>
        <div class="grid grid-cols-1 items-start gap-4 md:grid-cols-2">
          <PlayerCheckInCard :state="sgCheckin" :match="{ ...sgVetoTeams, scheduledAt: sgSoon }" me="me" on-team @set="sgSetCheckin" />
          <PlayerCheckInCard :state="{ ...sgCheckin, open: false }" :match="{ ...sgVetoTeams, scheduledAt: sgPast }" :me="null" staff @staff-set="(c) => c.done()" />
        </div>
        <h3 class="eyebrow mt-8 mb-3 text-muted">No-show</h3>
        <div class="grid grid-cols-1 items-start gap-4 md:grid-cols-3">
          <NoShowCard :state="{ mayReport: true, problem: null, report: null }" phase="open" :match="{ ...sgVetoTeams, scheduledAt: sgPast, bestOf: 5 }" captain-of="h" @report="(done) => done()" />
          <NoShowCard :state="sgNoShow" :phase="null" :match="{ ...sgVetoTeams, scheduledAt: sgPast, bestOf: 5 }" :captain-of="null" staff @overturn="(c) => c.done()" />
          <NoShowCard :state="{ mayReport: false, problem: null, report: { ...sgNoShow.report!, stands: false, overturned: { at: sgPast, reason: 'They were in the lobby' } } }" :phase="null" :match="{ ...sgVetoTeams, scheduledAt: sgPast, bestOf: 5 }" :captain-of="null" />
        </div>
        <h3 class="eyebrow mt-8 mb-3 text-muted">Map veto</h3>
        <div class="flex flex-col gap-4">
          <VetoBoard :veto="sgVeto" v-bind="sgVetoTeams" captain-of="h" />
          <VetoBoard :veto="sgEarly" v-bind="sgVetoTeams" captain-of="a" />
          <VetoBoard :veto="sgEarlyControl" v-bind="sgVetoTeams" captain-of="h" />
          <VetoBoard :veto="sgVetoDone" v-bind="sgVetoTeams" />
        </div>
        <div class="mt-6 grid grid-cols-1 gap-4 md:grid-cols-2">
          <MapCallingCard name="Reactor" :modes="['Hardpoint', 'Search & Destroy']" active-mode="Hardpoint" :index="0" />
          <MapCallingCard name="Unknown Ground" :modes="['Control']" :index="1" />
        </div>
        <div class="mt-6 grid grid-cols-1 gap-6 lg:grid-cols-2">
          <StandingsTable :rows="sgStandings" :cutoff="2" caption="Sample standings" />
          <div class="grid grid-cols-2 gap-3 self-start">
            <TeamCard :team="sgTeamCard" :record="{ rank: 1, wins: 5, losses: 1, last5: ['W', 'W', 'L', 'W', 'W'] }" recruit-post-id="r1" />
            <TeamCard :team="{ ...sgTeamCard, id: 't2', status: 'pending' }" mine />
          </div>
        </div>
        <h3 class="eyebrow mt-8 mb-3 text-muted">Recruiting flyer</h3>
        <div class="grid grid-cols-1 items-start gap-4 sm:grid-cols-3">
          <RecruitFlyer src="/og.png" team-name="Night Owls" class="border border-line" />
          <RecruitFlyer src="/apple-touch-icon.png" team-name="Grave Shift" class="border border-line" />
          <FlyerField v-model="sgFlyer" current="/og.png" :busy="false" />
        </div>
        <!-- My Team's own columns, so the roster can be checked at every width. -->
        <div class="mt-6 grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_24rem]">
          <UiCard title="Players">
            <RosterList :players="sgRoster" caption="Sample roster">
              <template #actions><UiButton size="sm" variant="ghost">Manage</UiButton></template>
            </RosterList>
          </UiCard>
          <UiCard title="Team identity">
            <TeamIdentityForm :initial="sgIdentity" submit-label="Save changes" />
          </UiCard>
        </div>
        <div class="mt-6"><PlayoffBracket :matches="sgBracket" :seeds="sgSeeds" season-name="Season 1" :loading="false" /></div>
        <div class="mt-6 flex flex-col items-start gap-4 bg-track p-4">
          <CasterNameplate name="cowboy27" :team="{ name: 'Seraphim', tag: 'SRPH', logoUrl: null }" size="full" class="max-w-full" />
          <CasterNameplate name="A very long caster name" :team="{ name: 'The Longest Team Name Around', tag: 'WWWWW', logoUrl: null }" size="full" class="max-w-full" />
          <CasterNameplate name="Jo" :team="null" size="full" class="max-w-full" />
          <CasterNameplate name="cowboy27" :team="{ name: 'Seraphim', tag: 'SRPH', logoUrl: null }" size="compact" class="max-w-full" />
        </div>
        <div class="mt-6 max-w-xl">
          <CasterStatSide v-model="sgStatLines" match-id="sample" :map-number="1" side="home" :team="{ tag: 'SRPH', name: 'Seraphim' }" :roster="sgStatRoster" :taken="new Set(sgStatLines.map((l) => l.key).filter(Boolean))" />
          <ScoreboardReadPanel
            class="mt-4"
            :tags="{ home: 'SRPH', away: 'SNT' }"
            :read="{
              before: { home: [], away: [] },
              warnings: ['The screenshot shows SRPH 5–2 SNT, but the result is 6–2. It may be from before the map ended.'],
              items: [
                { side: 'away', index: 3, board: 'sanity', kind: 'pick', filled: { key: '', name: '', kills: 34, deaths: 7 } },
                { side: 'home', index: 1, board: 'hank j wimbledon', kind: 'check', filled: { key: '1', name: 'hankjwimbleton#1234567', kills: 13, deaths: 30 } },
              ],
            }"
          />
        </div>
        <div class="mt-6 flex flex-col gap-3">
          <DeskMatchCard v-for="d in sgDesk" :key="d.id" :match="d" @forfeit="sgDeskOpen = true" @set-time="sgTimeOpen = true" @extend="sgTimeOpen = true" />
          <ForfeitDrawer v-model="sgDeskOpen" :match="sgDesk[0] ?? null" :submit="sgDeskSubmit" />
          <DeskTimeModal v-model="sgTimeOpen" :match="sgDesk[1] ?? null" :rows="sgDesk" mode="time" :submit="sgDeskSubmit" />
        </div>
        <div class="mt-6">
          <UiButton variant="secondary" @click="sgTierOpen = true">Crimson tier prompt</UiButton>
          <CrimsonTierModal v-model="sgTierOpen" />
        </div>
        <div class="mt-6 grid grid-cols-1 gap-3 sm:grid-cols-2">
          <CallingCard v-for="c in callingCards" :key="c.id" :card="c.id" name="Kairo" tag="SRPH" :label="c.name" />
        </div>
        <div class="mt-6 grid grid-cols-1 gap-3 sm:grid-cols-2" data-sg="rank-strips">
          <CardBackdrop v-for="(s, i) in sgRankStrips" :key="i" :card="s.calling" wash="soft" class="border border-line">
            <p class="px-4 py-6 font-heading text-3xl sm:px-6">Kairo</p>
            <PlayerRankStrip :card="s.card"><div class="sm:w-56"><LevelBadge :level="sgLevel.level" :progress="sgLevel" /></div></PlayerRankStrip>
          </CardBackdrop>
          <div class="relative isolate overflow-hidden border border-line">
            <CallingCard card="sample" :image="sgCardImage" backdrop class="-z-10" />
            <p class="px-4 py-6 font-heading text-3xl sm:px-6">Kairo</p>
            <PlayerRankStrip :card="sgEightsCard"><div class="sm:w-56"><LevelBadge :level="sgTopLevel.level" :progress="sgTopLevel" /></div></PlayerRankStrip>
          </div>
        </div>
        <div class="mt-6 border border-line" data-sg="dashboard-hero">
          <DashboardHero
            name="Kairo"
            avatar-url=""
            calling-card="the-order"
            :team="{ id: 'sample', name: 'Seraph Esports', tag: 'SRPH', logoUrl: null, role: 'Captain' }"
            :season="{ name: 'Season 1', phase: 'Week 4' }"
            :level="sgLevel"
            :stats="[{ label: 'K/D', value: '1.24', hint: '186–150' }, { label: 'Map win %', value: '63%' }, { label: 'Maps', value: '19' }, { label: 'Team', value: '#2', hint: '6–2' }]"
            :last5="['W', 'W', 'L', 'W', 'L']"
            :steps="[{ key: 'signups', label: 'Signups' }, { key: 'week-1', label: 'Week 1' }, { key: 'week-2', label: 'Week 2' }, { key: 'playoffs', label: 'Playoffs' }, { key: 'complete', label: 'Completed' }]"
            phase-key="week-2"
            :step-notes="{ signups: 'Closed', 'week-1': 'Nov 23–29', 'week-2': 'Nov 30–Dec 6', playoffs: 'Dec 19' }"
          >
            <template #actions><UiButton size="sm">My team</UiButton><UiButton size="sm" variant="secondary">My profile</UiButton></template>
          </DashboardHero>
        </div>
        <div class="mt-6 flex flex-col gap-6" data-sg="achievements">
          <TrophyCase :trophies="sgTrophies.slice(1)" />
          <TrophyCase :trophies="sgTrophies" />
          <AchievementShowcase :achievements="sgAchievements" player-id="sample" />
          <AchievementShowcase :achievements="[]" player-id="sample" own />
          <ul class="grid grid-cols-1 gap-3 md:grid-cols-2">
            <li v-for="a in sgAchievements" :key="a.id" class="grid"><AchievementCard :achievement="a" /></li>
          </ul>
          <div class="flex flex-wrap items-center gap-3">
            <AchievementMedal v-for="(_, icon) in ACHIEVEMENT_ICONS" :key="icon" rarity="common" :icon="icon" :size="56" />
          </div>
          <p class="flex items-center gap-3"><LevelBadge :level="7" /><LevelBadge :level="7" size="sm" /><LevelBadge :level="50" size="sm" /></p>
        </div>
        <!-- An uploaded (image) card in the frame and as a backdrop in the shapes pages use:
             a list row, a profile card, a podium entry and a hero (tall on phones → top banner). -->
        <div class="mt-6 grid grid-cols-1 gap-3 sm:grid-cols-2" data-sg="image-cards">
          <CallingCard card="sample" :image="sgCardImage" name="Kairo" tag="SRPH" label="Uploaded card" />
          <div class="flex flex-col gap-3">
            <div v-for="(shape, i) in sgBackdropShapes" :key="i" class="relative isolate overflow-hidden border border-line" :class="shape.cls">
              <CallingCard card="sample" :image="sgCardImage" backdrop :still="shape.still" class="-z-10" />
              <div class="pointer-events-none absolute inset-0 -z-10 bg-gradient-to-r from-black/85 via-black/55 to-black/15" aria-hidden="true" />
              <p class="text-sm"><span class="font-heading text-lg">Kairo</span> <span class="text-muted">· {{ shape.label }}</span></p>
            </div>
          </div>
        </div>
        <!-- The 8s queue as Staff see it, then a match being voted on, drafted and played. -->
        <div id="sg-8s" class="mt-6 grid grid-cols-1 gap-3 lg:grid-cols-3">
          <EightsLobby class="lg:col-span-3" :count="sgQueue.length" :names="[]" :face="() => null" :players="sgQueue" @remove="(p) => (sgQueue = sgQueue.filter((x) => x !== p))" @clear="sgQueue = []" />
          <EightsMatchCard v-for="m in sgEights" :key="m.id" :match="m" :face="() => null" bo3-order="Hardpoint → S&D → Hijack" />
        </div>
      </section>

      <section aria-labelledby="sg-links">
        <h2 id="sg-links" class="eyebrow-line mb-4 text-muted">Links</h2>
        <p class="text-sm text-muted">
          Inline links use <a href="#sg-links" class="link">link</a> (bone with a hairline underline, never gold); names and rows that are
          already styled use <a href="#sg-links" class="link-hover text-text">link-hover</a>.
        </p>
      </section>

      <section aria-labelledby="sg-banner">
        <h2 id="sg-banner" class="eyebrow-line mb-4 text-muted">Live bar</h2>
        <p class="mb-3 text-sm text-muted">
          While a caster is live (see /caster) a slim gold bar sits under the header. It reads real data; this is a static copy.
        </p>
        <div class="bg-accent text-on-accent" aria-hidden="true">
          <div class="flex h-8 items-center gap-3 px-4 text-sm">
            <span class="eyebrow flex items-center gap-1.5"><span class="size-1.5 rounded-full bg-on-accent" />Live</span>
            <span class="min-w-0 flex-1 truncate font-heading tracking-[0.06em]">SRPH <span class="opacity-60">vs</span> GATE</span>
            <span class="eyebrow border border-on-accent/60 px-2.5 py-0.5">Watch</span>
          </div>
        </div>
      </section>
    </div>

    <UiModal v-model="modalOpen" title="Invite Lumen?" description="They'll join as a sub. Starter spots are full.">
      <p class="text-sm text-muted">Invites expire after 7 days. Lumen can accept or decline from their profile.</p>
      <template #footer>
        <UiButton variant="ghost" @click="modalOpen = false">Cancel</UiButton>
        <UiButton @click="sendInvite">Send invite</UiButton>
      </template>
    </UiModal>
  </div>
</template>
