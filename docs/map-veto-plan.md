# Map veto (plan)

> **Published Dec 22, 2026.** The live rules are in `rules/rulebook.md`; the rule text here is history. See `docs/season2-release/README.md`.

**BUILT Dec 19, 2026** (how it works: "Map veto" in `CLAUDE.md`). Off for Season 1 and every older season, on for new ones.
Only the rulebook text at the end is still waiting: it goes in with the rest of `season2-rulebook-draft.md`.

**Regular season since Dec 22, 2026:** the veto opens with the match time instead of at check-in and has a cutoff. See
`season2-match-week-plan.md`, part 3; the rule text there replaces 7.7 to 7.12 below. This page still describes the preseason
and the playoffs.

Two things settled while building:
- A playoff match after round 1 has no fixed start, so its veto waits until both teams have checked in or Staff start it.
- Staff can start a veto by hand for any match that hasn't got one.

## Decisions (owner, Dec 11, 2026)

- The veto is part of check-in, not a separate process. It unlocks by itself once **both teams have checked in**.
- Captains (or co-captains) take turns banning maps, picking maps and choosing starting sides, **60 seconds per action**.
  When the time runs out, the system makes a random choice from what's left.
- **Team A / Team B:** regular season (and preseason): a bot coin flip (random); the winner chooses A or B.
  Playoffs: the higher seed chooses.
- The veto order per series length was left to us: see "Veto order" below.
- **Late rules count from the match time.** Time spent vetoing doesn't move the 15- and 30-minute late rules (7.3).
  Nothing forfeits automatically, for a missed check-in or for lateness: Admins apply 7.3 by hand (as in Season 1), and
  the veto doesn't change that. A map forfeit is recorded by Staff with the result editor (`admin_set_result`, with its
  reason) on the vetoed map; the lineup stays as vetoed.
- **A team that never checks in:** at the match start time the veto runs anyway, and every choice of the team that hasn't
  checked in is made at random right away. If they check in while it's still running, they take over their remaining turns.
- When the veto is done, the maps, modes and starting sides show on the match page and carry into reporting
  (see "Reporting").
- Admins (and Staff, with recusal) can **pause, reset, override or manually complete** a veto.
- **Map pools, veto order and timers are set in the Control center**, so they change without a site deploy.

## Flow

1. Check-in opens 15 minutes before the match, as today (site `CheckInCard` or the Discord check-in button).
2. The second team checks in → the veto unlocks. The bot posts it in the matchup channel (playoff channel for playoffs)
   and pings both teams' captain and co-captain; the veto card moves to the top of the match page.
3. Step 0: the coin flip (regular season/preseason) is shown, and the winner (or the higher seed) chooses Team A or B.
   This is an action like any other: 60 seconds, random on timeout.
4. The steps of the veto order run one at a time. Each step: whose turn, what to do (ban / pick / side), the maps left,
   a countdown. Either the captain or the co-captain acts, on the site or with Discord buttons (the message is edited live,
   like the 8s captain draft). Acting moves straight to the next step.
5. Done → the lineup is locked: per map number the mode, the map, who picked it and each team's starting side. It's posted
   in the matchup channel and both team channels, and shown on the match page and match cards
   ("HP Sentry · Hijack Lotus · S&D Coal").

