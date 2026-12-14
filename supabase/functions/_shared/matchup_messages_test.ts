import { assert, assertEquals } from 'jsr:@std/assert@1'
import {
  deadlineReminder,
  dueDeadlineReminder,
  matchupIntro,
  parseStaffAction,
  staffActionNotice,
  parseTimeInput,
  scheduleDays,
  shouldOpenMatchup,
  timeChoices,
  timeLabel,
  timeConflictNotice,
  timeProposalMessage,
  unplayedAdminNotice,
  unplayedTeamNotice,
  weekStartOf,
  type MuMatch,
} from './matchup_messages.ts'

const SITE = 'https://hsl.example'
const A = { id: 'a', name: 'Alpha', tag: 'ALP' }
const B = { id: 'b', name: 'Bravo', tag: 'BRV' }
// Sunday Jan 10 2027, 7:00 PM ET (EST, UTC-5) = 00:00 UTC Monday.
const PLAY_BY = '2027-01-11T00:00:00.000Z'
const M: MuMatch = { id: 'm1', week: 2, stage: 'regular', playBy: PLAY_BY, home: A, away: B }
const HOUR = 3_600_000

Deno.test('the week starts Monday 12:00 AM ET of the deadline week', () => {
  // Monday Jan 4 2027 00:00 EST = 05:00 UTC.
  assertEquals(weekStartOf(PLAY_BY).toISOString(), '2027-01-04T05:00:00.000Z')
  assert(!shouldOpenMatchup(PLAY_BY, Date.parse('2027-01-04T04:59:00Z')))
  assert(shouldOpenMatchup(PLAY_BY, Date.parse('2027-01-04T05:00:00Z')))
})

Deno.test('the week start handles DST (deadline in a summer week)', () => {
  // Sunday Jul 11 2027 7:00 PM EDT = 23:00 UTC; Monday Jul 5 00:00 EDT = 04:00 UTC.
  assertEquals(weekStartOf('2027-07-11T23:00:00.000Z').toISOString(), '2027-07-05T04:00:00.000Z')
})

Deno.test('deadline reminders: 48h, then 24h, nothing in the last hour', () => {
  const t = Date.parse(PLAY_BY)
  assertEquals(dueDeadlineReminder(PLAY_BY, t - 50 * HOUR), null)
  assertEquals(dueDeadlineReminder(PLAY_BY, t - 47 * HOUR), '48h')
  assertEquals(dueDeadlineReminder(PLAY_BY, t - 23 * HOUR), '24h')
  assertEquals(dueDeadlineReminder(PLAY_BY, t - 30 * 60_000), null)
})

Deno.test('schedule days run from today (or Monday) to the deadline day, or a week out', () => {
  const all = scheduleDays(PLAY_BY, new Date('2027-01-01T12:00:00Z'))
  assertEquals(all.map((d) => d.date), ['2027-01-04', '2027-01-05', '2027-01-06', '2027-01-07', '2027-01-08', '2027-01-09', '2027-01-10'])
  // Playoffs stop at the limit's day.
  const hard = scheduleDays(PLAY_BY, new Date('2027-01-07T15:00:00Z'), undefined, true)
  assertEquals(hard.at(-1)!.date, '2027-01-10')
  const fromThu = scheduleDays(PLAY_BY, new Date('2027-01-07T15:00:00Z'))
  assertEquals(fromThu[0]?.date, '2027-01-07')
  assertEquals(fromThu.length, 7)
  assertEquals(fromThu.at(-1)?.date, '2027-01-13')
})

Deno.test('typed times parse to HH:MM', () => {
  assertEquals(parseTimeInput('21:00'), '21:00')
  assertEquals(parseTimeInput('9pm'), '21:00')
  assertEquals(parseTimeInput('9:30 PM ET'), '21:30')
  assertEquals(parseTimeInput('930pm'), '21:30')
  assertEquals(parseTimeInput('9'), '21:00')
  assertEquals(parseTimeInput('12'), '12:00')
  assertEquals(parseTimeInput('12am'), '00:00')
  assertEquals(parseTimeInput('11 am'), '11:00')
  assertEquals(parseTimeInput('9:75pm'), null)
  assertEquals(parseTimeInput('25:00'), null)
  assertEquals(parseTimeInput('tomorrow'), null)
  assertEquals(timeLabel('00:30'), '12:30 AM ET')
  assertEquals(timeLabel('21:00'), '9:00 PM ET')
})

Deno.test('time choices: typed time first, at most 25', () => {
  const typed = timeChoices('9:15pm')
  assertEquals(typed[0], { name: '9:15 PM ET', value: '21:15' })
  const empty = timeChoices('')
  assertEquals(empty.length, 24)
  assertEquals(empty[0]?.value, '12:00')
  assert(timeChoices('9').some((c) => c.value === '21:00'))
  assert(timeChoices('').every((c) => c.name.endsWith('ET')))
  // The playoff day stops at 6 PM.
  assertEquals(timeChoices('', '18:00').at(-1)?.value, '18:00')
  assertEquals(timeChoices('9pm', '18:00'), [])
})

Deno.test('the intro explains the deadline, /schedule and both forfeit cases', () => {
  const d = matchupIntro(M, SITE).embeds?.[0]?.description ?? ''
  assert(d.includes('<t:1799625600:F>'))
  assert(d.includes('/schedule'))
  assert(d.includes('both teams forfeit'))
  assert(d.includes('12.2'))
  assert(d.length < 4096)
})

