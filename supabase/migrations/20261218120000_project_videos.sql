-- Construction progress videos (Instagram links) per project.
-- Customers read only the videos of the project on their own approved contract.

-- Project names are free text. Compare them without case, Turkish letters, spaces or punctuation.
-- Keep in step with projectKey() in lib/models/project_video.dart.
create function public.project_key(p_name text)
returns text language sql immutable parallel safe set search_path = '' as $$
  select regexp_replace(lower(translate(coalesce(p_name, ''),
    'İIıĞğÜüŞşÖöÇçÂâÎîÛû', 'iiigguussooccaaiiuu')), '[^a-z0-9]+', '', 'g')
$$;
revoke all on function public.project_key(text) from public, anon;
grant execute on function public.project_key(text) to authenticated, service_role;

create table public.project_videos (
  id uuid primary key default gen_random_uuid(),
  project_name text not null check (char_length(btrim(project_name)) between 1 and 200),
  project_key text not null generated always as (public.project_key(project_name)) stored,
  title text not null default '' check (char_length(title) <= 120),
  instagram_url text not null
    check (instagram_url ~ '^https://www\.instagram\.com/(reel|p)/[A-Za-z0-9_-]{5,64}/$'),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint project_videos_key_present check (project_key <> ''),
  constraint project_videos_once_per_project unique (project_key, instagram_url)
);
alter table public.project_videos enable row level security;

revoke all on public.project_videos from public, anon, authenticated;
grant select, delete on public.project_videos to authenticated;
grant insert (project_name, title, instagram_url) on public.project_videos to authenticated;
grant all on public.project_videos to service_role;

create policy portal_active_account on public.project_videos as restrictive for all to authenticated
  using ((select public.portal_account_active())) with check ((select public.portal_account_active()));
create policy project_videos_read on public.project_videos for select to authenticated using (
  (select public.is_staff())
  or project_key in (
    select public.project_key(c.project_name) from public.customers c
    where c.auth_user_id = (select auth.uid()) and c.contract_status = 'approved'
  )
);
create policy project_videos_add on public.project_videos for insert to authenticated
  with check ((select public.can_manage_finance()));
create policy project_videos_remove on public.project_videos for delete to authenticated
  using ((select public.can_manage_finance()));
