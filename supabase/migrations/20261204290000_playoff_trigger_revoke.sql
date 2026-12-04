-- The playoff advance trigger function is only for its trigger: nobody calls it directly.
revoke execute on function public.matches_playoff_advance() from public, anon, authenticated;