Timeouts are applied by a background job (there's no gateway). The 8s draft already does this every 15 seconds
(`eights_tick`), so a timed-out action lands up to ~15 seconds after its 60. Reuse that tick or add a sibling.

## Veto order (defaults; Admins can change them)

A team that doesn't pick a map chooses its starting side on that map. The side is the lobby slot: **Team 1 or Team 2**
(owner, Dec 11, 2026), the same in every mode, so there are no per-mode side labels. Order runs mode by mode, in map order.
Pool sizes today: Hardpoint 6 maps, Search & Destroy 6, Hijack 3.

### Bo3, regular season (Hardpoint, Hijack, Search & Destroy): 11 actions + A/B choice

| # | Team | Action |
|---|---|---|
| 1 | A | Ban a Hardpoint map |
| 2 | B | Ban a Hardpoint map |
| 3 | A | Pick map 1 (Hardpoint) |
| 4 | B | Side on map 1 |
| 5 | A | Ban a Hijack map |
| 6 | B | Pick map 2 (Hijack) |
| 7 | A | Side on map 2 |
| 8 | B | Ban an S&D map |
| 9 | A | Ban an S&D map |
| 10 | B | Pick map 3 (S&D, decider) |
| 11 | A | Side on map 3 |

Why: in a best-of-3 the decider is the swing map, so the team with the map 1 pick shouldn't also hold it. Team A = your
map first plus two side choices; Team B = the decider and the Hijack pick. That keeps the A-or-B choice a real trade-off,
as in the CDL.

### Bo3, playoff quarterfinals (Hardpoint, S&D, Hijack): 11 actions + A/B choice

Same shape: A bans, B bans, A picks map 1 (HP), B side; B bans, A bans, B picks map 2 (S&D), A side;
A bans, B picks map 3 (Hijack, decider), A side.

### Bo5, semifinals (HP, S&D, Hijack, HP, S&D): 15 actions + A/B choice (the CDL order)

- Hardpoint: A ban, B ban, A picks map 1 (B side), B picks map 4 (A side)
- S&D: B ban, A ban, B picks map 2 (A side), A picks map 5 (B side)
- Hijack: A ban, B picks map 3 (A side)

### Bo7, final (HP, S&D, Hijack, HP, S&D, Hijack, S&D): 18 actions + A/B choice

- Hardpoint: A ban, B ban, A picks map 1 (B side), B picks map 4 (A side)
- S&D: B ban, A ban, B picks map 2 (A side), A picks map 5 (B side), A picks map 7 (B side)
- Hijack (3 maps, 2 played: no ban): B picks map 3 (A side), A picks map 6 (B side)

Team A picks 4 maps (1, 5, 6, 7) to B's 3, so the higher seed choosing A gets the edge, as in the CDL final.

### Worst case (every action times out)

Bo3 12 min, Bo5 16 min, Bo7 19 min (incl. the A/B choice). A Bo3 fits in the 15-minute check-in window when both teams
check in when it opens; a late check-in eats into the match time (late rules count from the match time).

## Configuration (Control center, no code)

- **Map pool:** the existing Modes & maps page, plus an "In the veto pool" switch per map and mode (a map can stay listed
  but sit out of vetoes).
- **Veto templates:** one per format (Bo3 regular season, Bo3 quarterfinal, Bo5, Bo7; matched by stage, best-of and
  `match_mode_slots`). A template is an ordered list of steps: team (A/B), action (ban / pick / side), mode, and for a pick
  the map number it fills. Validation on save: every map number gets exactly one pick and one side step, each pick's mode
  matches the match's mode order, the pool has enough maps for the bans and picks.
- **Timer:** seconds per action, per template (default 60).
- A veto copies its template, pool and timer when it starts; later edits only affect vetoes that start after them.
- The public Map pool page (`/maps`) shows the current veto order and timer, which the rulebook points to.

## Admin tools

All need a reason, write one audit row, and follow recusal (Staff not on either team; Admins exempt, as everywhere).

- **Pause / Resume:** stops the clock.
- **Reset:** back to the coin flip. Refused once a map is reported, except through Override.
- **Override:** change any finished step (map or side), for example a misclick or a map that can't be played.
- **Manually complete:** Staff fill in every remaining step at once.

## Reporting

Today a captain reports, per map, the mode, the map and the score, and any difference between the two reports (played,
mode, map or score) creates a `map_score` mismatch.

With a veto:

- **Captains report scores only.** The site form and the bot's `/report` modal show each map already filled in
  ("Map 1 · Hardpoint · Sentry") and ask for the two scores; maps after the series is decided are skipped as today.
- **`submit_report_as` checks each map against the lineup** instead of "map legal for the mode" and the fixed mode per
  map number. A report with a different map is refused with a message pointing to Staff.
- **Mismatches can only be about scores** (or whether a map was played). Mode/map mismatches go away.
- **Changing a map after the veto** goes through the admin Override, so the lineup and the record always agree. The staff
  result editor (`admin_set_result`) starts from the lineup but stays editable, with the reason it already requires.
- **The caster stat sheet** names each map tab from the lineup.
- **The match page** shows, per map: who picked it and each team's starting side, next to the score.
- Unchanged: screenshots, double entry, the 24-hour single-report rule, disputes.
- Matches with no veto (Season 1, anything before launch) keep today's form.

## Building blocks (as planned)

1. Data: veto templates and steps (admin-editable), `map_modes.in_veto_pool`;
   per match a veto row (status, coin flip, team A, template snapshot, current step, step deadline, paused) and one row
   per finished step (team, action, map, side, who, when, auto). Audit triggers, RLS (public read once done; the live
   state is public too, since both teams see every step).
2. SQL functions: start on the second check-in (trigger on `checkins`), start at match time if needed (the tick),
   `veto_act` / `veto_act_as` (site / bot), timeouts, admin pause/reset/override/complete; realtime on the veto tables.
3. Site: veto card on the match page (map art from `MapCallingCard`, countdown, your-turn action), lineup on cards and the
   match page, Control center template editor, `/maps` shows the order.
4. Bot: veto post + buttons in the matchup/playoff channel, your-turn pings, the summary post.
5. Reporting changes above (site form, `/report`, `submit_report_as`, caster sheet).
6. Rulebook: the text below, with a Recent changes entry, when it ships.

## Open questions

None (Dec 11, 2026). Preseason matches use the veto too (owner): same Bo3 regular-season order and coin flip.

## Rulebook text (draft; goes in when the veto ships)

Replace the last sentence of **5.3** with:

> The maps and starting sides are chosen in the map veto (7.7).

In **5.8**, replace "The higher seed is the home team and picks first in every playoff match." with:

> The higher seed is the home team and chooses whether to be Team A or Team B in the map veto (7.7).

Add to the end of **7.2**:

> Once both teams have checked in, the map veto starts (7.7).

New rules after **7.6** (before the note):

> **7.7** Map veto. Every match starts with a map veto on the HSL website or in Discord, run by the captain or co-captain
> of each team. It starts as soon as both teams have checked in (7.2).
>
> **7.8** Team A and Team B. In the regular season and preseason, the bot flips a coin and the winner chooses whether to be
> Team A or Team B. In the playoffs, the higher seed chooses.
>
> **7.9** The teams take turns banning maps, picking maps and choosing starting sides, in the order for that series length
> listed on the [Map pool](/maps) page. The team that doesn't pick a map chooses its starting side on that map: Team 1 or
> Team 2 in the lobby.
>
> **7.10** Each turn has a time limit (60 seconds unless the Map pool page says otherwise). If a team doesn't choose in
> time, the site makes a random choice from what's left. Random choices stand.
>
> **7.11** If a team hasn't checked in by the match time, the veto runs anyway and that team's choices are made at random.
> Time spent in the veto doesn't change the late rules in 7.3, which count from the match time.
>
> **7.12** The maps and starting sides from the veto are final and are the ones played and reported (9.1). Only league
> staff can pause, reset, change or finish a veto, and every change is recorded in the public audit log.

In **9.1**, replace "for every map played, the mode, the map and the final score" with:

> the final score of every map played (the modes and maps come from the map veto, 7.7)

Recent changes entry (date of launch):

> - **<date>** Added the map veto: teams ban and pick maps and choose starting sides after check-in (5.3, 5.8, 7.2,
>   7.7–7.12, 9.1).

Also update the #rules summary in `rules/discord-summary.md`.
