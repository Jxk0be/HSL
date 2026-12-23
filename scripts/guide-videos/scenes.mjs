/**
 * The scenes. Each gets the recorder (R) and `n`, the step number to show; scenes with more than one step
 * count on from it unless `fixed` (the match week overview, where each scene is one step).
 * Texts have to match the rulebook and what the site and bot say today.
 */
import * as bot from './bot.mjs'
import { AGREED, art, AWAY, HOME, id, MATCH, nameOf, playVeto, runVeto, S, SITE, startVeto } from './backend.mjs'

const TUESDAY = '2027-02-02T18:00:00-05:00'
const LEAGUE = ['League', ['match-schedule', 'standings', 'results']]
const ROOM = bot.ROOM
const TEAM = bot.TEAM
const CHANNELS = [LEAGUE, ['Matchups', [ROOM]], ['Team Channels', [TEAM]]]
const room = (o) => ({ me: 'Marrow', chan: ROOM, chans: CHANNELS, ...o })
const eph = (p) => ({ eph: true, p })
/** Types a slash command into the message box, option by option. */
async function slash(R, name, steps) {
  const hint = bot.describe(name)
  for (const typed of [name.slice(0, 1), name.slice(0, 4), name]) {
    await R.paint({ input: { name, typed, hint } })
    await R.hold(0.12)
  }
  for (const opts of steps) {
    await R.paint({ input: { name, hint, opts } })
    await R.hold(0.35)
  }
}
const teamIn = (...ns) => ns.forEach((n) => S.in.add(n))
const series = () => {
  runVeto()
  S.maps = []
}
const played = [{ map: 'Sentry', h: 250, a: 187 }, { map: 'Lotus', h: 6, a: 3 }, { map: 'Munition', h: 300, a: 214 }]

