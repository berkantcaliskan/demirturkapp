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

-- Every channel, both ways: the right people hear of it and can read it.
reset role;
create temp table chat_channels(channel text, ticket uuid, answerer uuid, staff_title text, customer_body text) on commit drop;
grant all on chat_channels to authenticated;
do $$
declare
  c record;
begin
  perform set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
  insert into chat_channels values
    ('general',public.get_or_create_customer_ticket('general'),null,'Genel sohbet: yeni mesaj','Demirtürk ekibinden yeni bir mesaj aldınız.'),
    ('finance',public.get_or_create_customer_ticket('finance'),null,'Muhasebe: yeni mesaj','Muhasebeden yeni bir mesaj aldınız.'),
    ('advisor',public.get_or_create_customer_ticket('advisor'),null,'Satış danışmanı: yeni mesaj','Satış danışmanınızdan yeni bir mesaj aldınız.');
  update chat_channels x set answerer=coalesce(t.assigned_staff_id,'60000000-0000-0000-0000-000000000004')
    from public.support_tickets t where t.id=x.ticket;
  if not exists(select 1 from chat_channels x join public.profiles p on p.id=x.answerer
      where x.channel='finance' and p.staff_role='accounting')
    or not exists(select 1 from chat_channels where channel='advisor' and answerer='60000000-0000-0000-0000-000000000003') then
    raise exception 'Chat routed to the wrong person';
  end if;
end $$;
set local role authenticated;
do $$
declare
  c record;
begin
  for c in select * from chat_channels loop
    perform set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
    insert into public.ticket_messages(ticket_id,sender_id,body) values(c.ticket,auth.uid(),'Soru '||c.channel);
    perform set_config('request.jwt.claim.sub',c.answerer::text,true);
    if not exists(select 1 from public.staff_notifications where ticket_id=c.ticket and title=c.staff_title and not is_read)
      or not exists(select 1 from public.ticket_messages where ticket_id=c.ticket and body='Soru '||c.channel) then
      raise exception 'Staff missed the % message', c.channel;
    end if;
    -- The app clears the bell for one chat with this filter.
    update public.staff_notifications set is_read=true where data->>'ticket_id'=c.ticket::text and not is_read;
    if exists(select 1 from public.staff_notifications where ticket_id=c.ticket and not is_read) then
      raise exception 'Staff bell not cleared for %', c.channel;
    end if;
    insert into public.ticket_messages(ticket_id,sender_id,body) values(c.ticket,auth.uid(),'Yanıt '||c.channel);
    perform set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',true);
    if not exists(select 1 from public.notifications where data->>'ticket_id'=c.ticket::text and type='message' and body=c.customer_body)
      or not exists(select 1 from public.ticket_messages where ticket_id=c.ticket and body='Yanıt '||c.channel) then
      raise exception 'Customer missed the % answer', c.channel;
    end if;
    update public.notifications set is_read=true where data->>'ticket_id'=c.ticket::text and not is_read;
    if exists(select 1 from public.notifications where data->>'ticket_id'=c.ticket::text and not is_read) then
      raise exception 'Customer bell not cleared for %', c.channel;
    end if;
  end loop;
end $$;
reset role;
do $$ begin
  if exists(select 1 from public.staff_notifications n join chat_channels c on c.ticket=n.ticket_id
      where c.channel in ('finance','advisor') and n.staff_user_id<>c.answerer) then
    raise exception 'A private chat notified someone else';
  end if;
end $$;
rollback;
