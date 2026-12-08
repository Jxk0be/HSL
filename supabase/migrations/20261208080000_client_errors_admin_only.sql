-- Site errors are part of Health, which is Admin-only since Dec 8, 2026: Staff no longer read them.
alter policy "admins read client errors" on public.client_errors
  using ((select public.is_owner()));
