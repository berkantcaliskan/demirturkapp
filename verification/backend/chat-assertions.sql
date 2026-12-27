-- Runs in a transaction and is rolled back, so later checks see the same data.
begin;
insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data) values
  ('60000000-0000-0000-0000-000000000001', '905980000001', now(), '{}'),
  ('60000000-0000-0000-0000-000000000002', '905980000002', now(), '{}'),
  ('60000000-0000-0000-0000-000000000003', '905980000003', now(), '{}'),
  ('60000000-0000-0000-0000-000000000004', '905980000004', now(), '{}');
update public.profiles set staff_role='sales_advisor', full_name='Deniz Danışman' where id='60000000-0000-0000-0000-000000000003';
update public.profiles set staff_role='sales_advisor', full_name='Ekin Başka' where id='60000000-0000-0000-0000-000000000004';

set local role authenticated;
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000002',true);
select public.ensure_my_customer_record('Sohbet İki');
select set_config('chat.other',public.get_or_create_customer_ticket('general')::text,true);
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
select public.ensure_my_customer_record('Sohbet Bir');
select set_config('chat.ticket',public.get_or_create_customer_ticket('general')::text,true);
insert into public.ticket_messages(ticket_id,sender_id,body) values(current_setting('chat.ticket')::uuid,auth.uid(),'Merhaba');

-- An advisor the customer is not assigned to answers the general chat.
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000003',true);
insert into public.ticket_messages(ticket_id,sender_id,body) values(current_setting('chat.ticket')::uuid,auth.uid(),'Buyurun');
do $$ begin
  if exists(select 1 from public.customers where full_name='Sohbet Bir')
    or not exists(select 1 from public.inbox_customer_names()
      where ticket_id=current_setting('chat.ticket')::uuid and customer_name='Sohbet Bir') then
    raise exception 'Advisor inbox name scope failed';
  end if;
  if (select count(*) from public.ticket_senders(current_setting('chat.ticket')::uuid)) <> 2
    or not exists(select 1 from public.ticket_senders(current_setting('chat.ticket')::uuid) where sender_name='Sohbet Bir' and not is_staff)
    or not exists(select 1 from public.ticket_senders(current_setting('chat.ticket')::uuid) where sender_name='Deniz Danışman' and is_staff) then
    raise exception 'Advisor cannot tell the people in a chat apart';
  end if;
  if not exists(select 1 from public.staff_notifications where staff_user_id=auth.uid()
      and ticket_id=current_setting('chat.ticket')::uuid and body='Sohbet Bir size mesaj gönderdi.') then
    raise exception 'Staff notification does not name the customer';
  end if;
end $$;

-- The customer sees a first name only; everyone else's chat stays closed.
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
do $$ begin
  if not exists(select 1 from public.ticket_senders(current_setting('chat.ticket')::uuid) where sender_name='Deniz' and is_staff)
    or exists(select 1 from public.inbox_customer_names())
    or (select count(*) from public.support_tickets) <> 1 then
    raise exception 'Customer chat name scope failed';
  end if;
end $$;
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000002',true);
do $$ begin
  if exists(select 1 from public.ticket_senders(current_setting('chat.ticket')::uuid))
    or exists(select 1 from public.ticket_messages where ticket_id=current_setting('chat.ticket')::uuid)
    or exists(select 1 from public.support_tickets where id=current_setting('chat.ticket')::uuid) then
    raise exception 'Another customer can see this chat';
  end if;
end $$;

-- A private advisor chat reveals nothing to other advisors.
reset role;
update public.customers set assigned_advisor_id='60000000-0000-0000-0000-000000000003' where full_name='Sohbet Bir';
set local role authenticated;
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
select set_config('chat.private',public.get_or_create_customer_ticket('advisor')::text,true);
insert into public.ticket_messages(ticket_id,sender_id,body) values(current_setting('chat.private')::uuid,auth.uid(),'Özel');
select set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000004',true);
do $$ begin
  if exists(select 1 from public.ticket_senders(current_setting('chat.private')::uuid))
    or exists(select 1 from public.inbox_customer_names() where ticket_id=current_setting('chat.private')::uuid)
    or has_function_privilege('anon','public.ticket_senders(uuid)','execute')
    or has_function_privilege('anon','public.inbox_customer_names()','execute') then
    raise exception 'Private advisor chat leaked';
  end if;
end $$;
rollback;
