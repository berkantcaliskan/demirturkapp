-- The CRM spells one project in several ways ("YENİŞEHİR 3.ETAP", "ALMİNA EVLERİ 2 B GİRİŞ D:3").
-- Store one name per project so that customers see it consistently and receive their project's videos.
-- Entrance/flat text after the number is dropped: the unit has its own field. Unknown names stay as written.
begin;

create function portal_private.canonical_project_name(p_name text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  plain text := btrim(regexp_replace(lower(translate(coalesce(p_name, ''),
    'İIıĞğÜüŞşÖöÇçÂâÎîÛû', 'iiigguussooccaaiiuu')), '[^a-z0-9]+', ' ', 'g'));
  found text[] := regexp_match(plain, '^(yenisehir|almina|asel doga)( evleri)? ?([0-9]{1,2})( .*)?$');
begin
  if found is null then return p_name; end if;
  return case found[1] when 'yenisehir' then 'Yenişehir ' when 'almina' then 'Almina ' else 'Asel Doğa Evleri ' end
    || found[3]::integer;
end $$;
revoke all on function portal_private.canonical_project_name(text) from public, anon, authenticated;

create function portal_private.set_canonical_project_name()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.project_name := portal_private.canonical_project_name(new.project_name);
  return new;
end $$;
revoke all on function portal_private.set_canonical_project_name() from public, anon, authenticated;

create trigger canonical_project_name before insert or update of project_name on public.crm_customer_transfers
  for each row execute function portal_private.set_canonical_project_name();
create trigger canonical_project_name before insert or update of project_name on public.customers
  for each row execute function portal_private.set_canonical_project_name();
create trigger canonical_project_name before insert or update of project_name on public.project_videos
  for each row execute function portal_private.set_canonical_project_name();

update public.crm_customer_transfers set project_name = project_name
  where project_name is distinct from portal_private.canonical_project_name(project_name);
update public.customers set project_name = project_name
  where project_name is distinct from portal_private.canonical_project_name(project_name);
update public.project_videos set project_name = project_name
  where project_name is distinct from portal_private.canonical_project_name(project_name);

commit;
