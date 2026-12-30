# Discord server: setup guide and channel text

How to build the Hell Sent League server from scratch and connect it to the bot and the
site, in order. Part 1 is the walkthrough; parts 2–4 are copy-paste text and reference.
Each text block is one Discord message (under the 2000-character limit). Replace `https://thehellsentleague.netlify.app`
with the live site URL and `#channel` placeholders with real channel mentions.

The website rulebook is the official version. The bot posts the #rules summary from
`rules/discord-summary.md`, which quotes it by section number; when the rulebook changes, update it in the same edit.

HSL has its own Discord application and bot (build step 3) and its own Supabase project
(`scyhqkkyuvtdojxyffzj`). Build step 12 walks through this server setup again for HSL.

---

## 1. Setup, in order

### Step 1: Name the bot (Discord Developer Portal)

1. https://discord.com/developers/applications → your bot's application.
2. **General Information:** name `HSL Bot`, app icon = `apps/web/src/assets/brand/emblem.png`.
   Set **Interactions Endpoint URL** to
   `https://scyhqkkyuvtdojxyffzj.supabase.co/functions/v1/discord-interactions` once the functions are
   deployed (build step 3).
3. **Bot:** same username and avatar. Keep the token in your password manager.

Do this before inviting the bot: its role in the server is named after it when it joins.

### Step 2: Create the server

1. Discord → **+** → Create My Own → For a club or community. Name it `Hell Sent League`,
   icon = `emblem.png`.
2. Server Settings → **Enable Community** and follow the prompts. Community is needed for Onboarding,
   rules screening, announcement channels and Stage channels.
3. User Settings → Advanced → turn on **Developer Mode** (gives you "Copy ID" on right-click).
4. Right-click the server icon → **Copy Server ID**.

### Step 3: Point the bot at the server

1. Supabase dashboard → Edge Functions → **Secrets** → edit `DISCORD_GUILD_ID` → paste the server ID.
   If the site URL changed (Netlify rename), update `SITE_URL` here too.
2. On your computer, set `DISCORD_GUILD_ID` to the same ID in the repo-root `.env`.

### Step 4: Invite the bot

Open this link (with the HSL application ID filled in) and pick the server. It asks for exactly the permissions the bot uses:

https://discord.com/oauth2/authorize?client_id=<HSL_APPLICATION_ID>&permissions=361099423248&scope=bot%20applications.commands

