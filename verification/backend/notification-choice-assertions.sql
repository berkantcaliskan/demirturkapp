-- Runs in a transaction and is rolled back, so later checks see the same data.
begin;
insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data) values
  ('61000000-0000-0000-0000-000000000001', '905970000001', now(), '{}'),
  ('61000000-0000-0000-0000-000000000002', '905970000002', now(), '{}');
update public.profiles set staff_role='sales_advisor', full_name='Tercih Danışman' where id='61000000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','61000000-0000-0000-0000-000000000001',true);
select public.ensure_my_customer_record('Tercih Müşteri');
reset role;
update public.customers set assigned_advisor_id='61000000-0000-0000-0000-000000000002'
  where auth_user_id='61000000-0000-0000-0000-000000000001';

do $$
declare
  me constant uuid := '61000000-0000-0000-0000-000000000001';
  customer uuid;
  today date := (now() at time zone 'Europe/Istanbul')::date;
  c record;
  shown uuid;
  before_count bigint;
begin
  select id into customer from public.customers where auth_user_id=me;
  perform set_config('request.jwt.claim.sub',me::text,true);
  for c in
    select 'notify_message_'||x as choice, 'message' as type,
      jsonb_build_object('ticket_id',public.get_or_create_customer_ticket(x)) as data
      from unnest(array['advisor','finance','general']) x
    union all values
      ('notify_payment_reminder','reminder',jsonb_build_object('due_date',today+2)),
      ('notify_payment_reminder','reminder',jsonb_build_object('due_date',today)),
      ('notify_payment_reminder','reminder','{}'::jsonb),
      ('notify_payment_overdue','reminder',jsonb_build_object('due_date',today-2)),
      ('notify_payment_receipt','receipt','{}'::jsonb),
      ('notify_payment_receipt','approved','{}'::jsonb),
      ('notify_payment_receipt','rejected','{}'::jsonb)
  loop
    -- Every other choice off: this one still arrives.
    perform public.save_my_portal_preferences((select jsonb_object_agg(k,k=c.choice) from unnest(array[
      'notify_message_advisor','notify_message_finance','notify_message_general',
      'notify_payment_reminder','notify_payment_overdue','notify_payment_receipt']) k));
    insert into public.notifications(customer_id,title,body,type,data)
      values(customer,'Deneme','Deneme',c.type,c.data) returning id into shown;
    if not exists(select 1 from public.push_outbox where notification_id=shown) then
      raise exception '% was stopped by another choice', c.choice;
    end if;
    -- Only this choice off: it stays in the bell and is not sent.
    perform public.save_my_portal_preferences((select jsonb_object_agg(k,k<>c.choice) from unnest(array[
      'notify_message_advisor','notify_message_finance','notify_message_general',
      'notify_payment_reminder','notify_payment_overdue','notify_payment_receipt']) k));
    insert into public.notifications(customer_id,title,body,type,data)
      values(customer,'Deneme','Deneme',c.type,c.data) returning id into shown;
    if exists(select 1 from public.push_outbox where notification_id=shown)
      or not exists(select 1 from public.notifications where id=shown) then
      raise exception '% was not respected', c.choice;
    end if;
  end loop;
  -- Contract news has no switch; without any saved choice everything arrives.
  insert into public.notifications(customer_id,title,body,type) values(customer,'Deneme','Deneme','contract') returning id into shown;
  if not exists(select 1 from public.push_outbox where notification_id=shown) then
    raise exception 'Contract notification was stopped';
  end if;
  delete from public.user_preferences where user_id=me;
  insert into public.notifications(customer_id,title,body,type) values(customer,'Deneme','Deneme','reminder') returning id into shown;
  if not exists(select 1 from public.push_outbox where notification_id=shown) then
    raise exception 'Notifications must be on by default';
  end if;
  begin
    perform public.save_my_portal_preferences('{"notify_message_general":"no"}');
    raise exception 'Invalid notification choice was accepted';
  exception when invalid_parameter_value then null;
  end;
end $$;
rollback;
