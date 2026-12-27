-- Names for the people in a conversation. Row access stays unchanged: advisors
-- still cannot read other customers' records, they only learn who is writing.
create function public.ticket_senders(p_ticket_id uuid)
returns table (sender_id uuid, sender_name text, is_staff boolean)
language sql stable security definer set search_path = '' as $$
  select p.id,
    case
      when p.role = 'admin'::public.app_role or p.staff_role is not null then
        -- Customers see colleagues by first name, as elsewhere in the app.
        case when (select public.is_staff()) then btrim(p.full_name)
          else split_part(btrim(p.full_name), ' ', 1) end
      else coalesce((select c.full_name from public.customers c where c.auth_user_id = p.id), p.full_name)
    end,
    p.role = 'admin'::public.app_role or p.staff_role is not null
  from public.profiles p
  where (select public.portal_account_active())
    and (select public.can_access_ticket(p_ticket_id))
    and exists (select 1 from public.ticket_messages m where m.ticket_id = p_ticket_id and m.sender_id = p.id);
$$;
revoke all on function public.ticket_senders(uuid) from public, anon;
grant execute on function public.ticket_senders(uuid) to authenticated;

-- Customer names for the staff inbox, limited to the conversations it may open.
create function public.inbox_customer_names()
returns table (ticket_id uuid, customer_name text)
language sql stable security definer set search_path = '' as $$
  select t.id, c.full_name
  from public.support_tickets t join public.customers c on c.id = t.customer_id
  where (select public.portal_account_active())
    and (select public.is_staff())
    and public.can_access_ticket(t.id);
$$;
revoke all on function public.inbox_customer_names() from public, anon;
grant execute on function public.inbox_customer_names() to authenticated;

-- Staff notifications name the customer; the message text stays out of them.
create or replace function public.notify_for_ticket_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  ticket public.support_tickets%rowtype;
  recipient record;
  customer_sender boolean;
  customer_name text;
begin
  select * into ticket from public.support_tickets where id=new.ticket_id;
  select exists(select 1 from public.customers c where c.id=ticket.customer_id and c.auth_user_id=new.sender_id)
    into customer_sender;
  if customer_sender then
    select nullif(btrim(c.full_name),'') into customer_name from public.customers c where c.id=ticket.customer_id;
    for recipient in select p.id from public.profiles p
      where (ticket.channel in ('advisor','finance') and p.id=ticket.assigned_staff_id)
        or (ticket.channel='general' and (p.staff_role in ('sales_advisor','accounting','management') or p.role='admin'))
    loop
      insert into public.staff_notifications(staff_user_id,ticket_id,message_id,title,body,data)
        values(recipient.id,ticket.id,new.id,'Yeni müşteri mesajı',
          coalesce(customer_name||' size mesaj gönderdi.','Müşterinizden yeni bir mesaj var.'),
          jsonb_build_object('type','message','ticket_id',ticket.id));
    end loop;
  else
    update public.support_tickets set answered_at=now(),answered_by=new.sender_id where id=ticket.id;
    insert into public.notifications(customer_id,title,body,type,data)
      values(ticket.customer_id,'Yeni mesajınız var','Demirtürk ekibinden yeni bir mesaj aldınız.','message',
        jsonb_build_object('ticket_id',ticket.id));
  end if;
  return new;
end;
$$;

notify pgrst, 'reload schema';
