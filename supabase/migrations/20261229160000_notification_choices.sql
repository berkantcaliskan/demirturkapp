-- Customers choose which notifications reach their phone. The row in the app's
-- bell is always written; only the push is left out.
create function portal_private.push_choice(p_type text, p_data jsonb)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when p_type='message' then 'notify_message_'||coalesce((select t.channel::text from public.support_tickets t
      where t.id::text=p_data->>'ticket_id'),'general')
    when p_type='reminder' then case
      when (p_data->>'due_date')::date < (now() at time zone 'Europe/Istanbul')::date then 'notify_payment_overdue'
      else 'notify_payment_reminder' end
    when p_type='overdue' then 'notify_payment_overdue'
    when p_type in ('receipt','approved','rejected') then 'notify_payment_receipt'
  end;
$$;
revoke all on function portal_private.push_choice(text,jsonb) from public,anon,authenticated;

create or replace function public.enqueue_notification_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare recipient uuid;
begin
  select c.auth_user_id into recipient from public.customers c where c.id=new.customer_id;
  if recipient is not null and not exists(select 1 from public.user_preferences p
      where p.user_id=recipient and p.settings->>portal_private.push_choice(new.type,new.data)='false') then
    insert into public.push_outbox(notification_id,recipient_user_id,title,body,data)
      values(new.id,recipient,new.title,new.body,
        new.data || jsonb_build_object('notification_id',new.id,'type',new.type));
  end if;
  return new;
end;
$$;

create or replace function public.save_my_portal_preferences(p_settings jsonb)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if (select auth.uid()) is null or jsonb_typeof(p_settings) is distinct from 'object'
    or (p_settings ? 'text_size' and p_settings->>'text_size' not in ('small','medium','large'))
    or (p_settings ? 'theme_mode' and p_settings->>'theme_mode' not in ('system','light','dark'))
    or exists(select 1 from jsonb_each(p_settings) s where s.key like 'notify\_%' and jsonb_typeof(s.value)<>'boolean') then
    raise exception 'Invalid preferences' using errcode='22023';
  end if;
  insert into public.user_preferences(user_id,settings,updated_at)
  values((select auth.uid()),p_settings,now())
  on conflict(user_id) do update set settings=public.user_preferences.settings||excluded.settings,updated_at=now();
end $$;
notify pgrst,'reload schema';
