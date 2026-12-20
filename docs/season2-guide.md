# Season 2: what was built and how to turn it on

Dec 20, 2026. Everything here is live on the site and the bot (commit `c61219d`), and the slash commands are registered.
Season 1 scoring and its bracket work as before. Most of this waits for Season 2 to exist.

"Control center" is in your account menu on the site.

## To do, in order

### Now
1. Control center → Discord sync → **Post channel guides**, so the pinned guides list the new commands.
2. Try `/bracket` and `/next` in Discord.

### Finish Season 1
1. Score the last playoff matches as usual. The champion is set when the final is settled.
2. Enter any missing caster stats. The awards use them.
3. Control center → Season awards → **Draw up the nominees**, check the list, then **Open voting**. It runs for 5 days and
   can only be opened once. If there's a tie, you break it there.
4. Control center → Season & schedule → **End season…**. This can't be undone on the site. It cancels unplayed matches, makes
   everyone a free agent and deletes the season's team roles and channels in Discord.
5. Give the **Season 1 Oracle** card to the pick'em winner: Control center → Calling cards.

### Set up Season 2
1. Control center → Season & schedule → **Start next season**. Keep it on **Draft** for now.
2. Set the start date, weeks, matches per week and roster lock.
3. Divisions tab: add both divisions and save their ranks **before** opening signups.
   - HSL Ascension: Crimson 2 to Iridescent
   - HSL Genesis: Gold to Crimson 1
4. Control center → Modes & maps → Map veto: check the map pool and the ban/pick order.
5. Publish the new rules. The draft is `docs/season2-rulebook-draft.md`; ask Claude to move it into the live rulebook.
   If a division might have fewer than 8 teams, add a line about byes to rule 5.8.
6. Change the status to **Signups open**, then post it from Control center → Announcements.
7. Read each team's application on Control center → Season → Team approvals, then approve it, ask for more or deny it. Teams can't be approved without one. Check that the first few get the right division role in Discord.
8. Play one preseason match through the map veto before week 1.

## What was built

| Feature | How it works | What turns it on |
|---|---|---|
| **Two divisions** | Captains pick a division. Approvals warn you when a player's rank is too high. You can place a player by hand with a reason. | Adding two divisions |
| **Playoffs per division** | Each division gets its own bracket, champion and pick'em, all on the same night. Brackets build themselves after the last regular match. With 4 to 7 teams, top seeds get a bye; under 4, there's no bracket. | Automatic |
| **Discord division roles** | Everyone on an approved team gets their division's role. It changes if you move the team. | Automatic with two divisions |
| **Bring your team back** | Last season's captain can re-create their team on My Team and re-invite the roster. For 7 days nobody else can take the name or tag; only the captain can bring it back, then the co-captain can too. | Opening signups, after Season 1 is ended |
| **Map veto** | Starts when both teams check in. Captains ban and pick with buttons on the match page or in Discord. A random choice is made if time runs out. Reports then only need scores. | On for new seasons |
| **Availability poll** | Players tick the hours they can play, and captains see the best overlaps. It's only a helper; captains still agree the time. | On for new seasons |
| **Season awards** | Players vote for MVP, Best Captain, Most Improved, Best Sub, the All-HSL Team and Caster of the Season. Votes are secret. | You open voting |
| **Weekly recap** | The bot posts last week's results, upset, top players and match to watch in #announcements, Mondays from noon ET. | Automatic |
| **Bot commands** | `/team`, `/next`, `/bracket` and `/compare`. Anyone can use them. | Already on |
| **Faster first load** | Pages wait on less data, and the loading screen's minimum is 0.4 seconds. | Already on |

The map veto and availability poll have on/off switches in the season settings. Both are off for Season 1.

**Season 1 cleanup:** once Season 1 ends, new sign-ups are no longer asked to claim an old Season 1 player. They can still
claim one on My Profile, which brings over the stats but not a roster spot.

## If something looks wrong

- **Bot didn't post:** Control center → Health and Discord sync show errors. Also check that the channel is set on Discord sync.
- **Slash command missing:** restart Discord. If it's still missing, run `pnpm commands:register` in the project folder.
- **Wrong Discord roles:** Discord sync → **Resync Discord**.
- **Discord cleanup stuck after ending the season:** Season & schedule → **Run Discord cleanup again**.
- **Veto stuck or wrong:** Staff can pause, reset or fix it on the match page.

## Not tested live yet

The two-division screens, map veto, poll and awards were tested on local copies and with automated tests, but not yet by
real teams in your Discord. That's why the preseason veto match and the role check are on the list.

More detail: `CLAUDE.md` (how it's built) and `docs/map-veto-plan.md` (veto orders).
