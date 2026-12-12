# Achievements, XP and levels (plan)

Status (Dec 12, 2026): steps 1 (8s rank on the player page), 2 (XP and levels, database), 3 (achievements, database), 4 (player page and "View all"), 5 (Control center), 6 (calling card levels) and 7 (unlock messages) are built. That is every step. Build order and paste-ready prompts are at the bottom.

**When to build:** any time. Results never wait on this feature: a scheduled job reads the record every 2 minutes, and there
are no triggers on matches, stats or 8s (owner decision, Dec 12, 2026; see step 2). Nothing here changes results,
standings, stats or rules.

## What the owner asked for

- Challenges players can complete. Completing one unlocks an achievement with its own image.
- Achievements show on the player's profile: 5 at a time, with "View all" for the rest.
- XP for doing things, and a level from that XP.
- Calling cards have a level requirement, so higher levels unlock cooler cards. Every card starts at the starting level.
- The profile shows the player's **level** where the reference screenshot shows a rank, and their **8s rank** next to it.
- It matches our look (Bone & Ash), not the screenshot's.

## Defaults I picked (change any of these before building)

| # | Question | Default |
|---|---|---|
| 1 | Does Season 1 count? | Yes. Everything already played counts on day one, so nobody starts at zero |
| 2 | Starting and top level | Level 1 to level 50 |
| 3 | What if a result is overturned or a stat sheet is corrected? | XP and achievements follow the record, so they can be lost. An equipped card stays equipped |
| 4 | What gives the most XP? | Playing and winning. Kills give no XP on their own (S&D players would fall behind); big games are rewarded through achievements |
| 5 | 8s farming | Only the first 10 confirmed 8s games per day (ET) give XP |
| 6 | Which 5 show on the profile? | The player can pin up to 5; empty spots fill with their latest |
| 7 | Who makes challenges? | Admin and Staff, in the Control center, without a deploy |
| 8 | Do casters earn XP? | Yes, for casting matches and entering stat sheets |
| 9 | Do locked achievements show? | Yes, grayed out with progress, so people know what to chase |
| 10 | Weekly or daily challenges? | Not in the first version (see "Later") |

## How it works

**Challenge and achievement are one thing.** A row has a goal ("Get 40 kills in one Hardpoint map") and a reward (a name,
an image, a rarity, XP). Until you meet the goal it's a challenge; after that it's an achievement.

**Everything is calculated from results we already store.** Nobody claims anything. When a match is confirmed, a stat
sheet is saved or an 8s game is confirmed, the next pass of a background job picks it up within about 2 minutes. It works from the full record each time instead of adding points as it goes, so:

- a corrected score fixes XP by itself and nothing is ever counted twice
- Season 1 counts without a separate import
- a problem in this feature can't block a match from being confirmed
- players whose Season 1 stats get linked to their account later catch up automatically

It uses the same rules as our stats: confirmed matches only, no preseason, nothing marked "not counted".

## XP

Stored in a small table, so Admins can tune the numbers without a deploy. Changing one recalculates everyone.