Deno.test('a pending proposal has Accept/Decline; an answered one has none', () => {
  const view = { id: 'p1', proposer: A, other: B, proposedAt: '2027-01-08T02:00:00.000Z', status: 'pending' as const, responder: null, currentAt: null }
  const pending = timeProposalMessage(view, SITE, 'm1')
  // deno-lint-ignore no-explicit-any
  assertEquals((pending.components?.[0] as any).components.map((c: any) => c.custom_id), ['mtime:accept:p1', 'mtime:decline:p1'])
  assertEquals(timeProposalMessage({ ...view, status: 'accepted', responder: 'bob' }, SITE, 'm1').components, [])
})

Deno.test('a proposal closed by a clashing match says why and asks for a new time', () => {
  const conflict = { home: A, away: B, at: '2027-01-08T00:00:00.000Z' }
  const view = { id: 'p1', proposer: A, other: B, proposedAt: '2027-01-08T01:00:00.000Z', status: 'expired' as const, responder: null, currentAt: null, conflict }
  const post = timeProposalMessage(view, SITE, 'm1')
  assert(post.embeds?.[0]?.description?.includes('No longer available'))
  assertEquals(post.components, [])
  const d = timeConflictNotice(view, M.playBy, SITE, 'm1').embeds?.[0]?.description ?? ''
  assert(d.includes('/schedule'))
  assert(d.includes('1 hour between'))
  assert(!timeProposalMessage({ ...view, conflict: null }, SITE, 'm1').embeds?.[0]?.description?.includes('No longer available'))
})

Deno.test('the 24h reminder warns that later proposals do not count', () => {
  assert(!(deadlineReminder(M, '48h', SITE).embeds?.[0]?.description ?? '').includes('no longer protect'))
  assert((deadlineReminder(M, '24h', SITE).embeds?.[0]?.description ?? '').includes('no longer protect'))
})

Deno.test('no-show notices name who forfeits and flag the 2-forfeit limit', () => {
  const single = unplayedTeamNotice(M, { kind: 'single', loser: B, winner: A }, B, 2, SITE).embeds?.[0]
  assertEquals(single?.title, 'Match forfeited')
  assert(single?.description?.includes('removed'))
  assertEquals(unplayedTeamNotice(M, { kind: 'single', loser: B, winner: A }, A, 0, SITE).embeds?.[0]?.title, 'Win by forfeit')
  assertEquals(unplayedTeamNotice(M, { kind: 'double' }, A, 1, SITE).embeds?.[0]?.title, 'Match forfeited')
  const seed = unplayedTeamNotice({ ...M, stage: 'playoff' }, { kind: 'seed', loser: B, winner: A }, A, 0, SITE).embeds?.[0]
  assertEquals(seed?.title, 'Win by forfeit')
  assert(seed?.description?.includes('higher seed'))
  assert((matchupIntro({ ...M, stage: 'playoff' }, SITE).embeds?.[0]?.description ?? '').includes('higher seed advances'))
  const admin = unplayedAdminNotice(M, { kind: 'double' }, [{ team: A, count: 2 }, { team: B, count: 1 }], SITE).embeds?.[0]?.description ?? ''
  assert(admin.includes('Alpha reached 2 forfeits'))
})

Deno.test('staff actions parse from the outbox payload', () => {
  assertEquals(parseStaffAction({ action: 'time_set', at: PLAY_BY, moved: true, reason: 'Agreed' }), { action: 'time_set', reason: 'Agreed', at: PLAY_BY, moved: true })
  assertEquals(parseStaffAction({ action: 'deadline_extended', play_by: PLAY_BY, reason: 'x' }), { action: 'deadline_extended', reason: 'x', playBy: PLAY_BY })
  assertEquals(parseStaffAction({ action: 'forfeit', side: 'both', reason: 'x' }), { action: 'forfeit', reason: 'x', side: 'both', overturned: false })
  assertEquals(parseStaffAction({ action: 'forfeit', side: 'nobody' }), null)
  assertEquals(parseStaffAction({ action: 'time_set' }), null)
})

Deno.test('staff notices carry the decision and the forfeit count', () => {
  const desc = (p: ReturnType<typeof staffActionNotice>) => p.embeds?.[0]?.description ?? ''
  const title = (p: ReturnType<typeof staffActionNotice>) => p.embeds?.[0]?.title ?? ''

  const set = staffActionNotice(M, { action: 'time_set', reason: 'Both captains agreed', at: PLAY_BY, moved: false }, null, SITE)
  assertEquals(title(set), 'Staff set the match time')
  assert(desc(set).includes('**Staff decision:** Both captains agreed'))
  assertEquals(set.allowed_mentions?.parse, [])

  const ext = staffActionNotice(M, { action: 'deadline_extended', reason: 'Server outage', playBy: PLAY_BY }, null, SITE)
  assertEquals(title(ext), 'Deadline extended')
  assert(desc(ext).includes('/schedule'))

  const ff = { action: 'forfeit', reason: 'No show', side: 'away', overturned: true } as const
  const loser = staffActionNotice(M, ff, { team: B, forfeits: 2 }, SITE)
  assertEquals(title(loser), 'Forfeit: BRV')
  assert(desc(loser).includes('**Alpha** wins 2–0'))
  assert(desc(loser).includes('replaces the earlier result'))
  assert(desc(loser).includes('**forfeit 2**'))
  const winner = staffActionNotice(M, ff, { team: A, forfeits: 0 }, SITE)
  assert(!desc(winner).includes('forfeit 0'))

  const dbl = staffActionNotice(M, { action: 'forfeit', reason: 'Neither showed', side: 'both', overturned: false }, { team: A, forfeits: 1 }, SITE)
  assertEquals(title(dbl), 'Double forfeit')
  assert(desc(dbl).includes('Both teams lose 0–2'))
  assert(desc(dbl).includes('forfeit 1 of 2'))
})
