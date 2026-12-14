-- Admins see everyone's playoff pick'em brackets, also while picks are open (owner, Dec 14, 2026).
-- Staff, casters and players still only read their own.
drop policy "pickem_brackets: own read" on public.pickem_brackets;
create policy "pickem_brackets: own and Admins read" on public.pickem_brackets for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_owner()));
