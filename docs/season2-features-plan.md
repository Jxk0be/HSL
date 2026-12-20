# Season 2 features (plan)

Written Dec 19, 2026. Every section is built (the same day; not deployed before Season 1's final). The owner picked these features that day; everything marked **Default** is a
suggestion to confirm before its step is built. Nothing ships before Season 1's final is settled.

Related: `after-season1-playoffs.md` (closing Season 1 and the rest of the divisions work), `season2-divisions-plan.md`,
`map-veto-plan.md`.

## Build order

| # | What | Needed by |
|---|---|---|
| 1 | Faster first load | Any time |
| 2 | Bring your team back | Season 2 signups |
| 3 | Discord division roles | Season 2 signups |
| 4 | Season awards | Soon, while Season 1 is fresh |
| 5 | Bot commands: `/team`, `/next`, `/bracket`, `/compare` | Any time |
| 6 | Map veto | Season 2 preseason |
| 7 | Availability poll | Season 2 week 1 |
| 8 | Weekly recap post | Season 2 week 1 |

Not picked, but still required: **playoffs and champions per division** (`after-season1-playoffs.md`, section 2). With two
divisions, Season 2 can't run its playoffs or end without it. It can wait until the regular season is under way.

## 1. Faster first load (BUILT Dec 19, 2026)

Both fixes below, plus one shared request for the running season, an early connection to the database, and Rosters loading its
records alongside the teams. Cold loads of the production build against the live database, signed out, phone-like
connections (median of 3):

| Page | Connection | Data ready, before → after | Page visible, before → after |
|---|---|---|---|
| Home | fast (150 ms) | 1.87 → 1.49 s | 2.08 → 1.97 s |
| Leaderboard | fast | 1.70 → 1.53 s | 1.97 → 1.96 s |
| Rosters | fast | 1.57 → 1.28 s | 1.98 → 1.97 s |
| Home | slow (350 ms) | 3.54 → 2.83 s | 3.75 → 3.05 s |
| Leaderboard | slow | 3.19 → 2.92 s | 3.37 → 3.11 s |

These were timed with the loading cartoon's old 1 second minimum (`MIN_COVER_MS`), which the owner then cut to 0.4 seconds
(Dec 19, 2026), because on a fast connection it decided when the page
showed, not the data.


Measured on the live site, Dec 19, 2026 (signed out, one load): `/leaderboard` had its data in about 2.7 seconds. The
12 seconds in the older notes was the dev server; that slowness wasn't reproduced live.

- The first page waits for `auth.init()` (`auth.ready`), which waits for two season rank rules (`crimson_tier_required`,
  `iridescent_exception_required`). No page starts loading until they answer: about 0.7 seconds in that load, on every
  page. Load them without holding up the page. Check `AccountNotice`, `ProfileForm` and the `player: true` route check,
  which read them, so nobody sees a wrong notice or is turned away meanwhile.
- The Leaderboard also waits for Hall of Champions and the team standings before showing Players. Those tabs already have
  their own loaders, so only wait for what the open tab needs.

## 2. Bring your team back (BUILT Dec 19, 2026)

Built with the defaults below, see CLAUDE.md (Teams). Last season's name and tag can also be changed while bringing the team
back, in case someone has taken them after the 7 days.

My Team → Create a team gets "Bring back <team>" for last season's captain while signups are open.

- Copies the name, tag, description, logo and banner into a new team for the new season. It starts pending and goes
  through approval like any team; records and stats stay with the old season.
- **Copy the image files**, don't reuse their links: files live in each team's own folder, and replacing a logo deletes the
  old file, so a shared link would break the old season's page.
- Next screen: last season's roster with checkboxes. Ticked players get a normal invite with their old role, which they
  accept or decline. Skip anyone already on a team, banned or restricted, and say why.
- The captain picks a division as usual, and the existing rank checks apply.
- Never offered for banned teams. Each team can be brought back once per season.
- **Default:** last season's captain can do it; the co-captain can after 7 days of signups if the captain hasn't.
- **Default:** nobody else can take a returning team's name or tag for the first 7 days of signups.
- **Default:** overhauled teams go to their captain at the end of the season.

## 3. Discord division roles (BUILT Dec 19, 2026)

Nothing to set up: the bot makes the roles when Season 2's first team is approved (or when a second division is added to
a running season). Results and the weekly schedule also name the division. If the server already has a hand-made role with a
division's name, delete it, since the bot always makes its own. Check the first few approved teams' roles before running a
full resync.


