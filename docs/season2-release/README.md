# Season 2 rules: published Dec 22, 2026

The rules live in `rules/rulebook.md`, the short version for #rules in `rules/discord-summary.md`. This page is the record of the
release. The rule text in `season2-rulebook-draft.md`, `map-veto-plan.md` and `season2-match-week-plan.md` is history.

## Decisions

- The regular season is 6 weeks (owner, Dec 22, 2026).
- Published as the site works today: preseason is best of 5, quarterfinals are best of 3, and no-shows close 1 hour after the match
  time.
- **Still to do before the playoffs:** the owner decided on best-of-5 quarterfinals. Build it, then change 5.3 and 8.2.

## What changes for players

| Rules | Change |
| --- | --- |
| 2.8–2.10 | Gold to Iridescent, two divisions by rank, Crimson tiers |
| 3.4, 3.5, 3.14 | Bring a team back, team applications, a manager's rank doesn't count |
| 5.1–5.4, 5.7, 5.8 | Two divisions, 6 weeks, best of 5, a bracket per division, byes in small divisions |
| 6.1–6.8 | Agree by Wednesday 5 PM, 5 hours' notice, 2 hours between matches, Staff set the rest, no more forfeits for not agreeing |
| 4.1, 7.2 | Everyone checks in for themselves; only checked-in players play |
| 7.3, 12.2 | No-show reports |
| 7.7–7.13, 9.1 | Map veto; captains report scores only |
| 14.1, 14.2 | Rule changes are announced to everyone |

Everything else is word for word the same, apart from Season 1's dates coming out (3.10, 6.8) and one spelling fix (11.5).

## Other text in the same release

Done in the code on Dec 22, 2026, released together with the rules:

- "Gold to Crimson" is "Gold to Iridescent" on the site and in the bot. The Iridescent exceptions panel and its Staff alert keep
  their text, since they only appear in seasons that need exceptions.
- The free agent form's hint names the Wednesday deadline.
- Team application: the check-in question asks who checks in for a regular-season match, and the written question about a silent
  captain uses the Wednesday deadline. Applications already sent keep their score (migration `application_checkin_question`).

Still by hand:

- **#start-here** (pasted by hand), second line:

  > A free-entry, NA-only Call of Duty: MW4 league on the CDL ruleset for **Gold to Iridescent** players, in two divisions by rank. Best-of-5 matches twice a week, and it costs nothing to play.

  And its "Match times" line: "every Monday the bot opens a matchup channel for each match. Captains agree on a time by Wednesday 5 PM
  ET with `/schedule` or on the match page, or Staff set it."

## After the release

Paste the new #start-here text, then play one full test match in Discord before week 1.
