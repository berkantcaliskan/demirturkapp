-- e-Demirtürk'te "Ödendi" yapılan senet için müşteriye "Ödemenizi aldık" bildirimi.
-- Yalnızca mevcut bir CRM senedi ödenmemişken ödendiye döndüğünde gider:
--  * ilk bağlamada gelen geçmiş ödemeler satır olarak eklenir (INSERT), bildirim üretmez;
--  * dekontu onaylanan senet zaten "Ödemeniz onaylandı" almıştır, ikinci bildirim gitmez;
--  * aynı senet aynı ödeme tarihiyle yeniden işaretlenirse tekrar gitmez (event_key).
CREATE FUNCTION public.notify_crm_note_paid() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.crm_plan_id IS NULL OR NEW.crm_archived OR NEW.status <> 'paid' OR OLD.status = 'paid' THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.customers c WHERE c.id = NEW.customer_id AND c.auth_user_id IS NOT NULL)
    OR EXISTS (SELECT 1 FROM public.payment_submissions s WHERE s.note_id = NEW.id AND s.status = 'approved')
  THEN RETURN NEW; END IF;
  INSERT INTO public.notifications(customer_id, title, body, type, data, event_key)
  VALUES (NEW.customer_id, 'Ödemenizi aldık',
    to_char(NEW.due_date, 'DD.MM.YYYY') || ' vadeli ' || NEW.installment_index::text || '/' || NEW.total_installments::text
      || ' numaralı senet ödemeniz alındı. Teşekkür ederiz.',
    'approved', jsonb_build_object('note_id', NEW.id, 'customer_id', NEW.customer_id),
    'crm-paid:' || NEW.id::text || ':' || coalesce((NEW.paid_at AT TIME ZONE 'UTC')::date::text, ''))
  ON CONFLICT (event_key) DO NOTHING;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_crm_note_paid() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER crm_note_paid_notification AFTER UPDATE OF status ON public.promissory_notes
  FOR EACH ROW EXECUTE FUNCTION public.notify_crm_note_paid();