Already specified in `after-season1-playoffs.md`, section 3. Confirmed. Rostered players get their team's division role
automatically, and it comes off when they leave or the season ends. Test on a few accounts before a full resync.

## 4. Season awards (BUILT Dec 19, 2026)

Built with the defaults below, see CLAUDE.md (Season awards). What differs from them:
- An Admin draws up the nominees and opens voting with a button, once the final is settled. Nothing opens by itself, so
  stats can be finished and nominees checked first.
- The last award is called "Caster of the Season".
- Most Improved needs a better K/D in the second half of a player's regular-season maps than in the first. Best Captain
  is every captain of an approved team.

Voted by the league, shown on the site, announced by the bot.

- **Default categories:** MVP, Best Sub, Best Captain, Most Improved, Caster of the Year, and an All-HSL team of 4.
  From Season 2, each division has its own player awards.
- **Default voters:** anyone who played a counted map that season, one ballot each. You can't vote for yourself or a
  teammate.
- **Default nominees:** the top 5 by the leaderboard's order for MVP, with its minimum maps; everyone eligible for the
  rest. Staff can add or remove a nominee with a public reason.
- Voting opens once the final is settled and lasts 5 days. Counts stay hidden until it closes. Admins break ties.
- Winners show on the player page, the season hub and Hall of Champions. Give each an exclusive calling card by hand, as
  with the pick'em card. No prizes.
- Ending a season changes rosters and Discord roles, so ballots must read who played from the stats, not current rosters.

## 5. Bot commands (BUILT Dec 19, 2026)

All public and answered in the channel, like `/stats` and `/standings`, with a link to the matching page.

| Command | Shows |
|---|---|
| `/team [team]` | Record, rank, last 5, roster, next match. Your own team by default; autocomplete |
| `/next [team]` | The next match: opponent, time or "no time agreed yet" with the deadline, stream |
| `/bracket` | The playoff bracket with scores; before playoffs, who would be in today |
| `/compare player1 [player2]` | K/D, kills, maps, win % and head to head. You against them if player2 is empty |

Never show Discord IDs. Players hidden from the leaderboards read as having no stats, as in `/stats`. Update `/help`.

## 6. Map veto (BUILT Dec 19, 2026)

Fully decided in `map-veto-plan.md`, with no open questions. Preseason uses it too, so it gets a real test before games
count.

## 7. Availability poll (BUILT Dec 19, 2026)

How it works: "Availability poll" in `CLAUDE.md`. Off for Season 1, on for new seasons.

A helper for agreeing on a time. **Never a requirement** (owner, Dec 19, 2026): if no time works for everyone, or nobody
answers, the two teams sort it out themselves exactly as today.

- The bot posts it in the matchup channel when the channel opens: pick a day, then tick the hours you can play.
- The post shows, per time, how many players from each team can play, and up to 3 best times (4 or more from both teams).
- A captain can press a suggested time. That sends a normal proposal, which the other captain still has to accept.
- With no overlap it says "No time works for 4 on each team yet. Captains, work it out here," and nothing else happens.
- Answering never counts as proposing a time for the deadline rule (6.6), and not answering is never held against a team.
- Nobody is pinged about it after the first post. It closes once a time is agreed.
- **Default:** the two teams and Staff can see who picked what.

## 8. Weekly recap post (BUILT Dec 19, 2026)

Built as below, with no database change. An upset or a move needs at least 2 places, a streak at least 3 series, and
forfeits never count as upsets. It only posts on the Monday itself (noon to midnight ET), so it never appears midweek, and
the last regular week still gets one after the season has moved on to the playoffs.


- Monday at noon ET in #announcements, next to player of the week, during the regular season only.
- One post: results, biggest upset (largest standings gap), longest win streak, top performers, standings movers, and the
  match to watch this week. A section with nothing to say is left out. No pings.
- Claimed in `announcement_posts` so it posts once.
- Standings movers need last week's order, which isn't stored today. Work it out from results up to the week before.
- **Default:** one post covering both divisions.
