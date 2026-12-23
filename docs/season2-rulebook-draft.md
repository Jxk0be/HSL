# Season 2 rulebook draft (two divisions)

> **Published Dec 22, 2026.** The live rules are in `rules/rulebook.md`; the rule text here is history. See `docs/season2-release/README.md`.

Step 8 of `docs/season2-divisions-plan.md`. **Draft only: nothing here is live.** The site renders `rules/rulebook.md`,
which goes live with the next Netlify deploy, so these changes are copied in only once Season 2 is announced (after
Season 1's playoffs on Dec 19, 2026). Each block below replaces the rule with the same number; text that isn't listed
stays as it is.

Open owner questions this text depends on:
- **Iridescent (plan default 5): decided Dec 15, 2026.** Iridescent players play in HSL Ascension with no exception
  from Season 2 on (built: `seasons.iridescent_exception_required` is off for new seasons).
- **Playoffs (plan default 3):** this draft has one 8-team bracket per division on the same night. Change 5.8 if the
  owner picks something else (for example 4 teams in a smaller division).
- Division names and rank lines are the owner's Dec 10, 2026 decision: HSL Ascension (Crimson 2, Crimson 3,
  Iridescent) and HSL Genesis (Gold, Platinum, Diamond, Crimson 1).

---

## Header

> These rules govern Season 2 of Hell Sent League (HSL), an NA-only Call of Duty: Modern Warfare 4 league. By registering, every player and captain agrees to them.

`Effective:` the date Season 2 signups open.

## Section 2: Eligibility

**2.8** HSL is for Gold to Iridescent players. Your rank is the higher of your peak ranked-play rank in the previous Call of Duty and your current rank. Crimson players choose their tier (Crimson 1, 2 or 3) on their profile. Bronze, Silver and Top 250 players can't play in the league. 8s are open to everyone.

**2.9** The league has two divisions, set by rank:

- **HSL Ascension:** Crimson 2, Crimson 3 and Iridescent.
- **HSL Genesis:** Gold, Platinum, Diamond and Crimson 1.

A player may play in their own division or a higher one, never a lower one. A team plays in the division of its highest-ranked player. League Staff may place a player in a different division when their rank doesn't show how they play; the placement and its reason are recorded in the public audit log.

**2.10** Keep your rank up to date on your profile. Entering a lower rank than your real one to get into a lower division is treated as cheating under Section 11, and staff may ask for proof of rank at any time.

## Section 3: Teams and Rosters

Add to the team-creation rule (the rule that covers creating a team during signups):

> When creating a team, the captain picks the division it will play in. League Staff check every roster when they approve a team and may place it in the right division (2.9). A team's division is fixed once the regular season starts.

Also add to that rule (bringing a team back, built Dec 19, 2026):

> Last season's captain can bring their team back with the same name, tag and logo. For the first 7 days of signups the name
> and tag of every approved team from last season are held for its captain. After that, the co-captain can bring the team back
> too, and the name is open to anyone. Players rejoin by accepting a new invite.

