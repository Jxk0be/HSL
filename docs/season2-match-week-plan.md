# Season 2 match week: scheduling, check-in, veto, no-shows (plan)

> **Published Dec 22, 2026.** The live rules are in `rules/rulebook.md`; the rule text here is history. See `docs/season2-release/README.md`.

Planned with the owner on Dec 22, 2026. **Sections 1 (scheduling) and 5 (rule-change posts) are built.** Regular season only; playoff items are parked at the end.
"Staff" means Admin and Staff. All times are Eastern. Items marked *(suggested)* were proposed to the owner and not objected to.

Season 2 is in signups with no matches created, so nothing already scheduled changes.
This replaces the start time, timers and Hijack order in `docs/map-veto-plan.md`, and its rule text for 7.2 and 7.7 to 7.12.

## 1. Scheduling: BUILT Dec 22, 2026

How it works: "Match week scheduling" in `CLAUDE.md`. One addition: Staff can confirm any overlap except two matches of the **same team**
within 2 hours, which is always refused. The rule text (section 6) isn't published yet.

- Regular-season matches are **best of 5**: Hardpoint, S&D, Hijack, Hardpoint, S&D. Preseason too *(suggested)*.
- Captains agree on a time with `/schedule` or on the match page until **Wednesday 5 PM** of the match's week.
- A time must be **at least 5 hours away** (today: 1 hour) and start by Sunday 7 PM.
- **No overlaps:** start times are at least **2 hours apart across both divisions** (today: 1 hour, a team's own matches only).
  The first accepted time gets the slot. Clashing proposals close, and those captains are pinged to pick again.
- Until Wednesday 5 PM both teams can agree to move their time. After that only Staff can *(suggested)*.
- Reminders on Tuesday and Wednesday morning for matches with no time.
- **At the deadline:** waiting proposals close, and the bot posts one list in #admin-only with a Staff ping. The Control center
  overview shows "Needs a time from Staff", linked to the scheduling desk.
- **Desk:** shows the week's open slots, plus times the teams proposed or marked as available. An overlap, or a time under
  5 hours away, shows a warning naming the clash. Staff can confirm anyway, and the audit log records it.
- **A time set by Staff is locked**, even before Wednesday. `/schedule` and `/reschedule` say only Staff can change it.
- Not agreeing on a time is no longer a forfeit.
- Capacity: about 25 slots a week (weekdays 6, 8 and 10 PM, Saturday noon to 10 PM, Sunday noon to 6 PM). Two full divisions
  of 16 would need 32.

## 2. Check-in: BUILT Dec 22, 2026

- Opens as soon as the match has a time, in the matchup channel and on the match page.
- **Every player checks in for themselves.** At least 4 per team; the whole roster can. Only checked-in players may play or
  sub in that series.
- Closes at the match time. After that Staff can add someone, with a reason.
- An emergency sub who accepted and was approved counts as checked in.
- A new match time clears check-ins, and the players are asked again.
- Teams under 4 are reminded 24 hours and 1 hour before.
- The caster's stat sheet flags a player who didn't check in and tells Staff.

## 3. Map veto: BUILT Dec 22, 2026

- Opens as soon as the match has a time. It doesn't wait for check-in.
- **Team A or B:** the higher seed in the division chooses, once both teams have played a counted match. Before that a coin
  flip decides who chooses. Seeds are fixed when the veto opens.
- **Order (official CDL best of 5):**
  - Hardpoint: A bans, B bans, A picks map 1, B side, B picks map 4, A side
  - S&D: B bans, A bans, B picks map 2, A side, A picks map 5, B side
  - Hijack: A bans, B bans, the last map is map 3, B side (needs exactly 3 Hijack maps in the pool)
- Captain and co-captain are pinged on each turn, with one reminder after 12 hours.
- **Cutoff: 8 hours before the match.** If the time was set less than 16 hours ahead, it's halfway between then and the match.
- **Stalling:** each team's total turn time is counted and shown. At the cutoff the team that used more loses control. The
  other captain picks every map and side that's left. Remaining bans are skipped, finished steps stay, and banned or already
  picked maps can't be chosen again in that mode. An exact tie goes against the team whose turn it is.
- Settled while building: a time set less than an hour ahead leaves until halfway to the match for everything, and a veto that
  Staff start over in the last hour has a short clock per turn.
- Both captains are warned 24 hours and 2 hours before the cutoff, when there's that much time.
- Anything still open **30 minutes before the match** is random.
- If the match moves, the veto is kept and the cutoff follows the new time, unless control has already passed.

## 4. No-shows: BUILT Dec 22, 2026

Added while building: reports close 1 hour after the start (later no-shows go to Staff), and an overturned no-show can't be
reported again for the same match time.

- From 15 minutes after the start, a captain with 4 players checked in can report the other team as a no-show: a button in the
  matchup channel, a bot command, or the match page. Refused once anything is scored.
- It's a 0-3 series forfeit right away and counts toward the 2-forfeit limit. The other team and Staff are pinged.
- Staff can overturn it, which also takes the forfeit off the count.

## 5. Rule changes posted in Discord: BUILT Dec 22, 2026

- A new "Recent changes" entry in `rules/rulebook.md` is posted in **#announcements** with **@everyone** and links to each rule,
  within about 5 minutes of going live. One post and one ping per release. How it works: "Rules page" in `CLAUDE.md`.
- Rewording an announced entry doesn't ping again. If rule text changes with no new entry, only Staff are told, in #admin-only.
- **#rules** (built Dec 22, 2026): the bot posts the summary from `rules/discord-summary.md` and edits it with each release. The
  owner sets the channel in Admin → Discord and deletes the hand-pasted messages once.

## 6. Rulebook text (draft)

Publish together with the feature, never before it. The Season 2 text in `docs/season2-rulebook-draft.md` still has to go in too;
one release means one @everyone.

- **4.1** Only players who checked in for a match can play in it (7.2). Subs can be swapped in only between maps, never during one.
- **5.3** Every regular-season match is a best-of-5 series: the first team to win 3 maps wins. *(Playoff sentences unchanged for
  now.)* The maps and sides are chosen in the map veto (7.7).
- **6.1** ... captains must agree on a time by **Wednesday at 5:00 PM Eastern** of the match's week, and the match must start by
  Sunday at 7:00 PM Eastern.
- **6.4** A proposed time must be at least 5 hours away, in the match's week and no later than Sunday at 7:00 PM Eastern. League
  matches must start at least 2 hours apart, across both divisions. The first time both teams accept gets the slot; other
  proposals too close to it are closed, and those teams propose a new time.
- **6.5** Until Wednesday at 5:00 PM Eastern, an agreed time can be moved with a new proposal the other team accepts. After that,
  only staff can move it.
- **6.6** If no time is agreed by Wednesday at 5:00 PM Eastern, staff set the time. Both teams must play at that time.
- **6.7** Only staff can change a time that staff set. Staff may also move a match when something outside the teams' control gets
  in the way, and may allow exceptions to 6.4.
- **7.2** Check-in opens as soon as a match has a time. Every player checks in for themselves, and each team needs at least 4.
  Check-in closes at the match time; after that only staff can add a player. Only players who checked in can play. If the match
  moves, players check in again. An approved emergency sub counts as checked in.
- **7.3** If a team isn't ready 15 minutes after the match time, the other team, with 4 players checked in, may report a no-show
  until 1 hour after the match time and wins the series by forfeit. After that, staff decide. Staff can overturn it. In the playoffs, staff record no-shows.
- **7.7** Map veto. It opens as soon as a match has a time and is run by each team's captain, co-captain or manager on the website
  or in Discord.
- **7.8** The higher seed chooses to be Team A or Team B. Until both teams have played a match that counts, a coin flip decides
  who chooses.
- **7.9** Teams take turns in the order on the Map pool page.
- **7.10** The veto must be finished 8 hours before the match. If the time was set less than 16 hours ahead, it must be finished by
  halfway between then and the match.
- **7.11** If it isn't, the team that has used more time on its turns loses its remaining turns, and the other team chooses every
  map and side that's left. Anything not chosen 30 minutes before the match is chosen at random.
- **7.12** The result is final. Only staff can change it, and every change is in the public audit log.
- **8.2** Regular season (best-of-5, CDL order): Hardpoint, Search and Destroy, Hijack, Hardpoint, Search and Destroy.
- **9.1** Captains report the final score of every map played (the maps come from the veto).
- **12.2** Remove "Forfeits for not scheduling a match (6.6) count."; no-shows (7.3) count.
- **14.2** Every change is announced in Discord to everyone, and the website shows the date of the latest change.

Also update: the check-in question in the team application quiz (`QUIZ` in `lib/teamApplication.ts`: "exactly 4" is only right
under the old 7.2), #start-here in `docs/discord-server-text.md`, the #rules summary in `rules/discord-summary.md`, the bot guides (`_shared/help.ts`), the best-of-3 copy on the
site, and `CLAUDE.md`.

## 7. Build order

1. **Done:** best of 5, the overlap rule, 5 hours' notice, the Wednesday deadline, the Staff lock, the desk and the overview
2. **Done:** player check-in.
3. **Done:** the early veto, the Hijack order, the cutoff and turn time
4. **Done:** no-show reports
5. **Done:** the bot-run #rules summary
6. Publish all the rule text at once, then play one full test match in Discord before week 1

## Later: playoffs (parked by the owner, Dec 22, 2026)

Decide these before Season 2's playoffs. Until then the playoff rules and code stay as they are.

- **Quarterfinals become best of 5** (owner decision, not built). Needs 5.3, 5.8, 8.2, the bracket slots and the veto order.
- The 8-hour cutoff can't work for semifinals and finals, which start right after the round before. Suggested: a live veto with
  60 seconds a turn for those rounds, and the regular-season system for quarterfinals.
- Best of 5, best of 5, then best of 7 is roughly 6 hours. From 8:30 PM it could end around 2:30 AM. Suggested: start around
  5 PM. The alternative is two nights, which the bracket doesn't support today.
- Both divisions play on the same night, so playoff matches must be exempt from the overlap rule.
- No-shows in the playoffs are left to Staff, since a forfeit moves the bracket at once *(suggested)*.