| Action | XP |
|---|---|
| Finish your player profile (once) | 100 |
| Play a league map | 50 |
| Win a league map | +50 |
| Win a league match | +100 |
| Match MVP (same definition as the player page) | +100 |
| Win the championship (on the winning team's roster) | +1,000 |
| Play a confirmed 8s game (first 10 per day) | 40 |
| Win it | +40 |
| Cast a league match | 150 |
| Enter a match's stat sheet | 50 |
| Unlock an achievement: Common / Rare / Epic / Legendary | 100 / 250 / 500 / 1,000 |

"Play a league map" means having a stat line on it, so a map counts once its stats are entered.

## Levels

Going from level `n` to `n + 1` costs `200 + 50 × (n − 1)` XP: quick at first, slower later.

| Level | 2 | 3 | 5 | 10 | 20 | 30 | 40 | 50 |
|---|---|---|---|---|---|---|---|---|
| Total XP | 200 | 450 | 1,100 | 3,600 | 12,350 | 26,100 | 44,850 | 68,600 |

**Checked against real numbers (Dec 12, 2026).** 46 linked players have league stats: the median is 4 maps in 2 matches
and the most is 16 maps. 26 people have played 8s: the median is 4 games and the most is 17. With these numbers the typical
Season 1 player starts around level 3, the most active ones around level 9 or 10, and level 50 takes many seasons. That
leaves room for cards at levels 5, 10, 15, 20 and up.

## Achievements

Each one picks a **type** from a fixed list the database knows how to count, plus a target number and an optional filter
(game mode or one season). Admins can mix those freely; a new *type* needs code.

Types for the first version:

- **League, adds up:** maps played, map wins, match wins, kills, MVPs, 2–0 wins, seasons played, championships
- **League, best ever:** kills in one map, K/D in one map (10+ kills), match win streak
- **8s:** games played, wins, win streak, highest Elo reached
- **Community:** matches cast, stat sheets entered
- **By hand:** Staff give it to someone with a reason (event winners, "Season 1 original")

### Starter set (24)

Kill targets come from Season 1 (407 stat lines). Roughly 1 line in 10 reaches 31 kills in Hardpoint, 44 in Hijack and 10
in S&D; 1 in 50 reaches 39, 51 and 15.

| Name | Challenge | Rarity |
|---|---|---|
| First Blood | Play your first league map | Common |
| On the Board | Win your first league match | Common |
| Regular | Play 25 league maps | Common |
| Veteran | Play 100 league maps | Epic |
| Closer | Win 10 league matches | Rare |
| Dynasty | Win 50 league matches | Legendary |
| Clean Sweep | Win a match 2–0 | Common |
| Broom Closet | Win 10 matches 2–0 | Rare |
| Heating Up | Win 3 league matches in a row | Rare |
| Untouchable | Win 8 league matches in a row | Legendary |
| Hill Holder | 30 kills in one Hardpoint map | Rare |
| Hill King | 40 kills in one Hardpoint map | Epic |
| Grand Theft | 50 kills in one Hijack map | Epic |
| Silent Round | 10 kills in one S&D map | Rare |
| One-Man Army | 15 kills in one S&D map | Epic |
| Double Trouble | 2.0 K/D or better in one map | Rare |
| Centurion | 100 league kills | Common |
| Four Digits | 1,000 league kills | Epic |
| Star of the Show | 5 match MVPs | Rare |
| Champion | Win an HSL season | Legendary |
| Pick-up Player | Play 10 8s games | Common |
| Eights Addict | Win 50 8s games | Epic |
| Crimson Club | Reach 1200 Elo in 8s | Epic |
| Voice of the League | Cast 10 league matches | Rare |

"First Blood" means a first map here, not a first kill (we don't record those). Rename it if that would confuse people.

### Rules for editing

- Name, description, image and order can change any time.
- Once anyone has unlocked an achievement, its type, target and filter are locked, so nobody loses one because a goal got
  harder. Retire it and make a new one instead.
- Retired: nobody new can unlock it, holders keep it and its XP.
- Deleting is only possible while nobody has it.

## Images

Every achievement gets a **medal drawn in code** (SVG), so launch doesn't wait for artwork: a cracked-stone medal in bone
and ash, a frame that gets richer with rarity, and an icon in the middle (crosshair, crown, flame, flag, mic and so on).
Staff can **upload an image** to replace the drawn one (square, transparent, 512×512 WebP).

Rarity must be readable without color: Common is a plain ring, Rare a notched ring, Epic adds blades, Legendary adds a
crown and a thin gold edge.

## Where it shows

**Player page** (`/players/:id`): a strip across the bottom of the header, then the achievements above the stats.

```
┌──────────────────────────────────────────────────────────────┐
│  [avatar]  PLAYER                                            │
│            JAKE                                              │
│ ──────────────────────────────────────────────────────────── │
│  (◆ 12)  LEVEL              (emblem)  8S RANK                │
│          12                           DIAMOND                │
│          ▓▓▓▓▓░░░ 240/750             1,142 Elo · 5th        │
└──────────────────────────────────────────────────────────────┘
  — ACHIEVEMENTS   9 of 24                          View all ›
  ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐
  │ medal  │ │ medal  │ │ medal  │ │ medal  │ │ medal  │
  │ name   │ │ name   │ │ name   │ │ name   │ │ name   │
  └────────┘ └────────┘ └────────┘ └────────┘ └────────┘
```

- No achievements: one quiet line, "No achievements yet". On your own page it adds a link to the challenges.
- No 8s games: "Unranked", with a link to `/8s`.
- The CoD rank badge stays where it is. The 8s rank is always labeled "8s rank", since the two use the same tier names.
- Phones: level and 8s rank side by side; achievements scroll sideways inside their own row.

**All achievements** (`/players/:id/achievements`): filters All / Unlocked / Locked and by rarity; each card shows the
medal, name, challenge, XP, and either the date unlocked or a progress bar ("31 / 40"). On your own page you pin up to 5.

**Calling cards** (`/calling-cards`): your level and what the next level unlocks at the top. Locked cards are dimmed with
a lock and "Level 10", and can't be equipped.

**Dashboard and account menu:** a small level badge; the Dashboard also shows the 3 challenges you're closest to finishing.

**Control center → Content → Achievements** (Admin and Staff): create, edit, retire, upload art, give or take back by-hand
achievements. XP values are Admin only. **Calling cards** there gets a "Level required" field.

## Calling card levels

- Every card, built-in or uploaded, gets a required level from 1 to 50. All of today's cards start at 1.
- The database checks it when someone equips a card, not just the page.
- Raising a card's level never takes it off someone who already has it on, the same as retired cards today. If they
  switch away, they need the level to put it back.
- Suggested once the numbers feel right: Common 1, Rare 5, Epic 12, Legendary 25.

## Things to watch

- **8s winners are reported by players**, so eight friends could trade wins. The daily cap limits it, and every result is
  on record for Staff to cancel, which takes the XP back too.
- **XP depends on casters entering stats.** A match without a sheet gives match-win XP to nobody until someone enters it.
  The "Stats needed" queue matters more after this ships.
- **133 of 407 Season 1 stat lines belong to people who haven't linked an account.** They get their XP when they do, which
  is a good reason to announce this in Discord.

## Later (not in these steps)

Weekly rotating challenges; season XP and an XP leaderboard; cards unlocked by a specific achievement instead of a level;
team achievements; secret achievements; Discord roles for level milestones.

---

# Build steps and prompts

Run each in a new Claude Code session, in order, and check the site before starting the next one.

| Step | What | When |
|---|---|---|
| 1 | 8s rank on the player page | Done (Dec 12, 2026) |
| 2 | XP and levels (database) | Done (Dec 12, 2026), with a scheduled job instead of triggers |
| 3 | Achievements (database) | Done (Dec 12, 2026) |
| 4 | Player page and "View all" | Done (Dec 12, 2026) |
| 5 | Control center | Built (Dec 12, 2026) |
| 6 | Calling card levels | Built (Dec 12, 2026); every card is still at level 1 |
| 7 | Unlock messages, site and Discord | Built (Dec 12, 2026) |

## Step 1: 8s rank on the player page

```text
Read CLAUDE.md first, then docs/achievements-levels-plan.md ("Where it shows").

Show a player's 8s rank on their public player page (apps/web/src/views/PlayerView.vue).

Database: one additive migration with a public read function eights_player_card(p_user_id uuid), SECURITY DEFINER,
set search_path = '', granted to anon and authenticated. It returns played, wins, losses, win %, rating, place (the same
order as eights_leaderboard) and iridescent_place: the place among players with 10+ games, by the same order
lib/eightsTiers.ts uses. Return nothing for someone with no confirmed games. Never return Discord ids. Add a rolled-back
SQL test like the ones in supabase/tests.

Site:
- Work the tier out in lib/eightsTiers.ts, reusing bandFor and tierById. Keep one source of truth with the /8s page, so a
  player always has the same tier in both places, and add unit tests for it.
- Add a composable for the function. Include its loading flag in the page's useReady.
- Add a strip along the bottom of the player header, inside the CardBackdrop, that holds stat blocks side by side. For now
  it has one: EightsTierMark, the label "8s rank", the tier name, and "1,142 Elo · 5th". Leave room on its left: step 4
  adds the player's level there.
- No games: "Unranked", linking to /8s. Keep the CoD RankBadge where it is.
- It must stay readable over any calling card, and fit at 375px.
- Add a sample to /dev/ui.

Don't build XP, levels or achievements. Regenerate types, run typecheck, lint, tests and build, update CLAUDE.md, and list
what I should check by hand.
```

## Step 2: XP and levels (database)

**Built Dec 12, 2026, differently from the prompt below** (owner decision: don't wait for the playoffs, so no triggers):
there are no triggers on league tables and no `progress_queue`. `hsl-progress` (pg_cron, every 2 minutes) recalculates
everyone from the record. Later steps follow the same rule: anything that depends on results is worked out inside
`progress_refresh()`, never by a trigger on matches, stats or 8s. See CLAUDE.md for what exists.

```text
Read CLAUDE.md first, then all of docs/achievements-levels-plan.md. Build the XP and level part of the database only:
no achievements, no pages.

Before you start, confirm Season 1's playoffs are finished (the final is settled). If they aren't, stop and tell me.

Tables (RLS on, no direct writes from the site):
- xp_rules: key, label, points, sort order. Public read, audited. Seed it from the plan's XP table, including the four
  rarity rewards that step 3 will use.
- player_progress: user_id (primary key, cascades with the profile), xp, level, updated_at. Public read.
- progress_queue: user_id, queued_at. Service role only.

Functions (SECURITY DEFINER, search_path = ''):
- level_for_xp(xp) and xp_for_level(level): pure. Level n to n+1 costs 200 + 50 * (n - 1); levels 1 to 50.
- player_xp_lines(user_ids uuid[]): internal. One row per user and XP source with count and points, calculated from the
  full record. League numbers come only from stat_lines(), so preseason, uncounted and unconfirmed matches stay out. Match
  MVP must match player_breakdown: put that calculation in one internal function both use, and prove player_breakdown
  returns the same as before. 8s counts confirmed matches only, the first 10 per America/New_York day, ordered by
  rated_at. Casting counts confirmed matches with broadcast_by = the user and broadcast_started_at set. Champions come
  from seasons.champion_team_id and that season's roster.
- progress_refresh(user_ids uuid[]): internal. Recalculates those users in one set-based pass and upserts player_progress.
  Never adds to a stored total.
- progress_tick(): drains the queue in batches. Schedule it every minute with pg_cron, plus a nightly pass over everyone.
  Use an advisory lock so two runs never overlap.
- player_xp(user_id): public. Returns xp, level, XP into this level, XP this level needs, and the breakdown by source.
- admin_set_xp_rule(key, points): is_owner() only. One audit row with a readable summary, then queues everyone.

Triggers only add people to progress_queue. They must never raise an error or slow down confirming a match, saving stats or
signing in. Cover: match status, winner, counted and broadcast changes; caster_map_stats and caster_stat_sheets;
imported_map_stats and imported_players.user_id; map winner changes in match_maps; eights_matches status and winner;
profile completion; a season's champion. For a match change, queue everyone with a stat line in it, since MVP can move
between players.

Progress writes are derived data, so keep them out of the audit log. Check that admin_remove_account still works for
someone who has a progress row but no league history.

Queue every profile at the end of the migration so Season 1 counts.

Tests, rolled back, in supabase/tests/progress_test.sql: the level boundaries; a confirmed match gives the right XP;
running the refresh twice changes nothing; overturning a result takes the XP back; preseason and uncounted matches give
none; the 8s daily cap; linking an imported player gives them their XP; anon can read levels and nobody can write them.
Run the existing SQL tests for stats, reporting, 8s, import and account actions too. Check the Supabase advisors against
the baseline in CLAUDE.md.

When the backfill has run, show me the level distribution: how many players at each level, the top 10 with their XP
breakdown, and how long a full refresh takes. If it's far from the plan's estimate (typical about 3, most active about 9 or
10), say so before changing any numbers.

Regenerate types, run typecheck, lint, tests and build, and update CLAUDE.md.
```

## Step 3: Achievements (database)

Built Dec 12, 2026 as below, with these details: a "2–0 win" (Clean Sweep, Broom Closet) is any win without losing a
map, so playoff 3–0 and 4–0 wins count; unlocks come from step 2's scheduled job, so they can take up to 2 minutes; the
grant reason stays private and the public audit log only says who gave what to whom. On day one nobody had Regular
(best: 16 of 25 maps), Closer, Broom Closet, Untouchable or the other long-term ones, which is expected after 4 weeks.

```text
Read CLAUDE.md first, then docs/achievements-levels-plan.md ("Achievements" and "Images"). Step 2 is done. Build the
achievements part of the database only: no pages.

Tables (RLS on):
- achievements: id, name (2–40, unique ignoring case), description (the challenge text), metric, target, mode_id
  (optional, references game_modes), season_id (optional), rarity (common/rare/epic/legendary), icon (key of a built-in
  icon), image_url (optional, only files in our bucket), sort_order, active, created_by, created_at. Public read, is_admin()
  writes, audited.
- player_achievements: user_id, achievement_id, progress, unlocked_at (null while locked), pinned_position (1–5, unique per
  user), seen_at, granted_by, grant_reason. Public read without granted_by and grant_reason; no direct writes.
- Public bucket "achievements" with admin-only writes, paths {achievement_id}/art-<ts>.webp, following the calling-cards
  bucket.

Metrics: the types listed in the plan, as a check constraint. Never hard-code a mode: a mode filter is a mode_id, and the
starter set looks modes up by series_slot or name when it is seeded.

Work:
- achievement_values(user_ids uuid[]): internal, one set-based query that returns each user's value for each active
  achievement, from the same sources and rules as step 2.
- Extend progress_refresh: save progress, unlock when the value reaches the target, and lock again if a corrected record no
  longer supports it. Never touch retired achievements or ones given by hand. Then add the rarity XP and set the level.
  Achievement XP counts for retired ones people still hold.
- A guard trigger: once anyone has unlocked an achievement, its metric, target, mode and season can't change, and it can't
  be deleted. Say why in the error and suggest retiring it.
- achievements_for(user_id): public. Every achievement with progress, unlocked date, pin and how many players have it.
  Retired ones only if this player holds them.
- set_pinned_achievements(ids uuid[]): the signed-in player, up to 5, unlocked ones only, in the given order.
- mark_achievements_seen(): the signed-in player.
- admin_grant_achievement(user, achievement, reason) and admin_revoke_achievement(...): is_admin(), metric "manual" only, a
  required reason, one audit row each. Staff can't give one to themselves.

Seed the 24 starter achievements from the plan. Backfill everyone, with seen_at already set so nobody gets 10 pop-ups on
their first visit.

Tests, rolled back, in supabase/tests/achievements_test.sql: each metric at least once; unlock, then lock again after an
overturn; a retired achievement keeps its holders; the edit guard; pins (6 refused, locked refused); grants and their
permissions; anon can't see grant reasons. Re-run the step 2 tests.

After the backfill, show me how many players have each of the 24. Point out any that nobody or nearly everybody has.

Regenerate types, run typecheck, lint, tests and build, and update CLAUDE.md.
```

## Step 4: Player page and "View all"

**Done (Dec 12, 2026).** What was built is in CLAUDE.md ("Achievements, XP and levels"); the prompt below is kept for reference.

```text
Read CLAUDE.md first (Look, Tokens, Primitives, Loading), then docs/achievements-levels-plan.md ("Images" and "Where it
shows"). Steps 1 to 3 are done. Build the player-facing pages in the Bone & Ash design system.

Components:
- AchievementMedal: an SVG medal in bone and ash cracked stone, with a frame per rarity that reads without color (plain
  ring, notched ring, blades, crown plus a thin gold edge) and a center icon from a small built-in set. An uploaded image
  replaces the whole medal. Locked = desaturated and dimmed. Sizes for the showcase, the full list and toasts. This is the
  centerpiece: make it look like a real in-game medal, not an icon in a circle.
- LevelBadge: the level number in a chamfered stone badge, with an optional XP bar. Bone, not gold.
- AchievementCard: medal, name, challenge, rarity, XP, then the unlocked date or a progress bar with numbers.
- Add all of them to /dev/ui with sample data: every rarity, locked and unlocked, with and without an uploaded image.

Player page:
- Put the level block on the left of the header strip from step 1: LevelBadge, "Level", the number and the XP bar.
- An Achievements section above Season stats: heading, "9 of 24", a "View all" link, and up to 5 achievements: pinned
  first, in order, then the latest unlocked. Ties go to the rarer one.
- The empty state from the plan. On phones the row scrolls inside itself; the page never scrolls sideways.

New page /players/:id/achievements: the player's name and level, filters (All, Unlocked, Locked, and rarity), unlocked
first, then locked by how close they are. On your own page, pin and unpin up to 5 and reorder them with the keyboard as well
as the mouse. Add a short "How to earn XP" list read from xp_rules; never hard-code the numbers.

Also: a small LevelBadge in the account menu, and "Closest challenges" (3) on the Dashboard.

Data goes in a useAchievements composable with loading flags, and pure logic (showcase order, progress, filters) in
lib/achievements.ts with unit tests. Progress bars need proper labels, and motion must respect reduced motion.

Check it in the browser at 375px and on desktop with 0, 3 and 10+ achievements, over a bright calling card and with no
card. Run typecheck, lint, tests and build, and update CLAUDE.md.
```

## Step 5: Control center

**Built (Dec 12, 2026).** Migration `20261212050000_achievements_admin.sql`; how it works is in CLAUDE.md ("Achievements, XP and levels").

```text
Read CLAUDE.md first, then docs/achievements-levels-plan.md ("Rules for editing" and "Where it shows"). Steps 2 to 4 are
done. Add Control center → Content → Achievements (/admin/achievements, Admin and Staff), following how
AdminCallingCardsView and useCallingCardAdmin work.

- List: medal, name, challenge, rarity, XP, how many players have it, status. Filters for active and retired.
- Create and edit form: name, challenge text, type in plain words ("Kills in one map"), target, optional mode and season,
  rarity, icon, optional image. Show a live preview of the medal and suggest the challenge text from the type, target and
  mode. Once someone has unlocked it, show the goal fields as read-only with the reason.
- Before saving a new one, show how many players would unlock it right away, with the database doing the count.
- Image upload: square, resized in the browser to 512×512 WebP, transparency kept, with the old file removed when it's
  replaced.
- Retire and restore; delete only while nobody has it.
- Give and take back by-hand achievements: player search, a required reason, and the PublicLogNotice.
- An "XP values" section that only Admins can edit. Before saving, warn that it changes everyone's level.

The database already enforces the permissions; confirm each one from the site too. Run typecheck, lint, tests and build,
check it at 375px, and update CLAUDE.md and docs/roles-audit.md.
```

## Step 6: Calling card levels

```text
Read CLAUDE.md first (the two calling card sections), then docs/achievements-levels-plan.md ("Calling card levels"). Step 2
is done. Add level requirements to calling cards.

Database (additive migration):
- calling_cards.min_level, 1 to 50, default 1.
- A small builtin_calling_cards table (card_id, min_level) for the three built-in designs, seeded at 1. Public read,
  is_admin() writes, audited.
- Extend profiles_calling_card_valid: when the equipped card changes, the player's level must be at least the card's
  level. It returns early for built-in ids today, so make sure they are checked too. No progress row means level 1. The
  error says the level needed and the player's level.
- A player keeps an equipped card if its level goes up or their own level drops. Removing a card always works.

Site:
- /calling-cards: your level and progress at the top, with what unlocks next. Sort by level, then newest. Locked cards are
  dimmed with a lock and "Level 10", and have no Equip button. Add an "Unlocked" filter. Show the database's message if
  equipping is refused.
- Control center → Calling cards: a "Level required" field when adding and editing, the level in the list, and the same
  setting for the built-in designs. When raising a level, say how many players have the card on and that they keep it.

Leave every card at level 1. I'll set the levels myself.

Extend uploaded_calling_cards_test.sql and calling_card_test.sql: too low is refused for uploaded and built-in cards, the
exact level works, an equipped card survives a higher requirement, removing works. Regenerate types, run typecheck, lint,
tests and build, check it at 375px, and update CLAUDE.md.
```

## Step 7: Unlock messages

```text
Read CLAUDE.md first (the bot scheduler, outbox and channel guide parts), then docs/achievements-levels-plan.md. Steps 2 to
4 are done. Tell players when they unlock something.

Site: when a signed-in player has unlocked achievements they haven't seen, show one toast with the medal, name and XP. With
more than one, show a single "3 achievements unlocked" toast that links to their achievements page. Show a level-up the
same way, including any calling cards it unlocks. Mark them as seen. Never show it over the loading screen.

Discord: a new optional channel key "achievements" (Admin → Discord). Post only Epic and Legendary unlocks and every 10th
level: player name, medal name, challenge and a link to their achievements page. No pings. One post per player per scheduler
pass, even if they unlocked several. No channel set = nothing is posted.

Send it through notifications_outbox, each unlock announced at most once, even if it is lost and earned again after a
corrected result. Nothing from the Season 1 backfill or a later bulk recalculation (a new achievement, changed XP values) is
posted or toasted one by one.

Keep the message builders pure in supabase/functions/_shared with Deno tests, and add the channel's text to help.ts and
docs/discord-server-text.md. Deploy the functions that changed. Run typecheck, lint, all tests and build, and update
CLAUDE.md.
```

## Optional: image prompt for custom medals

The drawn medals are enough to launch. For custom art on the Legendary ones, use this in an image generator and upload the
result in the Control center:

```text
A single round military medal seen straight on, centered, carved from cracked bone-white stone with dark ash in the cracks,
blade-like curved edges, a thin worn gold rim, and [SUBJECT, for example: a crown over crossed blades] carved in relief.
Hard rim light from above, black and bone palette with gold only on the rim. No text, no letters, no numbers, no ribbon.
Transparent background, square, readable at 64 pixels.
```