**3.5** New teams are listed as pending until League Staff approve them. Once a team has 4 players on its roster (a manager doesn't count), its captain or manager fills out one team application on the website, in their own words. Every player with no HSL stats needs proof of rank in it: a screenshot of their rank in the current Call of Duty, or in their most recent one, or else a screenshot of and link to their CMG record or Console Kings page. Staff usually answer within 24 to 48 hours, and may ask for more or deny a team. Applications and screenshots are private to League Staff. Only approved teams are scheduled.

Add to 3.14 (team managers):

> A manager's rank doesn't count toward the team's division (2.9). A manager ranked above the division can't play in it, not even as an emergency sub.

3.11 needs no change ("in the same division" already reads right with two divisions).

## Section 5: Season Format

**5.1** The league has two divisions, HSL Ascension and HSL Genesis (2.9), each with up to 16 teams. Each division has its own standings, schedule and playoffs; teams play only teams in their own division.

**5.2** A season has a 2-week preseason, an 8-week regular season with 2 matches per week, and a single-elimination playoff for the top 8 teams of each division played in one night (5.8), followed by the offseason.

(Removes the Season 1 sentence about week 4 and December 19, 2026.)

**5.4** Unchanged, plus at the end: "Each division has its own standings."

**5.8** The playoffs are single elimination: lose once and your team is out. Each division has its own bracket. The top 8 teams in a division's final standings are seeded 1 to 8 and meet 1 v 8, 4 v 5, 2 v 7 and 3 v 6 in the quarterfinals. The winners of 1 v 8 and 4 v 5 meet in one semifinal, the winners of 2 v 7 and 3 v 6 in the other, and the two semifinal winners play the final. Quarterfinals are best-of-3, semifinals best-of-5 and the final best-of-7 (5.3, 8.2). The higher seed is the home team and picks first in every playoff match. A division's bracket is made automatically from its final standings as soon as every regular-season match in that division has a result (a score or a forfeit). Both divisions play their playoffs on the same night unless League Staff announce otherwise. The winner of each division's final is that division's champion.

## Section 11: Conduct and Integrity

11.6 needs no change: "the division they play in" and "places them in the right division" already fit two divisions.

## Map veto (built Dec 19, 2026): 5.3, 5.8, 7.2, 7.7 to 7.12, 9.1

The exact text is at the end of `docs/map-veto-plan.md` ("Rulebook text"). Its 5.8 change applies on top of the 5.8 above.

## Recent changes (add at the top when this goes live, newest first)

- **<date>** Season 2 has two divisions, HSL Ascension and HSL Genesis, set by rank; Crimson is split into Crimson 1, 2 and 3; League Staff may place a player in another division (2.8–2.10, 5.1).
- **<date>** Iridescent players can play in HSL Ascension without an exception (2.8, 2.9).
- **<date>** Added team applications: the captain or manager fills out one before Staff approve a team, with proof of rank for players new to HSL (3.5). A manager's rank doesn't count toward the team's division (3.14).
- **<date>** Each division has its own standings and its own playoff bracket on the same night (5.1, 5.2, 5.4, 5.8).
- **<date>** Added the map veto: teams ban and pick maps and choose starting sides after check-in, then report only the scores (5.3, 5.8, 7.2, 7.7–7.12, 9.1).

## #rules summary (`rules/discord-summary.md`)

Replace these lines when the rulebook changes:

- Intro (line ~226): "An NA-only Call of Duty: MW4 league on the CDL ruleset for **Gold to Iridescent** players, in two divisions by rank. Best-of-3 series (Hardpoint, Hijack, Search & Destroy) twice a week. Entry is $25 per team, due once your team is approved"
- Eligibility (line ~273): "• Gold to Iridescent: the higher of your peak rank last CoD and your current rank. **HSL Ascension** is Crimson 2, Crimson 3 and Iridescent; **HSL Genesis** is Gold to Crimson 1. Play in your division or a higher one; Staff may place a player by hand. Bronze, Silver and Top 250 can't play. 8s are open to everyone (2.8–2.10)."
- Format (line ~290): "• Each division ranks by series win %. The top 8 of each division make its own single-elimination playoff, both played in one night (1v8, 4v5, 2v7, 3v6): …" (rest unchanged).

## Checks before publishing

- The rulebook parser test expects 14 sections and rule 4.2: this draft adds no section.
- Add the Recent changes entries with the real date.
- Make sure the code matches: the "Choose your Crimson tier" prompt, division ranges on Control center → Season →
  Divisions, Staff placements (built Dec 15, 2026), and per-division playoffs (plan step 6, built Dec 20, 2026).
- Check-in line: add "Once both teams are in, the map veto starts in the match channel and on the match page: ban, pick and choose sides, 60 seconds a turn, random if you run out (7.7–7.12)."
- Reporting line: "• Both captains report each map's final score (the maps come from the veto), on the site or with `/report`. …" (rest unchanged).
