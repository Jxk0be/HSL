-- The trigger functions from division_rank_ranges kept Supabase's default EXECUTE grants (the security advisor
-- flags them). Triggers don't need the caller to have EXECUTE, so take them away.
revoke execute on function public.divisions_rank_overlap() from anon, authenticated;
revoke execute on function public.team_members_record_rank() from anon, authenticated;
revoke execute on function public.free_agent_posts_record_rank() from anon, authenticated;