(View Channels, Manage Roles, Manage Channels, Send Messages, Send Messages in Threads, Create Private
Threads, Manage Threads, Manage Messages (to pin its guides), Embed Links, Attach Files, Read Message
History, Mention @everyone (only for announcements you opt into), Connect, Speak, Video, Use Voice
Activity, Move Members. The voice permissions let it give each team access to its private voice channel;
Move Members lets it put 8s players into their team's voice channel.)

**Bot already in the server?** Opening the link again and authorizing updates its role's permissions.
Or tick **Move Members** on the HSL Bot role (Server Settings → Roles) yourself.

### Step 5: Register the slash commands

From the repo root: `pnpm commands:register`. It should list `/ping, /link, /help, /lfg, /8s, /schedule,
/reschedule, /preseason, /report, /dispute`. Type `/ping` in any channel: "HSL bot online." means the bot is hooked up.

### Step 6: Create the categories and channels

Make them as listed below (create a category, then its channels inside it). **Don't** create the
Captain, Player, Free Agent, HSL Admin, HSL Staff, HSL Caster or team roles, or the Team Channels category: the
bot makes those in step 8.

✍️ = you post the text from part 2 · 🤖 = the bot posts and keeps it up to date · 🔒 = read-only for @everyone

| Category            | Channel                          | Who writes                                                                         | Admin → Discord field |
| ------------------- | -------------------------------- | ---------------------------------------------------------------------------------- | --------------------- |
| **INFO**            | #start-here 🔒                   | ✍️                                                                                 | —                     |
|                     | #rules 🔒                        | 🤖 server rules and the short version of the league rules                          | #rules                |
|                     | #announcements 🔒                | staff + 🤖 season posts, "Now live", Monday recap                                  | #announcements        |
|                     | #rule-updates 🔒                 | 🤖 every rule change on the site, pinging @everyone (else in #announcements)       | #rule-updates         |
| **LEAGUE**          | #team-rosters 🔒                 | 🤖 one post per approved team                                                      | #team-rosters         |
|                     | #standings 🔒                    | 🤖 the league table                                                                | #standings            |
|                     | #match-schedule 🔒               | 🤖 one post per week                                                               | #match-schedule       |
|                     | #results 🔒                      | 🤖 confirmed results                                                               | #results              |
|                     | #player-of-the-week 🔒           | 🤖 Mondays at noon ET                                                              | #player-of-the-week   |
|                     | #achievements 🔒 (optional)      | 🤖 Epic and Legendary unlocks, every 10th level                                    | #achievements         |
|                     | #pickem 🔒 (optional)            | 🤖 Pick'em opening, last call and results (else in #announcements)                 | #pickem               |
| **COMMUNITY**       | #general                         | everyone                                                                           | —                     |
|                     | #free-agents 🔒                  | 🤖 free agent cards (posted with the pinned guide's **Post as free agent** button) | #free-agents          |
|                     | #teams-recruiting 🔒             | 🤖 team recruiting cards (captains post from My team on the site)                  | #teams-recruiting     |
|                     | #scrims 🔒                       | 🤖 practice matches: **Post a scrim** and **Accept** buttons (made by the bot)     | #scrims               |
|                     | #sub-board 🔒                    | 🤖 teams short for a match, with an **I'm available** button                       | #sub-board            |
|                     | #clips                           | everyone                                                                           | —                     |
|                     | #suggestions                     | everyone                                                                           | —                     |
| **SUPPORT**         | #disputes 🔒                     | 🤖 private threads from `/dispute`                                                 | #disputes             |
| **STAFF** (private) | #admin-only                      | 🤖 alerts that ping HSL Staff                                                       | #admin-only           |
|                     | #team-applications (optional)    | 🤖 team applications to read before approving a team; pings HSL Staff               | #team-applications    |
|                     | #caster-claims 🔒                | 🤖 matches to cast with a **Claim this match** button (casters and staff only)     | #caster-claims        |
|                     | #audit-log                       | 🤖 every manual staff action (the full log is public on the site)                  | #audit-log            |
| **VOICE**           | 🔊 Lobby                         | everyone                                                                           | —                     |
|                     | 🔊 Waiting Room                  | players waiting on staff (check-in or dispute help)                                | —                     |
|                     | 🔊 Casting Stage (Stage channel) | casters speak, everyone listens                                                    | —                     |
|                     | 🔊 Admin (private)               | staff                                                                              | —                     |
| **8s**              | #lf-8s                           | 🤖 queue post (Join / Leave / Leaderboard) and a post per match; players can chat  | #lf-8s                |
|                     | 🔊 8s Waiting Room               | queued players wait here so the bot can move them                                  | —                     |
|                     | 🔊 8s Team A                     | 🤖 Team A is moved here once teams are set                                         | 🔊 8s Team A          |
|                     | 🔊 8s Team B                     | 🤖 Team B is moved here                                                            | 🔊 8s Team B          |
| **TEAM CHANNELS**   | created by the bot               | 🤖 a private text + voice channel per approved team                                | —                     |

### Step 7: Connect the channels on the website

1. Log in on the site → **Admin → Discord** → **Channels** card.
2. For each field, right-click the matching channel in Discord → **Copy Channel ID** → paste.
   The main fields: #announcements, #results, #free-agents, #disputes, #admin-only, #team-applications (optional), #rules, #team-rosters,
   #standings, #match-schedule, #sub-board, #player-of-the-week, #achievements (optional), #pickem (optional), and for 8s #lf-8s, 🔊 8s Team A and
   🔊 8s Team B (right-click the voice channels the same way). Press **Save channels**.

### Step 8: Let the bot build its roles

On the same page press **Resync Discord**. The bot creates the roles **HSL Admin, HSL Staff, HSL Caster,
Captain, Player, Free Agent** and the **Team Channels** category, and gives you HSL Admin and HSL Staff
(you're an Admin). Staff get HSL Staff only. It's safe to run again any time something looks out of sync.

### Step 9: Order the roles

Server Settings → Roles, drag them into this order (top = most powerful). The bot can only manage
roles **below** its own, so its role must sit above everything it hands out:

1. **HSL Bot** (the bot's own role, created when it joined)
2. **HSL Admin**: tick _Display role members separately_
3. **HSL Staff**: tick _Display role members separately_
4. **HSL Caster**
5. **Captain**: tick _Display role members separately_
6. _team roles_ (one per approved team; the bot places them here automatically)
7. **Player**
8. **Free Agent**
9. **HSL 8s** (the bot makes it and gives it to everyone who has played an 8s match; you can give it to anyone else by hand)
10. @everyone

Role permissions (Server Settings → Roles → the role → Permissions). The bot uses roles for access
and labels, so they need very little:

- **HSL Staff** (every Admin has it too)**:** Manage Messages, Manage Threads, Timeout Members, Kick Members, Mute Members, Move
  Members, Manage Nicknames, View Audit Log. Not Administrator: admins don't need to edit roles or
  channels, the bot does that.
- **HSL Admin, HSL Caster, Captain, Player, Free Agent, team and division roles:** nothing beyond @everyone.
- **@everyone:** keep Discord's defaults (View Channels, Send Messages, Use Application Commands,
  Connect, Speak...). Turn **off** Mention @everyone.

### Step 10: Channel permissions

Edit Category/Channel → Permissions → add the role → set the box.

**Do this first: let the bot through.** A ✗ on @everyone in a channel also blocks the bot (Discord
applies channel denies over the permissions a role has server-wide). So before denying anything,
on each of the **INFO, LEAGUE, COMMUNITY, SUPPORT, STAFF and 8s** categories add the **HSL Bot**
role and tick ✓: View Channel, Send Messages, Send Messages in Threads, Create Private Threads,
Manage Threads, Embed Links, Attach Files, Read Message History, Manage Messages (to pin), Mention
@everyone, and on **8s** also Connect and Move Members (it moves players into 🔊 8s Team A/B). Then make every channel inside **sync to its category** (Edit Channel → Permissions →
Sync Now), so the bot's ✓ reaches it. If a channel shows "not synced", give the bot the same ✓ on
that channel too.

Then the restrictions:

> **The HSL server gives everyone a "Community" role right after they join** (onboarding). Treat
> Community as the real "everyone": put every @everyone ✗ below on **Community** as well (a ✓ on
> any role in a channel beats an @everyone ✗). Never give Community a channel ✓ for Send Messages
> in a read-only channel. The bot's own channels (team, matchup, match day, archive, preseason) deny
> View Channel to @everyone and never mention Community, so Community can't see them: leave them be.

- **🔒 read-only channels** (#start-here, #rules, #announcements, everything in LEAGUE, #sub-board,
  #disputes): @everyone → **Send Messages ✗**, **Create Public Threads ✗**. The bot still posts
  thanks to its ✓ above, and the #sub-board buttons still work. In #disputes keep **Send Messages in
  Threads ✓** so captains can talk in their private dispute threads.
- **#free-agents:** @everyone → **Send Messages ✗**, **Add Reactions ✗**. Nobody can type here, and that
  includes slash commands (Discord hides the message box). Players post with the **Post as free agent** /
  **Remove my post** buttons on the bot's pinned guide (step 11), or `/lfg post` from any other channel;
  the card always lands here.
- **8s voice channels:** a user limit of 8 on Team A/B is fine (the bot can move people into a full
  channel only if it has Move Members there, which the category ✓ above gives it).
- **#teams-recruiting:** read-only like #free-agents (@everyone → **Send Messages ✗**; the bot needs
  **Send Messages ✓** and **Embed Links ✓**). Captains post from **My team → Looking for players** on the
  site and the bot posts the card here. Set the channel ID in Admin → Discord → Bot channels.
- **#scrims:** the bot makes it next to #teams-recruiting when no channel is set. Everyone reads, only the bot posts. Each set scrim
  gets a private channel for both teams in a **Scrims** category, deleted 6 hours after the start.
- **Matchups / Match Day / Playoffs / Match Archive categories:** created by the bot (it needs **Manage Channels**,
  which it already has for team channels). Every Monday at 12:00 AM ET each of that week's regular-season
  matches gets a channel for both teams in **Matchups**, where they agree on a time with `/schedule` (any
  other fixed-time regular-season match gets its channel in **Match Day** 15 minutes before). Playoff
  series get theirs in **Playoffs** as soon as both teams are known (the quarterfinals when the bracket is
  made, later rounds within 5 minutes of the round before ending), next to **#playoff-general**, which the
  bot makes for all 8 playoff teams, HSL Staff and HSL Caster once the bracket exists (deleted when the
  season ends). Once the result is confirmed or the
  match is forfeited the teams lose access and it moves to Match Archive (admins can still read it).
  Delete old Match Archive categories between seasons if the server gets near Discord's 500-channel limit.
- **STAFF category and 🔊 Admin:** @everyone → **View Channel ✗**; HSL Staff → **View Channel ✓**.
  Sync the channels inside to the category.
- **#rule-updates:** the bot's role needs Send Messages, Embed Links and Mention @everyone there.
- **#caster-claims:** the bot makes it next to #admin-only when no channel is set. HSL Caster, HSL Staff and HSL Admin can read; only the bot posts.
- **🔊 Casting Stage:** a Stage channel; add HSL Caster (and HSL Staff) as **Stage Moderators**.
- **Team Channels category:** leave it alone. The bot sets each team channel so only that team,
  HSL Staff and the bot can see it.

### Step 11: Post the text and the guides

1. Paste the messages from part 2 into #start-here and the "pin this" channels, then pin them.
   Set the channel topics from part 3.
2. Admin → Discord → **Post channel guides**. The bot pins a "how this channel works" message (with the
   commands that work there) in #free-agents, #results, #disputes, #achievements, #admin-only and every team channel.
3. The live boards (#team-rosters, #standings, #match-schedule, #sub-board, #player-of-the-week) fill
   in by themselves within 5 minutes once there's data: approved teams, a running season, results.
   The 8s queue post appears in #lf-8s within 5 minutes of saving its channel ID.

### Step 12: Invite link and website

1. Server name → **Invite People** → Edit invite link → Expire After **Never**, Max Uses **No limit**.
2. Netlify → Site configuration → Environment variables → `VITE_DISCORD_INVITE_URL` = that link →
   redeploy (Deploys → Trigger deploy). Every "Join the Discord" button on the site uses it.

### Step 13: Check it works

- `/ping` → "HSL bot online." · `/help` in a few channels → a private explanation for each.
- `/link` → your profile link.
- You have the **HSL Admin** role.
- Admin → Discord → **Bot and sync errors** is empty. If not, the error names the problem. The
  usual ones:
  - `403 ... Missing Permissions` / `Missing Access`: that channel (or its category) has no HSL
    Bot ✓ (step 10). Fix it, then press **Post channel guides** again.
  - `404 ... Unknown Channel`: a wrong channel ID in step 7.
  - Role errors: the bot's role sits too low (step 9).

## 2. Channel text

### #start-here

```
# Welcome to the Hell Sent League 🕶️
An NA-only Call of Duty: MW4 league on the CDL ruleset for **Gold to Crimson** players. Best-of-3 series (Hardpoint, Hijack, Search & Destroy) twice a week. Entry is $25 per team, paid before your team is approved.

## Get set up (2 minutes)
**1.** Log in on the site with Discord: https://thehellsentleague.netlify.app/login
**2.** Finish your profile: Activision ID, platform, and your rank (the higher of your peak last CoD and your current rank).
**3.** Done. Your roles here update by themselves: **Free Agent** until you join a team, then your team's role and private text + voice channels.

## Find a team
• Free agents: press **Post as free agent** on the pinned message in #free-agents. It also shows on https://thehellsentleague.netlify.app/free-agents
• Captains: post what you need from **My team → Looking for players** (it shows in #teams-recruiting), invite from the site, or press **Invite to team** on a #free-agents card.
• Players: press **I'm interested** on a #teams-recruiting card and the captains get a ping.
• New teams can only register while signups are open. Mid-season, join a team through an invite.

## Around the server
📋 #team-rosters · 🏆 #standings · 📅 #match-schedule · ✅ #results · ⭐ #player-of-the-week
🤝 #scrims: practice matches between league teams. Captains post or accept one there.
🆘 #sub-board: teams short for a match. Not on a team? Press **I'm available**.
⏰ Match times: every Monday the bot opens a matchup channel for each match. Captains pick a time with `/schedule` or on the match page.
🎮 #lf-8s: casual 8s. Press **Join queue** and wait in 🔊 8s Waiting Room. At 8 players everyone votes on the mode and how teams are made (balanced by Elo, random or a captains' draft), then the bot moves you into your team's voice channel.

Stuck? Type `/help` in any channel.
```

### #rules

Nothing to paste: the bot posts the server rules and the short version of the league rules from
`rules/discord-summary.md` and edits them with every site deploy that changes that file. If messages were pasted
here by hand before, delete those once.

### #teams-recruiting (pin this)

```
# Teams recruiting
Teams looking for a starter or a sub. The bot posts them here.

**Players:** press **I'm interested** on a card. The team's captains get a ping in their team channel, and if they want you the invite comes to your DMs and your profile with Accept / Decline.
**Captains:** post from **My team → Looking for players** on the site: https://thehellsentleague.netlify.app/my-team. One post per team; edit it there. It comes down by itself once the spot is filled.

All posts are also on https://thehellsentleague.netlify.app/teams-recruiting. Not seeing a fit? Press **Post as free agent** in #free-agents so captains can find you.
```

### #sub-board (pin this)

```
# Sub board
When a team marks players out of a match and drops below 4, the bot posts here.

**Free agents:** not on a team this season? Press **I'm available** on a post. The captain is told, picks a sub on the match page, you accept in your DMs, and an admin approves (rule 4.3).
**Can't make it after all?** Press **Withdraw**.

Posts disappear once the team is covered or the match starts.
```

### #clips (pin this)

```
# Clips
Post your best plays from league matches and scrims: Medal, YouTube, Twitch or Streamable links, or upload directly.
Tag your team and the match if you can. Staff pick favorites for #announcements and socials.
Keep it to clips. Banter goes in #general.
```

### #suggestions (pin this)

```
# Suggestions
Ideas for the league, the site or the server go here, one idea per message.
React 👍 / 👎 so staff can see what people want. Staff reply in a thread when something is planned or turned down.
Bug on the site? Include the page, what you pressed, and a screenshot.
```

### #player-of-the-week (pin this)

```
# Player of the Week
Every Monday at noon ET the bot posts last week's top performer: best K/D with at least 2 maps played (ties go to kills), plus two honorable mentions. Stats are entered by the league's casters and count once a match result is confirmed.
Full season stats: https://thehellsentleague.netlify.app/leaderboard
```

### #achievements

Nothing to paste: **Post channel guides** pins the bot's own message here. The channel is optional; with no channel ID
saved, nothing is posted, and what was unlocked meanwhile is not posted later.

---

## 3. Channel topics (Edit Channel → Topic)

| Channel             | Topic                                                                                                                                  |
| ------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| #start-here         | New here? Log in on the site with Discord and your roles set themselves up.                                                            |
| #rules              | Short version here, official rulebook on the site.                                                                                     |
| #announcements      | League news from staff and the bot.                                                                                                    |
| #team-rosters       | Every approved team, kept up to date by the bot.                                                                                       |
| #standings          | The live league table. Updated after every confirmed result.                                                                          |
| #match-schedule     | This week's matches in your time zone, with results as they land.                                                                      |
| #results            | Confirmed results, posted by the bot. Wrong? Captains /dispute in your team channel.                                                   |
| #player-of-the-week | Monday noon ET: last week's top performer.                                                                                             |
| #achievements       | Epic and Legendary unlocks and every 10th level, posted by the bot.                                                                    |
| #free-agents        | Free agents: press Post as free agent on the pinned message (or /lfg post from any channel) · Captains: press Invite to team on a card |
| #teams-recruiting   | Teams looking for players (posted from My team on the site) · Players: press I'm interested                                            |
| #scrims             | Practice matches between league teams. Post one or accept one here, or on the site.                                                    |
| #sub-board          | Teams short for a match. Not on a team? Press I'm available.                                                                           |
| #clips              | Your best plays. Links or uploads.                                                                                                     |
| #suggestions        | One idea per message. 👍 / 👎 to vote.                                                                                                 |
| #disputes           | Private dispute threads. Open one with /dispute from your team channel.                                                                |

## 4. Discord settings worth turning on

- **Server Settings → Safety Setup / Onboarding → Rules Screening:** paste the six server rules so new
  members accept them before they can talk.
- **Onboarding → Default channels:** #start-here, #rules, #announcements, #general, #free-agents, #match-schedule, #standings.
- **Server Settings → Overview:** banner can use `apps/web/public/og.png`.
- **Invite link:** Server name → Invite People → Edit invite link → Expire After: **Never**, then put
  it in Netlify as `VITE_DISCORD_INVITE_URL`.
