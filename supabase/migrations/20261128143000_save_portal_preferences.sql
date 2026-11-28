-- Merge preferences atomically so changing text size never resets the theme.
create or replace function public.save_my_portal_preferences(p_settings jsonb)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if (select auth.uid()) is null or jsonb_typeof(p_settings) is distinct from 'object'
    or (p_settings ? 'text_size' and p_settings->>'text_size' not in ('small','medium','large'))
    or (p_settings ? 'theme_mode' and p_settings->>'theme_mode' not in ('system','light','dark')) then
    raise exception 'Invalid preferences' using errcode='22023';
  end if;
  insert into public.user_preferences(user_id,settings,updated_at)
  values((select auth.uid()),p_settings,now())
  on conflict(user_id) do update set settings=public.user_preferences.settings||excluded.settings,updated_at=now();
end $$;
revoke all on function public.save_my_portal_preferences(jsonb) from public,anon;
grant execute on function public.save_my_portal_preferences(jsonb) to authenticated;
notify pgrst,'reload schema';