export const scenes = {
  // ---- Create a team ---------------------------------------------------------------------------
  async openMyTeam(R, n) {
    S.season = 'signups'
    await R.start('2027-01-05T18:00:00-05:00')
    R.caption(n, 'Open My Team', 'Sign in with Discord, then open the account menu', 'w')
    await R.visit('/dashboard')
    await R.hold(0.5)
    await R.go(0.8, { to: R.btn(/Account menu/), cam: [960, 200, 1.5] })
    await R.click()
    await R.hold(0.25)
    const link = R.page.getByRole('link', { name: 'My Team', exact: true })
    await R.follow(link, { wait: 3000 })
    R.view(640, 304, 1)
    await R.hold(1)
  },
  async createTeam(R, n) {
    S.season = 'signups'
    await R.start('2027-01-05T18:00:00-05:00')
    R.caption(n, 'Pick your division', 'Your highest-ranked player decides which one', 'w')
    await R.visit('/my-team')
    const asc = R.page.getByText('Ascension').first()
    const gen = R.page.getByText('Genesis').first()
    await R.go(0.9, { show: [gen, { z: 1.4 }], to: asc })
    await R.hold(0.9)
    await R.go(0.5, { to: gen })
    await R.click()
    await R.hold(1.2)
    R.caption(n + 1, 'Add a name, tag and logo', 'The logo is optional. You can change these later', 'w')
    const name = R.page.getByLabel('Team name')
    await R.go(0.7, { show: [name, { z: 1.4, dy: 40 }], to: name })
    await R.click()
    await R.type('Grave Shift')
    await R.go(0.4, { to: R.page.getByPlaceholder('SRPH') })
    await R.click()
    await R.type('GRV', 3)
    await R.go(0.5, { to: R.btn('Upload logo') })
    await R.hold(0.15)
    await R.page.setInputFiles('#team-logo', art('logo.png'))
    await R.hold(0.7)
    await R.go(0.8, { to: R.btn('Create team') })
    await R.hold(0.2)
    await R.click(false)
    await R.page.mouse.up()
    await R.settle(800)
    await R.scrollTo(0)
    R.cut()
    R.view(640, 304, 1)
    await R.hold(1.7)
  },
  async invitePlayers(R, n) {
    ownTeam(1)
    await R.start('2027-01-05T18:10:00-05:00')
    R.caption(n, 'Invite at least 3 players', 'They accept on the site or in their Discord DMs', 'w')
    await R.visit('/my-team')
    const find = R.page.getByLabel('Find a player')
    await R.focus(find, { z: 1.55, dy: 90 })
    Object.assign(R.cur, { x: 820, y: 420 })
    await R.go(0.5, { to: find })
    await R.click()
    for (const [i, who] of ['Vantage', 'Kestrel', 'Dusk'].entries()) {
      if (i) {
        await R.go(0.3, { to: find })
        await R.page.mouse.click(R.cur.x, R.cur.y, { clickCount: 3 })
      }
      await R.type(who.slice(0, 4))
      await R.hold(0.35)
      await R.go(0.35, { to: R.btn(`Invite ${who}`) })
      await R.click()
      await R.hold(i ? 0.25 : 0.6)
    }
    await R.hold(0.9)
    S.roster.push(...S.invites.reverse())
    S.invites = []
    await R.visit('/my-team')
    await R.focus(R.page.getByRole('heading', { name: 'Players', exact: true }), { z: 1.3, top: true, dx: 280 })
    R.cut()
    Object.assign(R.cur, { x: 1000, y: 500 })
    await R.hold(1.6)
  },
  async apply(R, n) {
    ownTeam(4)
    await R.start('2027-01-05T19:00:00-05:00')
    R.caption(n, 'Fill out your team application', 'It opens once you have 4 players', 'w')
    await R.visit('/my-team')
    const startLink = R.page.getByRole('link', { name: 'Start', exact: true })
    await R.focus(startLink, { z: 1 })
    await R.hold(0.5)
    await R.follow(startLink, { s: 0.7 })
    await R.btn('Start the application').click()
    await R.settle(1500)
    const choose = R.btn(/Choose screenshot/)
    await R.focus(choose, { z: 1.3 })
    R.caption(n, 'Show proof of rank', 'Only for players with no HSL stats yet', 'w')
    R.cut()
    await R.go(0.8, { to: choose })
    await R.hold(0.4)
    await R.tap()
    await R.page.locator('input[type=file]').first().setInputFiles(art('rank.png'))
    await R.hold(1.2)
    await R.go(0.5, { to: R.page.getByText('I checked with my players') })
    await R.click()
    await R.hold(0.3)
    R.caption(n, 'Answer in your own words', 'Pasting is off. Staff look at how you think', 'w')
    const q = R.page.locator('textarea').first()
    await R.go(0.8, { show: [q, { z: 1.35 }], to: q })
    await R.click()
    await R.type("We've played together since the beta and want", 1)
    await R.hold(0.4)
    // The rest is filled in off camera: the video never shows the rules check's answers.
    const boxes = R.page.locator('textarea')
    for (let i = 0; i < (await boxes.count()); i++) await boxes.nth(i).fill('x'.repeat(200))
    for (const k of ['checkin', 'late', 'forfeits']) await R.page.locator(`input[name="quiz-${k}"]`).first().evaluate((e) => e.click())
    await R.settle(1500)
    await boxes.evaluateAll((l) => l.forEach((e) => (e.style.color = 'transparent')))
    await R.page.evaluate(() => document.activeElement?.blur())
    await R.scrollTo(0)
    R.caption(n, 'Finish the rules check and send it', "You can't edit it after sending, so read it over", 'w')
    R.cut()
    R.view(900, 330, 1.3)
    Object.assign(R.cur, { x: 800, y: 400 })
    await R.hold(0.6)
    await R.follow(R.btn('Send application'), { wait: 500 })
    R.view(640, 304, 1)
    await R.hold(1.7)
  },
  async approved(R) {
    ownTeam(4)
    S.team.status = 'approved'
    await R.start('2027-01-06T19:00:00-05:00')
    R.caption('done', 'Staff approve your team', 'You usually hear back within 24 to 48 hours', 'w')
    await R.visit('/my-team')
    Object.assign(R.cur, { x: 900, y: 560 })
    await R.hold(0.4)
    await R.go(1, { cam: [400, 260, 1.5] })
    await R.hold(1.4)
  },

  // ---- Find a team -----------------------------------------------------------------------------
  async profile(R, n) {
    Object.assign(S, { season: 'signups', fresh: true })
    await R.start('2027-01-04T18:00:00-05:00', 3)
    R.caption(n, 'Finish your profile', 'Sign in with Discord first. It takes a minute', 'w')
    await R.visit('/profile')
    const act = R.page.getByLabel('Activision ID')
    await R.hold(0.6)
    await R.go(0.8, { show: [act, { z: 1.4, dx: 160, dy: 60 }], to: act })
    await R.click()
    await R.type('Kestrel#3308816', 1)
    const pick = async (label, value) => {
      const l = R.page.getByLabel(new RegExp(`^${label}`)).first()
      await R.go(0.45, { to: l })
      await R.tap()
      await l.selectOption(value)
      await R.hold(0.45)
    }
    await pick('Platform', 'pc')
    R.caption(n, 'Pick your rank', 'Your peak last game or your current rank, whichever is higher', 'w')
    await pick('Rank', 'diamond')
    await R.hold(0.8)
    await R.go(0.7, { to: R.btn('Save profile') })
    await R.click()
    await R.hold(1.2)
  },
  async lfg(R, n) {
    S.season = 'signups'
    await R.start('2027-01-04T18:05:00-05:00', 3)
    R.caption(n, 'Post as a free agent', 'On the Free Agents page, in the Teams menu', 'w')
    await R.visit('/free-agents')
    R.view(640, 304, 1)
    await R.hold(0.6)
    const post = R.btn('Post as free agent')
    await R.go(0.7, { to: post })
    await R.click()
    await R.settle(400)
    R.cut()
    await R.focus(R.page.locator('dialog[open]'), { z: 1.05 })
    const role = R.page.locator('dialog[open]').getByLabel('Preferred role')
    await R.go(0.5, { to: role })
    await R.tap()
    await role.selectOption('Flex')
    R.caption(n, 'Say when you can play', 'Teams agree on their match times every week', 'w')
    await R.go(0.4, { to: R.page.getByLabel('Availability') })
    await R.click()
    await R.type('Weeknights after 8 PM ET', 1)
    await R.go(0.4, { to: R.page.getByLabel('About you') })
    await R.click()
    await R.type('Calm comms, happy on any map.', 1)
    await R.go(0.5, { to: R.page.locator('dialog[open]').getByRole('button', { name: 'Post', exact: true }) })
    await R.click()
    await R.settle(900)
    R.cut()
    R.view(640, 304, 1)
    R.caption(n, 'Captains can find you now', 'Your post is in #free-agents too', 'w')
    await R.go(0.5, { to: [900, 560] })
    await R.hold(1.3)
  },
  async lfgDiscord(R, n) {
    S.season = 'signups'
    await R.start('2027-01-04T18:06:00-05:00', 1)
    R.caption(n, 'Or post in Discord', 'The button is at the top of #free-agents', 'd')
    await R.discord({ me: 'Kestrel', chan: 'free-agents', chans: [LEAGUE, ['Community', ['general', 'free-agents', 'teams-recruiting']]], msgs: [{ p: bot.lfgGuide() }] })
    R.chat()
    Object.assign(R.cur, { x: 1000, y: 420 })
    await R.hold(0.9)
    await R.go(0.6, { to: R.btn('Post as free agent') })
    await R.click()
    await R.paint({ msgs: [{ p: bot.lfgPost() }] })
    R.cut()
    R.caption(n, 'Captains can invite you from there', 'The post shows on the website too', 'd')
    await R.go(0.4, { to: [1090, 330] })
    await R.hold(2)
  },
  async recruiting(R, n) {
    S.season = 'signups'
    await R.start('2027-01-04T18:10:00-05:00', 3)
    R.caption(n, 'Look for teams that need you', 'Teams recruiting is next to Free Agents', 'w')
    await R.visit('/teams-recruiting')
    await R.hold(0.6)
    const b = R.btn(/interested in Grave Shift/)
    await R.go(0.9, { show: [b, { z: 1.4, dx: 120, dy: -60 }], to: b })
    await R.hold(0.5)
    await R.click()
    R.caption(n, 'The captains get a ping', 'If it fits, they send you an invite', 'w')
    await R.hold(1.8)
  },
  async inviteDm(R, n) {
    S.season = 'signups'
    await R.start('2027-01-04T20:00:00-05:00', 3)
    R.caption(n, 'Accept your invite', 'The bot sends you a DM as soon as a captain invites you', 'd')
    await R.discord({ me: 'Kestrel', dm: true, chan: 'Hell Sent League', chans: [['Direct Messages', ['Hell Sent League']]], msgs: [{ p: bot.invite() }] })
    R.chat()
    Object.assign(R.cur, { x: 1050, y: 420 })
    await R.hold(1.4)
    await R.go(0.7, { to: R.btn('Accept') })
    await R.click()
    await R.paint({ msgs: [{ p: bot.inviteAccepted() }] })
    await R.go(0.4, { to: [1050, 420] })
    await R.hold(1.4)
  },
  async inviteSite(R, n) {
    Object.assign(S, { season: 'signups', invited: true })
    await R.start('2027-01-04T20:00:00-05:00', 3)
    R.caption(n, 'Or accept it on your profile', 'Invites last 7 days', 'w')
    await R.visit('/profile')
    const b = R.btn(/^Accept invite from Grave Shift/)
    await R.focus(b, { z: 1.25, dx: -260 })
    await R.hold(0.7)
    await R.go(0.7, { to: b })
    await R.click()
    await R.settle(800)
    R.caption('done', "You're on the team", 'Your Discord role and team channel come by themselves', 'w')
    await R.visit('/my-team')
    R.cut()
    R.view(640, 304, 1)
    await R.go(0.5, { to: [900, 520] })
    await R.hold(0.6)
    await R.go(1, { show: [R.page.getByRole('heading', { name: 'Players', exact: true }), { z: 1.25, top: true, dx: 280 }] })
    await R.hold(1.2)
  },

  // ---- Set a match time ------------------------------------------------------------------------
  async poll(R, n) {
    await R.start(TUESDAY)
    R.caption(n, 'Tick when you can play', 'Every player can. It helps the captains find a time', 'w')
    await R.visit(`/matches/${MATCH}`)
    const card = R.page.locator('#availability')
    await R.focus(card, { z: 1.3, top: true })
    Object.assign(R.cur, { x: 980, y: 480 })
    await R.hold(0.7)
    await R.go(0.6, { to: card.getByRole('button', { name: /^Thursday/ }) })
    await R.click()
    await R.hold(0.3)
    for (const h of [/^8:00\s?PM/, /^9:00\s?PM/]) {
      const b = card.getByRole('button', { name: h })
      await R.go(0.5, { to: b })
      await R.click()
      await R.hold(0.2)
    }
    await R.hold(0.6)
    R.caption(n, 'See what works for both teams', 'Optional: it never sets the time by itself', 'w')
    const best = card.getByRole('heading', { name: 'Best times' })
    await R.go(0.8, { show: [best, { z: 1.3 }], to: card.getByRole('button', { name: 'Propose' }).first() })
    await R.hold(1.5)
  },
  async propose(R, n) {
    await R.start(TUESDAY)
    R.caption(n, 'Propose a match time', 'A captain, co-captain or manager does this', 'w')
    await R.visit(`/matches/${MATCH}`)
    const open = R.btn('Propose a time')
    await R.focus(R.page.locator('#match-time'), { z: 1.35, top: true })
    await R.hold(0.6)
    await R.go(0.6, { to: open })
    await R.click()
    await R.settle(250)
    const pick = R.page.getByRole('group', { name: /Start time/ }).first()
    await R.focus(pick, { z: 1.35, top: true })
    R.cut()
    R.caption(n, 'Pick a day and a time', 'At least 5 hours away, by Sunday 7 PM ET', 'w')
    for (const l of [/Thursday/, /^9 (AM|PM)$/, 'PM']) {
      const r = R.page.getByRole('radio', { name: l, exact: typeof l === 'string' }).locator('..')
      await R.go(0.45, { to: r })
      await R.click()
      await R.hold(0.15)
    }
    await R.hold(0.4)
    await R.go(0.7, { to: R.page.locator('#match-time form button[type=submit]') })
    await R.click()
    await R.settle(300)
    await R.focus(R.page.locator('#match-time'), { z: 1.35, top: true })
    R.cut()
    await R.hold(1.3)
  },
  async scheduleCommand(R, n) {
    await R.start('2027-02-02T18:05:00-05:00')
    R.caption(n, 'Or use /schedule', 'Type it in your match channel', 'd')
    await R.discord(room({ msgs: [{ p: bot.intro(), at: Date.parse('2027-02-01T05:00:00Z') }] }))
    R.chat()
    Object.assign(R.cur, { x: 1000, y: 430 })
    await R.hold(0.4)
    await slash(R, 'schedule', [[['day', 'Thu']], [['day', 'Thu, Feb 4']], [['day', 'Thu, Feb 4'], ['time', '9']], [['day', 'Thu, Feb 4'], ['time', '9:00 PM ET']]])
    await R.hold(0.5)
    await R.paint({ input: null, msgs: [{ p: bot.proposal('pending') }] })
    await R.hold(1.3)
  },
  async acceptTime(R, n) {
    await R.start('2027-02-02T18:20:00-05:00')
    R.caption(n, 'The other captain accepts', 'In Discord or on the match page', 'd')
    await R.discord(room({ me: 'Sable', msgs: [{ p: bot.proposal('pending') }] }))
    R.chat()
    Object.assign(R.cur, { x: 1000, y: 430 })
    await R.hold(0.6)
    await R.go(0.7, { to: R.btn('Accept') })
    await R.click()
    await R.paint({ msgs: [{ p: bot.proposal('accepted') }, { p: bot.timeSet() }] })
    R.caption(n, 'Your match time is set', 'The first match to take a time gets it, league-wide', 'd')
    await R.go(0.5, { to: [1090, 330] })
    await R.hold(1.9)
  },
  async deadline(R, n) {
    await R.start('2027-02-03T10:00:00-05:00')
    R.caption(n, 'Agree by Wednesday, 5 PM ET', 'The bot reminds you the day before and on the day', 'd')
    await R.discord(room({ msgs: [{ p: bot.agreeReminder() }] }))
    R.chat()
    Object.assign(R.cur, { x: 1090, y: 330 })
    await R.hold(2.4)
    Object.assign(S, { at: AGREED, bystaff: true })
    await R.start('2027-02-03T19:00:00-05:00')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#match-time'), { z: 1.4, top: true })
    R.cut()
    R.caption(n, 'No time by then? Staff pick it', 'Only Staff can change it after that', 'w')
    Object.assign(R.cur, { x: 1000, y: 480 })
    await R.hold(2.6)
  },

  // ---- Check in --------------------------------------------------------------------------------
  async checkin(R, n) {
    S.at = AGREED
    teamIn(2, 5, 6)
    await R.start('2027-02-02T18:30:00-05:00')
    R.caption(n, 'Check in for yourself', 'It opens as soon as your match has a time', 'd')
    await R.discord(room({ msgs: [{ p: bot.checkin() }] }))
    R.chat()
    Object.assign(R.cur, { x: 1050, y: 360 })
    await R.hold(1)
    await R.go(0.6, { to: R.btn('Check in') })
    await R.click()
    teamIn(1)
    await R.paint({ msgs: [{ p: bot.checkin() }, eph(bot.checkinReply(true, 2))] })
    await R.go(0.4, { to: [1090, 330] })
    await R.hold(1)
    teamIn(3, 4, 7, 8)
    await R.paint({ msgs: [{ p: bot.checkin() }] })
    R.cut()
    R.caption(n, 'Each team needs 4', 'Only players who checked in can play', 'd')
    await R.hold(2)
  },
  async checkinSite(R, n) {
    S.at = AGREED
    teamIn(2, 3, 5, 6)
    await R.start('2027-02-02T18:30:00-05:00')
    R.caption(n, 'Or check in on the match page', 'Any time before the match starts', 'w')
    await R.visit(`/matches/${MATCH}`)
    const card = R.page.locator('#check-in')
    await R.focus(card, { z: 1.35, top: true })
    await R.hold(0.8)
    await R.go(0.6, { to: card.getByRole('button', { name: 'Check in' }) })
    await R.click()
    await R.settle(300)
    await R.focus(card, { z: 1.35, top: true })
    R.cut()
    await R.hold(1.6)
  },
  async cantPlay(R, n) {
    S.at = AGREED
    teamIn(1, 2, 3, 4, 5, 6)
    await R.start('2027-02-03T18:30:00-05:00')
    R.caption(n, "Plans changed? Press I can't play", 'Do it early, so your captain can find a sub', 'w')
    await R.visit(`/matches/${MATCH}`)
    const card = R.page.locator('#check-in')
    await R.focus(card, { z: 1.35, top: true })
    await R.hold(0.6)
    await R.go(0.6, { to: card.getByRole('button', { name: /can.t play/ }) })
    await R.click()
    await R.settle(300)
    await R.focus(card, { z: 1.35, top: true })
    R.cut()
    await R.hold(1.6)
  },
  async checkinReminder(R, n) {
    S.at = AGREED
    teamIn(1, 2)
    await R.start('2027-02-04T20:00:00-05:00')
    R.caption(n, 'The bot reminds your team', '24 hours and 1 hour before, if you’re short of 4', 'd')
    await R.discord(room({ chan: TEAM, msgs: [{ p: bot.checkinReminder() }] }))
    R.chat()
    Object.assign(R.cur, { x: 1090, y: 330 })
    await R.hold(2.8)
  },

  // ---- Map veto --------------------------------------------------------------------------------
  async vetoStart(R, n) {
    S.at = AGREED
    startVeto()
    await R.start('2027-02-02T18:31:00-05:00')
    S.veto.turn_started_at = new Date(S.t).toISOString()
    R.caption(n, 'The veto opens with your time', 'Early on, a coin flip decides who chooses Team A or B', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    await R.hold(1.3)
    await R.go(0.6, { to: R.btn(/^Team A/) })
    await R.click()
    await R.hold(0.4)
    await R.go(0.5, { to: R.btn('Be Team A') })
    await R.click()
    await R.hold(1)
  },
  async vetoTurns(R, n) {
    S.at = AGREED
    await R.start('2027-02-02T18:35:00-05:00')
    runVeto(1)
    R.caption(n, 'Ban and pick maps', 'Hardpoint first, then Search & Destroy, then Hijack', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    const map = (m) => R.page.locator('#veto').getByRole('button', { name: new RegExp(`^${m}`) })
    await R.hold(0.9)
    await R.go(0.5, { to: map('Rooftops') })
    await R.click()
    await R.hold(0.2)
    await R.go(0.5, { to: R.btn('Ban Rooftops') })
    await R.click()
    await R.hold(1)
    playVeto('Lithium', 6)
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    R.cut()
    R.caption(n, 'Take turns', 'Captains, co-captains and managers can do it', 'w')
    await R.hold(0.5)
    await R.go(0.5, { to: map('Sentry') })
    await R.click()
    await R.hold(0.2)
    await R.go(0.5, { to: R.btn('Pick Sentry') })
    await R.click()
    await R.hold(1.1)
  },
  async vetoSide(R, n) {
    S.at = AGREED
    await R.start('2027-02-02T19:10:00-05:00')
    runVeto(6)
    R.caption(n, 'Choose your side', 'When they pick a map, you choose Team 1 or Team 2', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    await R.hold(0.8)
    await R.go(0.5, { to: R.page.locator('#veto').getByRole('button', { name: /^Team 1/ }) })
    await R.click()
    await R.hold(0.2)
    await R.go(0.5, { to: R.btn('Play as Team 1') })
    await R.click()
    await R.hold(1.1)
  },
  async vetoDiscord(R, n) {
    S.at = AGREED
    await R.start('2027-02-02T19:40:00-05:00')
    runVeto(8)
    R.caption(n, 'Or do it in Discord', 'Same veto, same turns. Use the buttons', 'd')
    await R.discord(room({ msgs: [{ p: bot.veto() }, { p: bot.vetoPing() }] }))
    R.chat(1.25)
    Object.assign(R.cur, { x: 1060, y: 360 })
    await R.hold(1.2)
    await R.go(0.6, { to: R.btn('Ban Coal').first() })
    await R.click()
    playVeto('Coal', 4)
    await R.paint({ msgs: [{ p: bot.veto() }, eph(bot.notice('Saved.', 'success'))] })
    await R.hold(1.5)
  },
  async vetoCutoff(R, n) {
    S.at = AGREED
    await R.start('2027-02-03T12:00:00-05:00')
    runVeto(11)
    Object.assign(S.veto, { away_seconds: 5400, turn_started_at: new Date(S.t - 25 * 60_000).toISOString() })
    R.caption(n, 'Finish 8 hours before the match', 'There’s no clock per turn, but your turn time adds up', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    Object.assign(R.cur, { x: 1100, y: 470 })
    await R.hold(2.2)
    R.caption(n, 'Don’t run out of time', 'The team that used more turn time loses its turns', 'w')
    await R.hold(2.2)
  },
  async vetoDone(R, n) {
    S.at = AGREED
    await R.start('2027-02-03T13:00:00-05:00')
    runVeto()
    R.caption(n, 'The maps are set', 'The last Hijack map left is map 3', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.locator('#veto'), { z: 1, top: true })
    Object.assign(R.cur, { x: 1180, y: 560 })
    await R.hold(2)
    R.caption(n, 'Play these maps and sides', 'The list is posted in Discord and on your match page', 'd')
    await R.discord(room({ msgs: [{ p: bot.veto() }] }))
    R.cut()
    R.chat(1.25)
    Object.assign(R.cur, { x: 1090, y: 330 })
    await R.hold(2.4)
  },

  // ---- Report your scores ----------------------------------------------------------------------
  async report(R, n, fixed) {
    S.at = AGREED
    teamIn(1, 2, 3, 4, 5, 6, 7, 8)
    series()
    let k = n
    const next = () => (fixed ? n : ++k)
    await R.start('2027-02-04T22:25:00-05:00')
    R.caption(k, 'Report your scores', 'Both captains do this after the match', 'w')
    await R.visit(`/matches/${MATCH}`)
    const link = R.page.getByRole('link', { name: 'Report this match' })
    await R.focus(link, { z: 1.3 })
    await R.hold(0.6)
    await R.follow(link)
    const input = (i) => R.page.locator('input[inputmode=numeric]').nth(i)
    const map = (i) => R.page.getByRole('heading', { name: new RegExp(`^Map ${i}`) })
    await R.focus(map(1), { z: 1, top: true, dx: 300 })
    R.view(640, 304, 1)
    R.cut()
    R.caption(next(), 'Enter the final score of each map', 'The maps are already filled in from your veto', 'w')
    Object.assign(R.cur, { x: 700, y: 300 })
    await R.hold(0.5)
    const score = async (i, text) => {
      await R.go(0.35, { to: input(i) })
      await R.click()
      await R.type(text)
    }
    await score(0, '250')
    await score(1, '187')
    await R.hold(0.3)
    R.caption(next(), 'Add your screenshots', 'Optional, but they settle disputes fast', 'w')
    const shot = async (i, file) => {
      await R.go(0.45, { to: R.btn('Choose files').nth(i) })
      await R.tap()
      await R.page.locator('input[type=file]').nth(i).setInputFiles(art(file))
      await R.settle(300)
    }
    await shot(0, 'board1.png')
    await R.hold(0.9)
    const to = async (i) => {
      const a = await R.aim(map(i), { z: 1, top: true })
      await R.go(0.7, { scroll: a.scroll, to: [700, 300] })
    }
    await to(2)
    await score(2, '6')
    await score(3, '3')
    await shot(1, 'board2.png')
    await R.hold(0.4)
    await to(3)
    await score(4, '300')
    await score(5, '214')
    R.caption(next(), 'Check it and submit', 'You can fix it until the result is confirmed', 'w')
    await R.hold(1)
    await R.go(0.5, { to: R.btn('Submit report') })
    await R.hold(0.3)
    await R.click(false)
    await R.page.mouse.up()
    await R.settle(1500)
    const card = R.page.getByRole('heading', { name: 'Match reports' })
    R.caption(k, 'Report sent', 'Now the other captain reports too', 'w')
    if (await card.count()) await R.focus(card, { z: 1.2, top: true, dx: 200 })
    else {
      await R.scrollTo(0)
      R.view(640, 304, 1)
    }
    R.cut()
    await R.hold(2)
  },
  async reportDiscord(R, n) {
    S.at = AGREED
    series()
    await R.start('2027-02-04T22:25:00-05:00')
    R.caption(n, 'Or use /report in Discord', 'Screenshots are optional here too', 'd')
    await R.discord(room({ msgs: [{ p: bot.veto(), at: Date.parse('2027-02-03T18:00:00Z') }] }))
    R.chat()
    Object.assign(R.cur, { x: 1050, y: 380 })
    await R.hold(0.3)
    const m = ['match', 'Week 1 vs CLD']
    await slash(R, 'report', [[m], [m, ['shot1', 'map1.png']], [m, ['shot1', 'map1.png'], ['shot2', 'map2.png']]])
    await R.hold(0.3)
    R.caption(n, 'Type the score of each map', 'In the order the label shows. Skip maps you didn’t play', 'd')
    await R.paint({ input: null, modal: bot.reportModal() })
    R.cut()
    R.view(640, 304, 1.05)
    Object.assign(R.cur, { x: 860, y: 200 })
    await R.hold(0.6)
    for (const [i, v] of ['250-187', '6-3', '300-214'].entries()) {
      await R.go(0.35, { to: R.page.locator(`#map${i + 1}`) })
      await R.click()
      await R.type(v, 1)
    }
    await R.go(0.5, { to: R.btn('Submit') })
    await R.click()
    await R.paint({ modal: null, msgs: [{ eph: true, used: ['Marrow', 'report'], p: bot.reported() }] })
    R.caption(n, 'Report sent', 'Now the other captain reports too', 'd')
    R.cut()
    R.chat(1.25)
    await R.go(0.4, { to: [1090, 330] })
    await R.hold(2)
  },
  async confirmed(R) {
    S.at = AGREED
    runVeto()
    Object.assign(S, { maps: played, status: 'confirmed', mine: '2027-02-05T03:30:00Z', theirs: '2027-02-05T03:35:00Z' })
    await R.start('2027-02-04T22:40:00-05:00')
    R.caption('done', 'Scores match? You’re done', 'The result and standings update by themselves', 'w')
    await R.visit(`/matches/${MATCH}`)
    Object.assign(R.cur, { x: 1150, y: 560 })
    await R.hold(0.5)
    await R.go(0.9, { cam: [640, 200, 1.35] })
    await R.hold(1.2)
    R.caption('done', 'Scores match? You’re done', 'It’s posted in #results too', 'd')
    await R.discord(room({ chan: 'results', msgs: [{ p: bot.result(played) }] }))
    R.cut()
    R.chat()
    Object.assign(R.cur, { x: 1090, y: 330 })
    await R.hold(2)
  },
  async mismatch(R, n) {
    S.at = AGREED
    runVeto()
    Object.assign(S, {
      status: 'disputed', mine: '2027-02-05T03:30:00Z', theirs: '2027-02-05T03:35:00Z',
      mismatches: [{ map_number: 2, kind: 'map_score', field: 'away_score', player: null, resolved: false }],
    })
    await R.start('2027-02-04T22:40:00-05:00')
    R.caption(n, 'Scores don’t match?', 'You both see which map is different', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.getByRole('heading', { name: 'Match reports' }), { z: 1.35, top: true, dx: 200 })
    await R.hold(1.8)
    R.caption(n, 'Check yours and send it again', 'Staff step in if you can’t agree', 'w')
    await R.go(0.7, { to: R.page.getByRole('link', { name: 'Update your report' }) })
    await R.hold(1.6)
  },
  async lone(R, n) {
    Object.assign(S, { at: AGREED, status: 'awaiting_reports', mine: '2027-02-05T03:30:00Z' })
    runVeto()
    await R.start('2027-02-05T18:00:00-05:00')
    R.caption(n, 'They never report?', '24 hours after the match, your report counts by itself', 'w')
    await R.visit(`/matches/${MATCH}`)
    await R.focus(R.page.getByRole('heading', { name: 'Match reports' }), { z: 1.35, top: true, dx: 200 })
    Object.assign(R.cur, { x: 1000, y: 480 })
    await R.hold(2.8)
  },

  // ---- No-shows and disputes -------------------------------------------------------------------
  async noShow(R, n) {
    S.at = AGREED
    teamIn(1, 2, 3, 4, 5)
    await R.start('2027-02-04T21:16:00-05:00')
    R.caption(n, 'The other team isn’t there?', '15 minutes after the start, report a no-show', 'd')
    await R.discord(room({ msgs: [{ p: bot.noShowPrompt(), at: Date.parse('2027-02-05T02:10:00Z') }] }))
    R.chat()
    Object.assign(R.cur, { x: 1050, y: 380 })
    await R.hold(1.4)
    await R.go(0.6, { to: R.btn('Report a no-show') })
    await R.click()
    await R.paint({ msgs: [{ p: bot.noShowPrompt(), at: Date.parse('2027-02-05T02:10:00Z') }, eph(bot.noShowConfirm())] })
    R.caption(n, 'Confirm it', 'Your team needs 4 players checked in', 'd')
    await R.hold(1.3)
    await R.go(0.6, { to: R.page.locator('.eph button').first() })
    await R.click()
    await R.paint({ msgs: [{ p: bot.noShowNotice() }] })
    R.cut()
    R.caption(n, 'You win by forfeit', 'Only Staff can overturn it. After an hour, ask Staff', 'd')
    await R.go(0.4, { to: [1090, 330] })
    await R.hold(2)
  },
  async noShowSite(R, n) {
    Object.assign(S, { at: AGREED, reportable: true })
    teamIn(1, 2, 3, 4, 5)
    runVeto()
    await R.start('2027-02-04T21:16:00-05:00')
    R.caption(n, 'Or report it on the match page', 'You have until 1 hour after the start', 'w')
    await R.visit(`/matches/${MATCH}`)
    const card = R.page.locator('#no-show')
    await R.focus(card, { z: 1.35, top: true })
    await R.hold(0.8)
    await R.go(0.6, { to: card.getByRole('button', { name: 'Report a no-show' }) })
    await R.hold(1.4)
  },
  async dispute(R, n) {
    S.at = AGREED
    runVeto()
    Object.assign(S, { maps: played, status: 'confirmed', mine: '2027-02-05T03:30:00Z', theirs: '2027-02-05T03:35:00Z' })
    await R.start('2027-02-04T23:00:00-05:00')
    R.caption(n, 'Something wrong? Open a dispute', 'Captains can, within 24 hours of the match', 'w')
    await R.visit(`/matches/${MATCH}`)
    const open = R.btn('Open a dispute')
    await R.focus(open, { z: 1.2 })
    await R.hold(0.6)
    await R.go(0.6, { to: open })
    await R.click()
    await R.settle(400)
    const dialog = R.page.locator('dialog[open]')
    await R.focus(dialog, { z: 1.15 })
    R.cut()
    const about = dialog.locator('select')
    await R.go(0.6, { to: about })
    await R.tap()
    await about.selectOption('conduct')
    await R.hold(0.3)
    R.caption(n + 1, 'Say what happened', 'Name the map, the time and who was involved', 'w')
    await R.go(0.4, { to: dialog.locator('textarea') })
    await R.click()
    await R.type('Map 2, around 9:40 PM: a player who wasn’t checked in joined.', 1)
    R.caption(n + 2, 'Add your proof', 'Screenshots and clip links stay private', 'w')
    await R.go(0.6, { to: dialog.getByLabel('Add evidence screenshots') })
    await R.hold(0.2)
    await dialog.getByLabel('Add evidence screenshots').setInputFiles(art('board2.png'))
    await R.hold(0.6)
    await R.go(0.5, { to: dialog.getByLabel('Link 1', { exact: true }) })
    await R.click()
    await R.type('https://youtu.be/clip', 1)
    // The button is below the edge of the pop-up, which scrolls by itself.
    for (let i = 0; i < 10; i++) {
      await dialog.evaluate((e) => e.scrollBy({ top: 30, behavior: 'instant' }))
      await R.hold(0.03)
    }
    await R.go(0.7, { to: dialog.getByRole('button', { name: 'Open dispute' }) })
    await R.hold(0.3)
    await R.click()
    await R.settle(900)
    const card = R.page.getByRole('heading', { name: 'Under review' })
    await R.focus(card, { z: 1.25, top: true, dx: 160 })
    R.cut()
    R.caption(n + 2, 'The match is under review', 'The result is on hold until Staff decide', 'w')
    await R.hold(1.8)
  },
  async disputeDiscord(R, n) {
    await R.start('2027-02-04T23:05:00-05:00')
    R.caption(n, 'Or use /dispute in Discord', 'Pick the match and the reason', 'd')
    await R.discord(room({ msgs: [{ p: bot.result(played) }], chan: TEAM }))
    R.chat()
    Object.assign(R.cur, { x: 1050, y: 380 })
    const m = ['match', 'Week 1 vs CLD']
    await slash(R, 'dispute', [[m], [m, ['reason', 'Conduct']], [m, ['reason', 'Conduct'], ['evidence', 'clip.png']]])
    await R.hold(0.6)
    R.caption(n, 'You get a private thread', 'Both captains and Staff talk it through there', 'd')
    await R.discord(room({ chan: 'disputes', chans: [LEAGUE, ['Support', ['disputes', bot.THREAD]]], msgs: [{ p: bot.disputeOpened() }] }))
    await R.paint({ chan: bot.THREAD })
    R.cut()
    R.chat(1.25)
    await R.hold(2.6)
    await R.paint({ msgs: [{ p: bot.disputeOpened() }, { p: bot.disputeResolved() }] })
    R.cut()
    R.caption('done', 'Staff decide', 'Their decision is final, and posted for both teams', 'd')
    await R.hold(2.4)
  },
}

/** The team being made in "create a team", with `n` players on it. */
function ownTeam(n) {
  S.season = 'signups'
  S.team = { ...HOME, status: 'pending', season: undefined, division: undefined, members: undefined }
  S.roster = Array.from({ length: n }, (_, i) => i + 1)
}
