-- Automated "players not in the Discord" warnings (rule 3.13) are claimed in bot_events with no
-- match (kind 'discord_warn:<slot>', team_id set). The main unique index treats a null match_id
-- as distinct, so this narrow index makes each team's slot claimable exactly once.
create unique index bot_events_discord_warn_once_idx
  on public.bot_events (team_id, kind)
  where match_id is null and kind like 'discord_warn:%';
