# Scrims (practice matches between league teams)

Added Dec 28, 2026 (owner: "Scrim Finder (website and bot, let's add a channel for these too)"). Migration `scrims`, tests `supabase/tests/scrims_test.sql` (12 checks), `src/lib/__tests__/scrims.spec.ts`, `src/views/__tests__/ScrimsView.spec.ts`, `_shared/scrim_messages_test.ts`.

A team posts a time on `/scrims` (Play menu) or in #scrims. The first other team to accept gets it, and the bot opens a private channel for the two. **Nothing counts**: no `matches` row, no result, stats, XP, check-in or forfeit. Scrims only read `matches`, to refuse a time too close to a league match.

## Rules (all in Postgres; `lib/scrims.ts` repeats the ones the form can check)
- Who: captain, co-captains or manager (`is_captain_of_for`) of an approved, unbanned team of the active season, not banned themselves. Any division can play any other.
- Start 15 minutes to 14 days ahead. Best of 1, 3, 5 or 7. Note up to 200 characters.
- At most 3 open posts per team, 1 hour apart, and 12 posts a day (each one is a Discord message).
- 2 hours between a team's set scrims, and from its league matches that have a time. Checked when posting and when accepting. A league match scheduled later doesn't move a scrim: the teams call it off themselves.
- Accepting takes down both teams' other open posts within 2 hours.
- The poster takes an open post down; either team can call a set scrim off until it starts.
- Staff (not on either team; Admins exempt) take one down with a public reason: `admin_remove_scrim`, audit action `scrim_removed`. Captains' own actions aren't in the audit log.

## Database
- `scrims` has **no grants**. The site uses `scrim_board()` (public), `scrim_post`, `scrim_accept`, `scrim_cancel`; the bot uses the `_as` versions, `cancelable_scrims_for` and `scrims_tidy` (service role).
- `scrim_board()` gives each open scrim a `problem` for the viewer's team, and `channel_id` only to the two teams.
- One advisory lock (`hsl.scrims`) covers every action, so a post can't be taken twice.
- `scrim_activity` (public read, one row) is what open pages listen to.
- Status is `open`, `set` or `canceled`; "over" is just a past `starts_at`. The Discord columns belong to the bot: `discord_done_at` means there's nothing left to do.
- Bell notices: `scrim_set` to both rosters, `scrim_canceled` to the team that didn't call it off.

## Discord (`_shared/scrim_messages.ts` pure, `_shared/scrim_flow.ts` I/O, `discord-interactions/scrim.ts`)
- #scrims (channel key `scrims`): the scheduler makes it in #teams-recruiting's category (else #free-agents') when none is set. Everyone reads, only the bot posts. The first post has **Post a scrim** (opens a form); each scrim has **Accept**, turns into "Taken", and is deleted at the start or when it's called off.
- Private channel `scrim-ABC-vs-XYZ` in a "Scrims" category: both team roles and HSL Staff. It pings both rosters, reminds them an hour before, has **Call it off** (asks first), and is deleted 6 hours after the start, or 1 hour after being called off. The season cleanup removes the empty category.
- `/scrim post`, `/scrim list`, `/scrim cancel`. Days and times are Eastern; `parseDayInput` reads "today", "fri", "1/9", "Jan 9".
- Every change queues `scrim_changed` (discord-sync). The scheduler repeats the same sync for unfinished scrims, so a failed post is retried within 5 minutes. Posts and channels are claimed on the row first.
