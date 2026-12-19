-- Project videos: each customer sees only their own project, only full staff can change the list.
begin;
insert into auth.users(id,phone,phone_confirmed_at,raw_user_meta_data) values
  ('50000000-0000-0000-0000-000000000001','905990008001',now(),'{"full_name":"Video customer A"}'),
  ('50000000-0000-0000-0000-000000000002','905990008002',now(),'{"full_name":"Video customer B"}'),
  ('50000000-0000-0000-0000-000000000003','905990008003',now(),'{"full_name":"Video advisor"}'),
  ('50000000-0000-0000-0000-000000000004','905990008004',now(),'{"full_name":"Video manager"}');
update public.profiles set staff_role='sales_advisor' where id='50000000-0000-0000-0000-000000000003';
update public.profiles set staff_role='management' where id='50000000-0000-0000-0000-000000000004';

set role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000001',false);
select set_config('audit.video_a',public.ensure_my_customer_record('Video customer A')::text,false);
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000002',false);
select set_config('audit.video_b',public.ensure_my_customer_record('Video customer B')::text,false);
reset role;
update public.customers set contract_number='VIDEO-A',contract_status='approved',project_name='YENİŞEHİR  3'
  where id=current_setting('audit.video_a')::uuid;
update public.customers set contract_number='VIDEO-B',contract_status='approved',project_name='Asel Doğa Evleri'
  where id=current_setting('audit.video_b')::uuid;

do $$ begin
  if public.project_key('YENİŞEHİR  3') <> 'yenisehir3' or public.project_key('Yenişehir-3') <> 'yenisehir3'
    or public.project_key('ASEL DOĞA EVLERI') <> public.project_key('Asel Doğa Evleri')
    or public.project_key('Asel Doğa Evleri') = public.project_key('Asel Doğa Evleri 3') then
    raise exception 'Project names do not compare correctly';
  end if;
  if has_table_privilege('anon','public.project_videos','select')
    or has_table_privilege('authenticated','public.project_videos','update')
    or has_column_privilege('authenticated','public.project_videos','created_by','insert') then
    raise exception 'Unexpected project video privileges';
  end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000004',false);
insert into public.project_videos(project_name,title,instagram_url) values
  ('Yenişehir 3','Kaba inşaat','https://www.instagram.com/reel/VIDEO_AAA/'),
  ('Asel Doğa Evleri','Temel','https://www.instagram.com/reel/VIDEO_BBB/'),
  ('Asel Doğa Evleri 3','Çatı','https://www.instagram.com/p/VIDEO_CCC/');
do $$ begin
  if (select count(*) from public.project_videos where created_by=auth.uid()) <> 3 then raise exception 'Manager cannot list videos'; end if;
  begin
    insert into public.project_videos(project_name,instagram_url) values('YENİŞEHİR 3','https://www.instagram.com/reel/VIDEO_AAA/');
    raise exception 'Duplicate video accepted';
  exception when unique_violation then null; end;
  begin
    insert into public.project_videos(project_name,instagram_url) values('Yenişehir 3','https://instagram.com.evil.example/reel/VIDEO_AAA/');
    raise exception 'Foreign link accepted';
  exception when check_violation then null; end;
end $$;

select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000001',false);
do $$ begin
  if (select array_agg(title) from public.project_videos) is distinct from array['Kaba inşaat'] then raise exception 'Customer A project scope failed'; end if;
  begin
    insert into public.project_videos(project_name,instagram_url) values('Yenişehir 3','https://www.instagram.com/reel/VIDEO_DDD/');
    raise exception 'Customer added a video';
  exception when insufficient_privilege then null; end;
  delete from public.project_videos;
  if found then raise exception 'Customer deleted a video'; end if;
end $$;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000002',false);
do $$ begin
  if (select array_agg(title) from public.project_videos) is distinct from array['Temel'] then raise exception 'Customer B project scope failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000003',false);
do $$ begin
  if (select count(*) from public.project_videos) <> 3 then raise exception 'Advisor cannot preview videos'; end if;
  delete from public.project_videos;
  if found then raise exception 'Advisor deleted a video'; end if;
end $$;

reset role;
update public.customers set contract_status='pending' where id=current_setting('audit.video_a')::uuid;
update public.customers set project_name='' where id=current_setting('audit.video_b')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000001',false);
do $$ begin
  if exists(select 1 from public.project_videos) then raise exception 'Pending contract reads videos'; end if;
end $$;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000002',false);
do $$ begin
  if exists(select 1 from public.project_videos) then raise exception 'Customer without a project reads videos'; end if;
end $$;
reset role;

-- CRM spellings of one project are stored under one name; other names stay as written.
do $$ declare spelling text[]; begin
  foreach spelling slice 1 in array array[
    ['YENİŞEHİR 3.ETAP','Yenişehir 3'], ['Yenişehir 3','Yenişehir 3'], ['YENİŞEHİR 2.ETAP','Yenişehir 2'],
    ['ALMİNA 2 EVLERİ','Almina 2'], ['ALMİNA EVLERİ 2 B GİRİŞ D:3','Almina 2'], ['Almina 2','Almina 2'],
    ['ASEL DOĞA EVLERİ 3','Asel Doğa Evleri 3'], ['Asel Doğa Evleri','Asel Doğa Evleri'],
    ['Yenişehir','Yenişehir'], ['Demo Proje 3','Demo Proje 3'], ['','']
  ] loop
    if portal_private.canonical_project_name(spelling[1]) is distinct from spelling[2] then
      raise exception 'Wrong project name for %: %', spelling[1], portal_private.canonical_project_name(spelling[1]);
    end if;
  end loop;
end $$;
update public.customers set contract_status='approved',project_name='YENİŞEHİR 3.ETAP' where id=current_setting('audit.video_a')::uuid;
do $$ begin
  if (select project_name from public.customers where id=current_setting('audit.video_a')::uuid) <> 'Yenişehir 3' then
    raise exception 'Customer project name was not normalised';
  end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000004',false);
insert into public.project_videos(project_name,title,instagram_url) values('YENİŞEHİR 3.ETAP','Cephe','https://www.instagram.com/reel/VIDEO_EEE/');
select set_config('request.jwt.claim.sub','50000000-0000-0000-0000-000000000001',false);
do $$ begin
  if (select array_agg(title order by title) from public.project_videos) is distinct from array['Cephe','Kaba inşaat'] then
    raise exception 'Customer with a CRM project spelling misses videos';
  end if;
end $$;
reset role;
rollback;
