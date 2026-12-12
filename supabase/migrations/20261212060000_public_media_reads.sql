-- Storage only deletes files the person can also see, and these buckets had no read policy, so every replaced
-- or removed image stayed behind. One policy per bucket with the same condition as its delete policy. The
-- images themselves are public by URL; this only adds listing and deleting for the people who manage them.
create policy "calling-cards: admin reads" on storage.objects for select to authenticated
  using (bucket_id = 'calling-cards' and (select public.is_admin()));

create policy "map-media: admin reads" on storage.objects for select to authenticated
  using (bucket_id = 'map-media' and (select public.is_admin()));

create policy "season-media: owner reads" on storage.objects for select to authenticated
  using (bucket_id = 'season-media' and (select public.is_owner()));

create policy "team-logos: captains and staff read" on storage.objects for select to authenticated
  using (
    bucket_id = 'team-logos'
    and (
      public.is_captain_of(public.try_uuid((storage.foldername(name))[1]))
      or public.can_staff_team(public.try_uuid((storage.foldername(name))[1]))
    )
  );
