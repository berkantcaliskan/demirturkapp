-- Message notifications say which chat they belong to: general chats also reach
-- accounting, which looked for them among its own messages.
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
        values(recipient.id,ticket.id,new.id,
          case ticket.channel when 'finance' then 'Muhasebe: yeni mesaj'
            when 'advisor' then 'Satış danışmanı: yeni mesaj' else 'Genel sohbet: yeni mesaj' end,
          coalesce(customer_name||' size mesaj gönderdi.','Müşterinizden yeni bir mesaj var.'),
          jsonb_build_object('type','message','ticket_id',ticket.id));
    end loop;
  else
    update public.support_tickets set answered_at=now(),answered_by=new.sender_id where id=ticket.id;
    insert into public.notifications(customer_id,title,body,type,data)
      values(ticket.customer_id,'Yeni mesajınız var',
        case ticket.channel when 'finance' then 'Muhasebeden yeni bir mesaj aldınız.'
          when 'advisor' then 'Satış danışmanınızdan yeni bir mesaj aldınız.'
          else 'Demirtürk ekibinden yeni bir mesaj aldınız.' end,
        'message',jsonb_build_object('ticket_id',ticket.id));
  end if;
  return new;
end;
$$;
